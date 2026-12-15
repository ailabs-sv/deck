import 'dart:io';
import 'dart:ui' as ui;

import 'package:deck/src/app.dart';
import 'package:deck/src/fake_system.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Writes pictures to look at:
/// flutter test test/pictures_test.dart --dart-define=OUT=/some/folder --dart-define=LUCIDE=/path/to/Lucide300.ttf
/// and, for real app icons, --dart-define=ICONS=/folder/of/pngs named after each app.
const _out = String.fromEnvironment('OUT'), _lucide = String.fromEnvironment('LUCIDE'), _icons = String.fromEnvironment('ICONS');

Future<Uint8List> _icon(String name, int index) async {
  const size = 192.0;
  final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
  canvas.drawRSuperellipse(
    RSuperellipse.fromRectAndRadius(const Rect.fromLTWH(0, 0, size, size).deflate(17), const Radius.circular(38)),
    Paint()..color = HSLColor.fromAHSL(1, index * 47 % 360, .6, .5).toColor(),
  );
  final letter = TextPainter(
    text: TextSpan(text: name[0], style: deckText(size: 96, color: const Color(0xFFFFFFFF))),
    textDirection: TextDirection.ltr,
  )..layout();
  letter.paint(canvas, Offset((size - letter.width) / 2, (size - letter.height) / 2));
  final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  final icons = <String, Uint8List>{};

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump();
    await tester.runAsync(() async {
      final app = find.descendant(of: find.byType(DeckApp), matching: find.byType(RepaintBoundary)).first;
      final image = await tester.renderObject<RenderRepaintBoundary>(app).toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  testWidgets('pictures', skip: _out.isEmpty, (tester) async {
    recordHaptics();
    await tester.runAsync(() async {
      final font = File(_lucide).readAsBytes().then(ByteData.sublistView);
      await (FontLoader('packages/lucide_icons_flutter/Lucide300')..addFont(font)).load();
      final names = {for (final k in sampleLayout.keys) if (k.isApp) k.label};
      for (final (i, name) in names.indexed) {
        final real = File('$_icons/$name.png');
        icons[contentHash(name.codeUnits)] = _icons.isNotEmpty && real.existsSync() ? real.readAsBytesSync() : await _icon(name, i);
      }
    });
    final layout = DeckLayout(pages: [
      for (final p in sampleLayout.pages)
        DeckPage(name: p.name, blocks: [
          for (final b in p.blocks)
            DeckBlock(id: b.id, size: b.size, keys: [
              for (final k in b.keys)
                k != null && k.isApp
                    ? DeckKey(id: k.id, label: k.label, isApp: true, iconHash: contentHash(k.label.codeUnits))
                    : k,
            ]),
        ]),
      fakeSystemPage,
    ]);
    for (final (way, size) in [('upright', upright), ('sideways', sideways)]) {
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        final name = '$way-${mode.name}';
        final deck = MovingDeck(layout: layout)..icons.addAll(icons);
        fakeReadings(120, {105, 108}, DateTime(2026, 12, 14, 14, 5)).forEach((id, r) => deck.reading(id).value = r);
        await show(tester, deck, size: size, mode: mode, pixels: 2);
        await wait(tester, 300);
        await shoot(tester, 'home-$name');

        for (final (what, id) in [('small', 5), ('big', 2)]) {
          final finger = await tester.startGesture(tester.getCenter(button(id)));
          await wait(tester, 800);
          await shoot(tester, 'menu-$what-$name');
          await finger.up();
          await tester.tapAt(const Offset(1, 1));
          await wait(tester, 600);
        }

        await tester.tap(find.text('MacBook Pro'));
        await wait(tester, 400);
        await shoot(tester, 'accent-$name');
        await tester.tapAt(const Offset(1, 1));
        await wait(tester, 400);

        var finger = await tester.startGesture(tester.getCenter(button(4)));
        await wait(tester, 420);
        await finger.moveTo(tester.getCenter(button(16)) + const Offset(14, 10));
        await wait(tester, 400);
        await shoot(tester, 'drag-$name');
        await finger.moveTo(tester.getCenter(button(1)) + const Offset(24, 30));
        await wait(tester, 400);
        await shoot(tester, 'drag-over-big-$name');
        await finger.up();
        await wait(tester, 140);
        await shoot(tester, 'drop-$name');
        await wait(tester, 800);

        await tester.tap(find.text('Design'));
        await wait(tester, 600);
        finger = await tester.startGesture(tester.getCenter(button(26)));
        await wait(tester, 420);
        await finger.moveTo(tester.getCenter(button(25)) + const Offset(-10, 20));
        await wait(tester, 400);
        await shoot(tester, 'drag-empty-$name');
        await finger.cancel();
        await wait(tester, 800);

        await tester.tap(find.text('System'));
        await wait(tester, 900);
        await shoot(tester, 'system-$name');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
