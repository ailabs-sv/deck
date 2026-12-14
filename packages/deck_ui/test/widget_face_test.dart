import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_samples.dart';

/// Every size a spot can get on the screens of key_face_test.dart, and beyond.
const _spots = {
  BlockSize.panel: [Size(94, 113), Size(94, 100), Size(88, 60), Size(76, 51), Size(60, 48), Size(130, 180)],
  BlockSize.wide: [Size(184, 95), Size(199, 88), Size(184, 150), Size(151, 64), Size(151, 63), Size(148, 51), Size(320, 110)],
  BlockSize.big: [Size(184, 198), Size(199, 184), Size(184, 320), Size(148, 110), Size(148, 148), Size(320, 220)],
};

const _long = 'Donaudampfschifffahrtsgesellschaft and another 60 characters';

final _readings = <String, DeckReading?>{
  'null': null,
  'empty': const DeckReading(),
  'percent': DeckReading(text: '42%', detail: '12 cores', level: .42, on: true, trend: cpuTrend),
  'size': DeckReading(text: '15.2 GB', detail: 'of 24 GB', level: .63, on: false, trend: cpuTrend),
  'rate': const DeckReading(text: '1.2 MB/s', detail: '↑ 80 KB/s'),
  'long': DeckReading(text: _long, detail: _long, level: .5, on: true, trend: cpuTrend, rows: [
    for (var i = 0; i < 4; i++) const DeckReadingRow(label: _long, level: .5, text: _long, detail: _long),
  ]),
  'one word': DeckReading(text: 'W' * 60, detail: 'W' * 60, on: true),
  'nothing left': const DeckReading(text: '0%', detail: '', level: 0, on: false, trend: [0]),
  'all': const DeckReading(text: '100%', level: 1, on: true, trend: [1, 1]),
  'not a level': const DeckReading(text: '?', level: double.nan, trend: [-1, 2, double.infinity], rows: [DeckReadingRow(label: '', level: 7, text: '')]),
  for (var n = 1; n <= 4; n++) '$n rows': DeckReading(text: '66%', detail: 'resets in 1h 39m', level: .66, rows: limitRows.take(n).toList()),
  'no limits': const DeckReading(text: 'No limits'),
};

// One and the same, or MaterialApp would fade from one to the next.
final _theme = DeckColors.theme(Brightness.dark);

Future<void> _show(
  WidgetTester tester,
  DeckWidget? kind,
  BlockSize size,
  Size spot,
  DeckReading? reading, {
  double scale = 1,
  String name = 'Claude Code',
  String? label,
  bool besideApps = false,
  bool still = false,
  bool isApp = false,
}) =>
    tester.pumpWidget(MaterialApp(
      theme: _theme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale), disableAnimations: still),
        child: Center(
          child: SizedBox.fromSize(
            size: spot,
            child: KeyFace(
              deckKey: DeckKey(id: 1, label: name, glyph: DeckGlyph.gauge, widget: kind, isApp: isApp),
              size: size,
              reading: reading,
              label: label,
              besideApps: besideApps,
              // Like the phone: the picture has to have a size of its own.
              wrapArt: (art) => Opacity(
                opacity: .9,
                child: Stack(key: const ValueKey('art'), clipBehavior: Clip.none, children: [art]),
              ),
            ),
          ),
        ),
      ),
    ));

Rect _rect(RenderBox box) => MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);

void main() {
  for (final kind in DeckWidget.values) {
    testWidgets('a ${kind.name} stays inside its spot, whatever it shows', (tester) async {
      for (final MapEntry(key: size, value: spots) in _spots.entries) {
        for (final spot in spots) {
          for (final MapEntry(key: what, value: reading) in _readings.entries) {
            for (final scale in [1.0, 1.2]) {
              for (final (name, besideApps) in const [('Claude Code', false), ('', true), (_long, true)]) {
                final reason = '${size.name} $spot, $what, at $scale, "$name"';
                await _show(tester, kind, size, spot, reading, scale: scale, name: name, besideApps: besideApps);
                expect(tester.takeException(), isNull, reason: reason);
                final face = tester.getRect(find.byType(KeyFace)).inflate(.5);
                final art = tester.getRect(find.byKey(const ValueKey('art')));
                expect(art.height, greaterThan(5), reason: reason);
                expect(face.expandToInclude(art), face, reason: reason);
                for (final text in tester.renderObjectList<RenderParagraph>(find.descendant(of: find.byType(KeyFace), matching: find.byType(RichText)))) {
                  // The empty space above capitals may stick out, but no letter.
                  final line = _rect(text), rect = Rect.fromLTRB(line.left, line.top + line.height * .2, line.right, line.bottom);
                  expect(face.expandToInclude(rect), face, reason: '$reason: "${text.text.toPlainText()}" at $rect in $face');
                }
                await tester.pumpWidget(const SizedBox());
              }
            }
          }
        }
      }
    });
  }

  testWidgets('texts do not touch each other', (tester) async {
    for (final kind in DeckWidget.values) {
      for (final MapEntry(key: size, value: spots) in _spots.entries) {
        for (final spot in spots) {
          for (final MapEntry(key: what, value: reading) in _readings.entries) {
            for (final scale in [1.0, 1.2]) {
              await _show(tester, kind, size, spot, reading, scale: scale);
              final letters = [
                for (final e in find.descendant(of: find.byType(KeyFace), matching: find.byType(RichText)).evaluate())
                  if ((e.widget as RichText).text.toPlainText() case final text when text.trim().isNotEmpty && (e.widget as RichText).text.style?.fontFamily == DeckColors.fontFamily)
                    _letters(e.renderObject! as RenderParagraph),
              ];
              for (final (i, a) in letters.indexed) {
                for (final b in letters.skip(i + 1)) {
                  expect(a.overlaps(b), isFalse, reason: '${kind.name} ${size.name} $spot, $what, at $scale: $a and $b');
                }
              }
              await tester.pumpWidget(const SizedBox());
            }
          }
        }
      }
    }
  });

  testWidgets('the name does not move when a reading arrives', (tester) async {
    for (final kind in DeckWidget.values) {
      for (final MapEntry(key: size, value: spots) in _spots.entries) {
        for (final spot in spots) {
          await _show(tester, kind, size, spot, null);
          final before = tester.getTopLeft(find.text('Claude Code')), art = tester.getRect(find.byKey(const ValueKey('art')));
          for (final MapEntry(key: what, value: reading) in _readings.entries) {
            await _show(tester, kind, size, spot, reading);
            final reason = '${kind.name} ${size.name} $spot, $what';
            expect(tester.getTopLeft(find.text('Claude Code')), before, reason: reason);
            expect(tester.getRect(find.byKey(const ValueKey('art'))), art, reason: reason);
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    }
  });

  testWidgets('in a panel its name is in line with the names next to it', (tester) async {
    for (final spot in _spots[BlockSize.panel]!) {
      for (final besideApps in [false, true]) {
        await _show(tester, null, BlockSize.panel, spot, null, besideApps: besideApps, isApp: besideApps);
        final plain = tester.getRect(find.text('Claude Code'));
        for (final kind in DeckWidget.values) {
          await _show(tester, kind, BlockSize.panel, spot, _readings['percent'], besideApps: besideApps);
          expect(tester.getRect(find.text('Claude Code')), plain, reason: '${kind.name} $spot');
        }
      }
    }
  });

  testWidgets('off, its glyph is where the glyph of any other button is', (tester) async {
    for (final MapEntry(key: size, value: spots) in _spots.entries) {
      for (final spot in spots.take(2)) {
        await _show(tester, null, size, spot, null);
        final plain = tester.getRect(find.byType(Icon));
        await _show(tester, DeckWidget.toggle, size, spot, const DeckReading(text: 'Off', on: false));
        expect(tester.getRect(find.byType(Icon)), rectMoreOrLessEquals(plain, epsilon: .01), reason: '${size.name} $spot');
      }
    }
  });

  testWidgets('a label takes the place of the name', (tester) async {
    for (final kind in DeckWidget.values) {
      for (final size in BlockSize.values) {
        await _show(tester, kind, size, _spots[size]!.first, _readings['percent'], label: 'Not allowed');
        expect(find.text('Not allowed'), findsOneWidget);
        expect(find.text('Claude Code'), findsNothing);
      }
    }
  });

  testWidgets('all four limits are there on a full page, in both orientations', (tester) async {
    for (final spot in const [Size(184, 198), Size(199, 184)]) {
      for (final scale in [1.0, 1.2]) {
        await _show(tester, DeckWidget.limits, BlockSize.big, spot, _readings['4 rows'], scale: scale);
        for (final row in limitRows) {
          expect(find.text(row.label), findsOneWidget, reason: '$spot at $scale');
        }
      }
    }
    await _show(tester, DeckWidget.limits, BlockSize.big, const Size(184, 150), _readings['4 rows']);
    expect(find.text('Opus'), findsOneWidget, reason: 'the tightest one is never left out');
  });

  testWidgets('a number keeps its size while it changes', (tester) async {
    for (final size in BlockSize.values) {
      final sizes = <double>{};
      for (final text in ['9%', '42%', '100%']) {
        await _show(tester, DeckWidget.meter, size, _spots[size]!.first, DeckReading(text: text));
        sizes.add(tester.widget<RichText>(find.descendant(of: find.text(text), matching: find.byType(RichText))).text.style?.fontSize ??
            ((tester.widget<Text>(find.text(text)).textSpan! as TextSpan).style!.fontSize!));
      }
      expect(sizes, hasLength(1), reason: size.name);
    }
  });

  testWidgets('moves for a moment after a change, then rests', (tester) async {
    for (final kind in DeckWidget.values) {
      for (final size in BlockSize.values) {
        final spot = _spots[size]!.first;
        await _show(tester, kind, size, spot, null);
        await tester.pumpAndSettle();
        expect(SchedulerBinding.instance.transientCallbackCount, 0);
        for (final what in ['percent', '4 rows', 'size']) {
          await _show(tester, kind, size, spot, _readings[what]);
          await tester.pump(DeckMotion.reading * .5);
          await tester.pump(DeckMotion.reading);
          await tester.pump();
          expect(SchedulerBinding.instance.transientCallbackCount, 0, reason: '${kind.name} ${size.name}, $what');
        }
        // The same again is not a change.
        await _show(tester, kind, size, spot, DeckReading.fromJson(_readings['size']!.toJson()));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('nothing moves with "remove animations"', (tester) async {
    for (final kind in DeckWidget.values) {
      for (final size in BlockSize.values) {
        final spot = _spots[size]!.first;
        await _show(tester, kind, size, spot, null, still: true);
        await _show(tester, kind, size, spot, _readings['percent'], still: true);
        await tester.pump();
        expect(SchedulerBinding.instance.transientCallbackCount, 0, reason: '${kind.name} ${size.name}');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}

/// From the top of the capitals to the baseline, without the empty space of a line.
Rect _letters(RenderParagraph text) {
  final boxes = text.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: text.text.toPlainText().length));
  final bounds = boxes.map((b) => b.toRect()).reduce((a, b) => a.expandToInclude(b));
  final clipped = bounds.intersect(Offset.zero & text.size);
  final origin = MatrixUtils.transformPoint(text.getTransformTo(null), Offset.zero);
  return Rect.fromLTRB(clipped.left, clipped.top + clipped.height * .21, clipped.right, clipped.bottom - clipped.height * .21).shift(origin).deflate(.01);
}
