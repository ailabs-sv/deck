import 'dart:math' as math;
import 'dart:ui';

import 'package:deck_protocol/deck_protocol.dart';

/// What decides where a block goes. [rows] is 2 for big, 1 for wide and 1 to 4
/// for a panel.
typedef BlockShape = ({BlockSize size, int rows});

/// A spot of a block, empty or not.
typedef PlacedKey = ({int index, DeckKey? key, BlockSize size, Rect rect});

extension DeckBlockShape on DeckBlock {
  BlockShape get shape => shapeOf(size, keys.length);

  /// What there is to draw and touch, given the places of all its spots from
  /// [Arrangement.keys]. A wide button has one place, as large as those it
  /// covers, and is drawn like a wide block.
  List<PlacedKey> place(List<Rect> cells) => [
        for (final (i, span) in spans.indexed)
          if (span > 0)
            (
              index: i,
              key: keys[i],
              size: span > 1 ? BlockSize.wide : size,
              rect: cells[i].expandToInclude(cells[i + span - 1]),
            ),
      ];
}

BlockShape shapeOf(BlockSize size, int keyCount) => (
      size: size,
      rows: switch (size) {
        BlockSize.big => 2,
        BlockSize.wide => 1,
        BlockSize.panel => keyCount ~/ DeckBlock.panelColumns,
      },
    );

/// Where everything goes: one rectangle per block, and one per spot inside it.
typedef Arrangement = ({List<Rect> blocks, List<List<Rect>> keys});

abstract final class DeckGrid {
  static const gap = 8.0;
  static const radius = 24.0;

  /// The highlight sits this far inside a spot.
  static const inset = 5.0;

  /// Upright, a page is full when it has this many rows.
  static const maxRows = 8;

  /// How many rows the blocks take when the phone is upright.
  static int rowsOf(List<BlockShape> shapes) => _pack(shapes, 0, shapes.length, 4)!.rows;

  /// Places blocks in reading order without leaving holes, for any list of
  /// blocks. Upright there are four columns. On its side the page is cut into
  /// groups that stand next to each other, at most four rows high.
  static Arrangement arrange(List<BlockShape> shapes, Size size) {
    if (shapes.isEmpty) return (blocks: const [], keys: const []);
    final upright = size.height >= size.width;
    final groups = upright ? [_pack(shapes, 0, shapes.length, 4)!] : _sideways(shapes, size);
    final columns = groups.fold(0, (sum, g) => sum + g.columns);

    var cellW = _cell(size.width, columns);
    final blocks = <Rect>[];
    // With only a few buttons, very long tiles look worse than some free space.
    if (!upright) {
      final tallest = groups.map((g) => _cell(size.height, g.rows)).reduce(math.max);
      cellW = math.min(cellW, tallest * _maxStretch);
    }
    var left = 0;
    for (final g in groups) {
      final cellH = math.min(_cell(size.height, g.rows), upright ? cellW * _maxStretch : double.infinity);
      for (final c in g.cells) {
        blocks.add(Rect.fromLTWH(
          (left + c.column) * (cellW + gap),
          c.row * (cellH + gap),
          c.width * (cellW + gap) - gap,
          c.height * (cellH + gap) - gap,
        ));
      }
      left += g.columns;
    }
    return (blocks: blocks, keys: [for (final (i, s) in shapes.indexed) spotsIn(s, blocks[i])]);
  }

  static const _maxStretch = 1.6;

  static double _cell(double length, int count) => math.max(0, (length - gap * (count - 1)) / count);

  /// The places inside a block that is at [block].
  static List<Rect> spotsIn(BlockShape shape, Rect block) {
    if (shape.size != BlockSize.panel) return [block];
    final w = block.width / DeckBlock.panelColumns, h = block.height / shape.rows;
    return [
      for (var row = 0; row < shape.rows; row++)
        for (var column = 0; column < DeckBlock.panelColumns; column++)
          Rect.fromLTWH(block.left + column * w, block.top + row * h, w, h),
    ];
  }

  /// Stacks a run of blocks in a group [columns] (2 or 4) wide. Null when it
  /// has a panel that is too wide for it.
  static _Group? _pack(List<BlockShape> shapes, int from, int to, int columns) {
    final cells = <_Cell>[];
    var stretched = 0;
    // How far down the left and right halves are, and the last block in each.
    var left = 0, right = 0;
    int? lastLeft, lastRight;

    /// Evens out both halves by stretching a block over the hole.
    void level() {
      if (left != right) {
        stretched++;
        final hole = (left - right).abs(), top = math.min(left, right);
        final tall = left > right ? lastLeft! : lastRight!, short = left > right ? lastRight : lastLeft;
        if (cells[tall].row == top) {
          cells[tall] = (column: 0, row: top, width: 4, height: cells[tall].height);
        } else {
          final c = cells[short!];
          cells[short] = (column: c.column, row: c.row, width: c.width, height: c.height + hole);
        }
      }
      left = right = math.max(left, right);
      lastLeft = lastRight = null;
    }

    for (var i = from; i < to; i++) {
      final s = shapes[i];
      if (s.size == BlockSize.panel) {
        if (columns < 4) return null;
        level();
        cells.add((column: 0, row: left, width: 4, height: s.rows));
        left = right = left + s.rows;
      } else if (columns < 4 || left <= right) {
        lastLeft = cells.length;
        cells.add((column: 0, row: left, width: 2, height: s.rows));
        left += s.rows;
        if (columns < 4) right = left;
      } else {
        lastRight = cells.length;
        cells.add((column: 2, row: right, width: 2, height: s.rows));
        right += s.rows;
      }
    }
    if (columns == 4) level();
    return (columns: columns, rows: left, cells: cells, stretched: stretched);
  }

  /// Cuts the page into groups so that cells come out as square as possible,
  /// and pairs stay together where that costs little.
  static List<_Group> _sideways(List<BlockShape> shapes, Size size) {
    const maxGroupRows = 4;
    final n = shapes.length;
    // options[i]: groups that start at block i, with the index after the last.
    final options = [
      for (var i = 0; i < n; i++)
        [
          for (var j = i + 1; j <= n; j++)
            for (final columns in const [2, 4])
              if (_pack(shapes, i, j, columns) case final g? when g.rows <= maxGroupRows) (end: j, group: g),
        ],
    ];

    List<_Group>? best;
    var bestCost = double.infinity;
    for (var total = 2; total <= 4 * n; total += 2) {
      final cellW = _cell(size.width, total);
      double cost(_Group g) {
        final stretch = math.log(math.max(cellW, 1) / math.max(_cell(size.height, g.rows), 1));
        return g.columns * stretch * stretch / total + g.stretched * .05;
      }

      // costs[i][w]: cheapest way to place blocks from i on in w columns.
      final costs = List.generate(n + 1, (i) => List.filled(total + 1, i == n ? 0.0 : double.infinity));
      final choice = List.generate(n, (_) => List<({int end, _Group group})?>.filled(total + 1, null));
      for (var w = 1; w <= total; w++) {
        costs[n][w] = double.infinity;
      }
      for (var i = n - 1; i >= 0; i--) {
        for (final o in options[i]) {
          final own = cost(o.group);
          for (var w = o.group.columns; w <= total; w++) {
            final c = own + costs[o.end][w - o.group.columns];
            if (c < costs[i][w] - 1e-9) {
              costs[i][w] = c;
              choice[i][w] = o;
            }
          }
        }
      }
      if (costs[0][total] < bestCost - 1e-9) {
        bestCost = costs[0][total];
        best = [];
        for (var i = 0, w = total; i < n;) {
          final o = choice[i][w]!;
          best.add(o.group);
          w -= o.group.columns;
          i = o.end;
        }
      }
    }
    return best!;
  }
}

typedef _Cell = ({int column, int row, int width, int height});
typedef _Group = ({int columns, int rows, List<_Cell> cells, int stretched});
