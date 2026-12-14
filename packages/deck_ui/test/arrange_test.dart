import 'dart:math';
import 'dart:ui';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Xiaomi 13 in both orientations, without the status strip.
const upright = Size(377, 815), sideways = Size(821, 377);

const big = (size: BlockSize.big, rows: 2), wide = (size: BlockSize.wide, rows: 1);
BlockShape panel(int rows) => (size: BlockSize.panel, rows: rows);

/// Blocks as whole cells, to compare with the approved drawings.
List<List<int>> cells(Arrangement a, Size size, int columns, int rows) {
  final w = (size.width + 8) / columns, h = (size.height + 8) / rows;
  return [
    for (final r in a.blocks)
      [(r.left / w).round(), (r.top / h).round(), ((r.width + 8) / w).round(), ((r.height + 8) / h).round()],
  ];
}

void main() {
  final approved = [for (final b in sampleLayout.pages.first.blocks) b.shape];

  test('the approved page comes out as drawn, both ways up', () {
    expect(cells(DeckGrid.arrange(approved, upright), upright, 4, 8), [
      [0, 0, 2, 2], [2, 0, 2, 2], [0, 2, 4, 3], [0, 5, 4, 1], [0, 6, 2, 1], [2, 6, 2, 1], [0, 7, 2, 1], [2, 7, 2, 1],
    ]);
    expect(cells(DeckGrid.arrange(approved, sideways), sideways, 8, 4), [
      [0, 0, 2, 2], [0, 2, 2, 2], [2, 0, 4, 3], [2, 3, 4, 1], [6, 0, 2, 1], [6, 1, 2, 1], [6, 2, 2, 1], [6, 3, 2, 1],
    ]);
    expect(DeckGrid.rowsOf(approved), DeckGrid.maxRows);
  });

  test('a block without a partner takes the whole row, or grows over the hole', () {
    expect(cells(DeckGrid.arrange([wide, panel(1), big], upright), upright, 4, 4).first, [0, 0, 4, 1]);
    final a = DeckGrid.arrange([big, wide, panel(1)], upright).blocks;
    expect((a[1].top, a[1].height), (a[0].top, a[0].height));
  });

  test('every page the editor allows has no holes, no overlaps and usable buttons', () {
    final random = Random(7);
    var narrowest = double.infinity;
    for (var run = 0; run < 3000; run++) {
      final shapes = <BlockShape>[];
      final target = 1 + random.nextInt(DeckGrid.maxRows);
      while (true) {
        final next = switch (random.nextInt(4)) { 0 => big, 1 => panel(1 + random.nextInt(4)), _ => wide };
        if (DeckGrid.rowsOf([...shapes, next]) > target) break;
        shapes.add(next);
      }
      if (shapes.isEmpty) continue;
      for (final size in [upright, sideways]) {
        final a = DeckGrid.arrange(shapes, size);
        expect(a.blocks.length, shapes.length);
        final bounds = a.blocks.reduce((x, y) => x.expandToInclude(y));
        expect(bounds.left, closeTo(0, .01));
        expect(bounds.right, lessThan(size.width + .01));
        expect(bounds.bottom, lessThan(size.height + .01));
        for (final (i, x) in a.blocks.indexed) {
          for (final y in a.blocks.skip(i + 1)) {
            expect(x.deflate(.01).overlaps(y), isFalse, reason: '$shapes $size');
          }
        }
        // Each block owns the gap on its right and below, so together they
        // cover the page exactly when there is no hole.
        final covered = a.blocks.fold(0.0, (sum, r) => sum + (r.width + 8) * (r.height + 8));
        expect(covered, closeTo((bounds.width + 8) * (bounds.height + 8), 1), reason: '$shapes $size');
        if (target == DeckGrid.maxRows) {
          for (final spot in a.keys.expand((k) => k)) {
            narrowest = min(narrowest, spot.shortestSide);
          }
        }
      }
    }
    // Android asks for 48.
    expect(narrowest, greaterThan(56));
    printOnFailure('$narrowest');
  });

  test('a page from the air that is far too full still has an answer', () {
    for (final size in [upright, sideways, const Size(100, 90), const Size(90, 100), Size.zero]) {
      final clock = Stopwatch()..start();
      final a = DeckGrid.arrange(List.generate(64, (i) => i.isEven ? panel(4) : wide), size);
      expect(a.blocks.every((r) => r.isFinite), isTrue);
      expect(clock.elapsedMilliseconds, lessThan(2000));
    }
  });
}
