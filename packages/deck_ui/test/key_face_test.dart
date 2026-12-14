import 'dart:io';
import 'dart:ui' as ui;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_samples.dart';

/// A page the way both apps build it, without any of their behaviour.
class PlainPage extends StatelessWidget {
  const PlainPage(this.page, {super.key, this.icons = const {}, this.readings = const {}});

  final DeckPage page;
  final Map<String, Uint8List> icons;
  final Map<int, DeckReading> readings;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final c = DeckColors.of(context);
        final at = DeckGrid.arrange([for (final b in page.blocks) b.shape], box.biggest);
        return Stack(children: [
          for (final r in at.blocks)
            Positioned.fromRect(
              rect: r,
              child: DecoratedBox(
                decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DeckGrid.radius)),
              ),
            ),
          for (final (b, block) in page.blocks.indexed)
            for (final (k, key) in block.keys.indexed)
              if (key != null)
                Positioned.fromRect(
                  rect: at.keys[b][k],
                  child: Stack(fit: StackFit.expand, children: [
                    if (key.id == 1)
                      Padding(
                        padding: const EdgeInsets.all(DeckGrid.inset),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: c.raised,
                            borderRadius: BorderRadius.circular(DeckGrid.radius - DeckGrid.inset),
                          ),
                        ),
                      ),
                    KeyFace(
                      deckKey: key,
                      size: block.size,
                      icon: icons[key.label],
                      running: key.id < 6,
                      active: key.id == 1,
                      besideApps: block.hasApps,
                      reading: readings[key.id],
                    ),
                  ]),
                ),
        ]);
      });
}

Future<void> show(WidgetTester tester, DeckPage page, Size size, Brightness mode, {Map<String, Uint8List> icons = const {}, Map<int, DeckReading> readings = const {}}) async {
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: DeckColors.theme(mode),
    home: Scaffold(body: RepaintBoundary(
        child: ColoredBox(
          color: DeckColors.at(mode).ground,
          child: Padding(padding: const EdgeInsets.all(8), child: PlainPage(page, icons: icons, readings: readings)),
        ),
      )),
  ));
}

void main() {
  testWidgets('nothing overflows with long names and no icons, at any size of text', (tester) async {
    const long = ['Export the selected clips as ProRes', 'Donaudampfschifffahrtsgesellschaft', 'OK', ''];
    DeckKey key(int id, {String? combo}) => DeckKey(
          id: id,
          label: long[id % 4],
          glyph: DeckGlyph.values[id % DeckGlyph.values.length],
          combo: combo,
          isApp: id.isEven,
        );
    final page = DeckPage(name: 'P', blocks: [
      DeckBlock(id: 1, size: BlockSize.big, keys: [key(100)]),
      DeckBlock(id: 2, size: BlockSize.big, keys: [key(101, combo: '⌃⌥⇧⌘Forward Delete')]),
      DeckBlock(id: 3, size: BlockSize.panel, keys: [for (var i = 1; i < 13; i++) i == 3 ? null : key(i, combo: i == 5 ? '⌃⌥⇧⌘F12' : null)]),
      for (var i = 0; i < 6; i++) DeckBlock(id: 10 + i, size: BlockSize.wide, keys: [key(200 + i, combo: i < 2 ? '⌃⌥⇧⌘Page Down' : null)]),
    ]);
    for (final scale in [1.0, 3.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in const [Size(393, 815), Size(821, 393), Size(320, 480), Size(568, 320)]) {
        await show(tester, page, size, Brightness.dark);
        expect(tester.takeException(), isNull, reason: '$size at $scale');
      }
    }
  });

  testWidgets('a broken picture falls back to the glyph', (tester) async {
    const page = DeckPage(name: 'P', blocks: [
      DeckBlock(id: 1, size: BlockSize.big, keys: [DeckKey(id: 1, label: 'X', isApp: true)]),
    ]);
    await tester.runAsync(() async {
      await show(tester, page, const Size(300, 300), Brightness.light, icons: {'X': Uint8List.fromList(List.filled(50, 7))});
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(glyphIcon(DeckGlyph.app)), findsOneWidget);
  });

  // Writes pictures to look at: flutter test --dart-define=OUT=/some/folder
  const out = String.fromEnvironment('OUT'), iconDir = String.fromEnvironment('ICONS');
  testWidgets('pictures', skip: out.isEmpty, (tester) async {
    final icons = <String, Uint8List>{};
    await tester.runAsync(() async {
      Future<void> font(String family, String path) =>
          (FontLoader(family)..addFont(File(path).readAsBytes().then((b) => ByteData.sublistView(b)))).load();
      await font(DeckColors.fontFamily, 'fonts/Figtree.ttf');
      const lucide = String.fromEnvironment('LUCIDE');
      await font('packages/lucide_icons_flutter/Lucide300', lucide);
      for (final f in Directory(iconDir).listSync().whereType<File>().where((f) => f.path.endsWith('.png'))) {
        icons[f.uri.pathSegments.last.replaceAll('.png', '').replaceAll('Google_', '')] = f.readAsBytesSync();
      }
    });
    const upright = Size(393, 831), side = Size(837, 393);
    final main = sampleLayout.pages[0], design = sampleLayout.pages[1];
    for (final (name, page, size, mode, readings) in [
      ('main-dark', main, upright, Brightness.dark, null),
      ('main-light', main, upright, Brightness.light, null),
      ('design-dark', design, upright, Brightness.dark, null),
      ('main-side', main, side, Brightness.light, null),
      ('design-side', design, side, Brightness.dark, null),
      for (final (i, page) in widgetPages.indexed)
        for (final mode in Brightness.values) ...[
          ('widgets${i + 1}-${mode.name}', page, upright, mode, sampleReadings),
          ('widgets${i + 1}-side-${mode.name}', page, side, mode, sampleReadings),
          ('widgets${i + 1}-unknown-${mode.name}', page, upright, mode, null),
        ],
    ]) {
      await show(tester, page, size, mode, icons: icons, readings: readings ?? const {});
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary = tester.allRenderObjects.whereType<RenderRepaintBoundary>().last;
        final layer = tester.renderObject<RenderRepaintBoundary>(find.ancestor(of: find.byType(PlainPage), matching: find.byType(RepaintBoundary)).first);
        final image = await (layer.hasSize ? layer : boundary).toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory(out).createSync(recursive: true);
        File('$out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
  });
}
