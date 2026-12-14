import 'dart:ui';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';

/// A place for a button, empty or not. [block] and [index] are what the Mac
/// calls it.
typedef Spot = ({int block, int index, DeckKey? key, BlockSize size, bool besideApps, Rect rect});

/// Every spot of a page that is [size] large.
List<Spot> spotsOf(DeckPage page, Size size) {
  final at = DeckGrid.arrange([for (final b in page.blocks) b.shape], size);
  return [
    for (final (i, b) in page.blocks.indexed)
      for (final s in b.place(at.keys[i]))
        (block: b.id, index: s.index, key: s.key, size: s.size, besideApps: b.hasApps, rect: s.rect),
  ];
}

/// What the pages have to know about a button that is being held.
class Hold {
  /// The button that is drawn above the pages instead of on one of them.
  final away = ValueNotifier<int?>(null);

  /// The button being dragged and the spot it is over, if any.
  final drag = ValueNotifier<({int key, int? block, int? index})?>(null);

  bool get free => away.value == null;

  void dispose() {
    away.dispose();
    drag.dispose();
  }
}
