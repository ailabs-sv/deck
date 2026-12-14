import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// Built-in icons both apps can draw without sending an image over the air.
enum DeckGlyph {
  app, link, keyboard, copy, paste, cut, undo, redo, screenshot, search,
  save, close, lock, mic, camera, play, volumeUp, volumeDown, mute, star,
  next, previous, displayOff, coffee, cpu, memory, disk, network, battery, clock, timer, gauge, micOff,
  hand, leave,
}

/// The colour of the dot on the app in use. Names only: each screen has its
/// own shade for light and dark.
enum DeckAccent { indigo, blue, teal, lime, amber, orange, pink, graphite }

/// A button that also shows something that changes, see [DeckReading].
enum DeckWidget {
  /// How full something is: [DeckReading.level], perhaps with a trend.
  meter,

  /// A few words that change, such as the time.
  value,

  /// On or off: [DeckReading.on].
  toggle,

  /// Several levels under each other: [DeckReading.rows].
  limits,
}

/// One button as the phone sees it. It never says what the button *does*:
/// the phone only sends [id] back, and the Mac looks the action up.
@immutable
class DeckKey {
  const DeckKey({required this.id, required this.label, this.glyph = DeckGlyph.app, this.iconHash, this.combo, this.isApp = false, this.widget, this.width = 1});

  /// Stable, unique across all pages.
  final int id;
  final String label;

  /// Drawn when [iconHash] is null or its image has not arrived yet.
  final DeckGlyph glyph;

  /// Content hash of a PNG fetched separately, see [IconMessage].
  final String? iconHash;

  /// A shortcut to draw instead of [glyph], such as "⇧⌘P". Only for show.
  final String? combo;

  /// True for a button that opens an app. Only these can be open or in use,
  /// see [DeckActivity], and only these can take long to answer.
  final bool isApp;

  /// How to draw its [DeckReading], or null for a plain button.
  final DeckWidget? widget;

  /// How many columns of a panel it would like. It gets as many of them as are
  /// empty to its right, see [DeckBlock.spans].
  final int width;

  Map<String, Object?> toJson() => {
        'i': id,
        'l': label,
        'g': glyph.name,
        if (iconHash != null) 'h': iconHash,
        if (combo != null) 'c': combo,
        if (isApp) 'a': true,
        if (widget != null) 'w': widget!.name,
        if (width != 1) 'x': width,
      };

  factory DeckKey.fromJson(Map<String, Object?> j) => DeckKey(
        id: j['i']! as int,
        label: j['l']! as String,
        glyph: DeckGlyph.values.asNameMap()[j['g']] ?? DeckGlyph.app,
        iconHash: j['h'] as String?,
        combo: j['c'] as String?,
        isApp: j['a'] == true,
        widget: DeckWidget.values.asNameMap()[j['w']],
        width: j['x'] as int? ?? 1,
      );

  @override
  bool operator ==(Object other) =>
      other is DeckKey &&
      other.id == id &&
      other.label == label &&
      other.glyph == glyph &&
      other.iconHash == iconHash &&
      other.combo == combo &&
      other.isApp == isApp &&
      other.widget == widget &&
      other.width == width;
  @override
  int get hashCode => Object.hash(id, label, glyph, iconHash, combo, isApp, widget, width);
}

/// How much of the page a block takes, in cells. A page is four cells wide.
enum BlockSize {
  /// One button, 2 x 2.
  big,

  /// One button, 2 x 1.
  wide,

  /// Rows of four small buttons sharing one surface, 4 x 1 to 4 x 4.
  panel,
}

/// One surface on the page, with one button or a group of them.
@immutable
class DeckBlock {
  const DeckBlock({required this.id, required this.size, required this.keys});

  /// Stable, unique across all pages, so a block can be followed when it moves.
  final int id;
  final BlockSize size;

  /// One entry for [BlockSize.big] and [BlockSize.wide], a multiple of
  /// [panelColumns] for [BlockSize.panel]. Null is a spot without a button.
  final List<DeckKey?> keys;

  static const panelColumns = 4;
  static const maxPanelRows = 4;

  /// How many columns each spot takes. 0 is an empty one that lies under a
  /// wide button.
  List<int> get spans => spansOf(size, [for (final k in keys) k?.width]);

  /// For any buttons, given the widths they would like. Null is an empty spot.
  /// Every list of widths works: a button without room for its own is smaller.
  static List<int> spansOf(BlockSize size, List<int?> widths) {
    final spans = List.filled(widths.length, 1);
    if (size != BlockSize.panel) return spans;
    for (final (i, width) in widths.indexed) {
      if (width == null) continue;
      for (var next = i + 1; next < i + width && next % panelColumns != 0 && widths[next] == null; next++) {
        spans[i]++;
        spans[next] = 0;
      }
    }
    return spans;
  }

  static bool validCount(BlockSize size, int keys) => switch (size) {
        BlockSize.big || BlockSize.wide => keys == 1,
        BlockSize.panel => keys > 0 && keys % panelColumns == 0 && keys <= panelColumns * maxPanelRows,
      };

  Map<String, Object?> toJson() => {'i': id, 't': size.name, 'k': [for (final k in keys) k?.toJson()]};

  factory DeckBlock.fromJson(Map<String, Object?> j) {
    final block = DeckBlock(
      id: j['i']! as int,
      size: BlockSize.values.byName(j['t']! as String),
      keys: [for (final k in j['k']! as List) k == null ? null : DeckKey.fromJson((k as Map).cast())],
    );
    if (!validCount(block.size, block.keys.length)) throw const FormatException('bad block');
    return block;
  }

  @override
  bool operator ==(Object other) =>
      other is DeckBlock && other.id == id && other.size == size && listEquals(other.keys, keys);
  @override
  int get hashCode => Object.hash(id, size, Object.hashAll(keys));
}

@immutable
class DeckPage {
  const DeckPage({required this.name, required this.blocks});

  final String name;

  /// In reading order. Where each one goes follows from the screen.
  final List<DeckBlock> blocks;

  Iterable<DeckKey> get keys => blocks.expand((b) => b.keys).nonNulls;

  Map<String, Object?> toJson() => {'n': name, 'b': [for (final b in blocks) b.toJson()]};

  factory DeckPage.fromJson(Map<String, Object?> j) => DeckPage(
        name: j['n']! as String,
        blocks: [for (final b in j['b']! as List) DeckBlock.fromJson((b as Map).cast())],
      );

  @override
  bool operator ==(Object other) => other is DeckPage && other.name == name && listEquals(other.blocks, blocks);
  @override
  int get hashCode => Object.hash(name, Object.hashAll(blocks));
}

@immutable
class DeckLayout {
  const DeckLayout({required this.pages, this.accent = DeckAccent.indigo});

  static const empty = DeckLayout(pages: []);

  /// Far more than the editor allows. Keeps a bad message from building
  /// thousands of buttons.
  static const maxPages = 32, maxBlocksPerPage = 64;

  final List<DeckPage> pages;
  final DeckAccent accent;

  Iterable<DeckKey> get keys => pages.expand((p) => p.keys);
  Set<String> get iconHashes => {for (final k in keys) ?k.iconHash};

  /// Changes whenever anything the phone can see changes.
  String get hash => contentHash(utf8.encode(jsonEncode(toJson())));

  Map<String, Object?> toJson() => {'p': [for (final p in pages) p.toJson()], 'c': accent.name};

  factory DeckLayout.fromJson(Map<String, Object?> j) {
    final layout = DeckLayout(
      pages: [for (final p in j['p']! as List) DeckPage.fromJson((p as Map).cast())],
      accent: DeckAccent.values.asNameMap()[j['c']] ?? DeckAccent.indigo,
    );
    if (layout.pages.length > maxPages || layout.pages.any((p) => p.blocks.length > maxBlocksPerPage)) {
      throw const FormatException('layout too large');
    }
    final ids = [for (final k in layout.keys) k.id], blocks = [for (final p in layout.pages) ...p.blocks.map((b) => b.id)];
    if (ids.toSet().length != ids.length || blocks.toSet().length != blocks.length) {
      throw const FormatException('duplicate id');
    }
    return layout;
  }

  @override
  bool operator ==(Object other) => other is DeckLayout && other.accent == accent && listEquals(other.pages, pages);
  @override
  int get hashCode => Object.hash(accent, Object.hashAll(pages));
}

/// What the Mac is doing right now, as ids of [DeckKey.isApp] buttons. An app
/// with a button on two pages appears as two ids.
@immutable
class DeckActivity {
  const DeckActivity({this.running = const {}, this.active = const {}});

  static const none = DeckActivity();

  /// Apps that are open.
  final Set<int> running;

  /// The app in front, if it has a button.
  final Set<int> active;

  Map<String, Object?> toJson() => {'r': [...running], 'a': [...active]};
  factory DeckActivity.fromJson(Map<String, Object?> j) =>
      DeckActivity(running: {...(j['r']! as List).cast<int>()}, active: {...(j['a']! as List).cast<int>()});

  @override
  bool operator ==(Object other) =>
      other is DeckActivity && setEquals(other.running, running) && setEquals(other.active, active);
  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(running), Object.hashAllUnordered(active));
}

/// 16 hex characters. Used for icons and layouts.
String contentHash(List<int> bytes) => sha256.convert(bytes).toString().substring(0, 16);
