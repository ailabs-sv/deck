import 'dart:math';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:mac_actions/mac_actions.dart';

import 'app_icons.dart';
import 'live.dart';
import 'site_icons.dart';

/// What a button does. This never leaves the Mac.
sealed class ButtonAction {
  const ButtonAction();

  Map<String, Object?> toJson();

  factory ButtonAction.fromJson(Map<String, Object?> j) => switch (j['type']) {
        'app' => OpenApp(j['bundleId']! as String, name: j['name']! as String),
        'shortcut' => SendShortcut(KeyCombo.fromJson((j['combo']! as Map).cast())),
        'url' => OpenUrl(normalizeUrl(j['url']! as String) ?? (throw const FormatException('bad URL'))),
        'widget' => ShowWidget.fromJson(j),
        'system' => RunCommand(SystemCommand.values.byName(j['command']! as String)),
        final type => throw FormatException('unknown action $type'),
      };
}

class OpenApp extends ButtonAction {
  const OpenApp(this.bundleId, {required this.name});
  final String bundleId;

  /// Kept so the app can still be named after it is uninstalled.
  final String name;

  @override
  Map<String, Object?> toJson() => {'type': 'app', 'bundleId': bundleId, 'name': name};
  @override
  bool operator ==(Object other) => other is OpenApp && other.bundleId == bundleId && other.name == name;
  @override
  int get hashCode => Object.hash(bundleId, name);
}

class SendShortcut extends ButtonAction {
  const SendShortcut(this.combo);
  final KeyCombo combo;

  @override
  Map<String, Object?> toJson() => {'type': 'shortcut', 'combo': combo.toJson()};
  @override
  bool operator ==(Object other) => other is SendShortcut && other.combo == combo;
  @override
  int get hashCode => combo.hashCode;
}

class OpenUrl extends ButtonAction {
  const OpenUrl(this.url);
  final String url;

  @override
  Map<String, Object?> toJson() => {'type': 'url', 'url': url};
  @override
  bool operator ==(Object other) => other is OpenUrl && other.url == url;
  @override
  int get hashCode => url.hashCode;
}

/// What a button with a [DeckReading] is about.
enum WidgetKind {
  cpu('CPU', DeckGlyph.cpu, DeckWidget.meter),
  memory('Memory', DeckGlyph.memory, DeckWidget.meter),
  disk('Disk', DeckGlyph.disk, DeckWidget.meter),
  battery('Battery', DeckGlyph.battery, DeckWidget.meter),
  network('Network', DeckGlyph.network, DeckWidget.value),
  clock('Clock', DeckGlyph.clock, DeckWidget.value),
  caffeine('Keep awake', DeckGlyph.coffee, DeckWidget.toggle),
  microphone('Microphone', DeckGlyph.mic, DeckWidget.toggle),
  timer('Focus timer', DeckGlyph.timer, DeckWidget.meter),

  /// How much of a coding agent's allowance is left. Named after the agent.
  agent('Agent', DeckGlyph.gauge, DeckWidget.limits);

  const WidgetKind(this.label, this.glyph, this.widget);

  final String label;
  final DeckGlyph glyph;
  final DeckWidget widget;
}

class ShowWidget extends ButtonAction {
  const ShowWidget(this.kind, {this.agent, this.agentName}) : assert((kind == WidgetKind.agent) == (agent != null));

  final WidgetKind kind;

  /// For [WidgetKind.agent]: which one, and what it was called when chosen.
  final String? agent, agentName;

  factory ShowWidget.fromJson(Map<String, Object?> j) {
    final kind = WidgetKind.values.byName(j['kind']! as String);
    return kind == WidgetKind.agent
        ? ShowWidget(kind, agent: j['agent']! as String, agentName: j['agentName'] as String?)
        : ShowWidget(kind);
  }

  String get label => agentName ?? kind.label;

  @override
  Map<String, Object?> toJson() =>
      {'type': 'widget', 'kind': kind.name, if (agent != null) 'agent': agent, if (agentName != null) 'agentName': agentName};
  @override
  bool operator ==(Object other) =>
      other is ShowWidget && other.kind == kind && other.agent == agent && other.agentName == agentName;
  @override
  int get hashCode => Object.hash(kind, agent, agentName);
}

class RunCommand extends ButtonAction {
  const RunCommand(this.command);
  final SystemCommand command;

  @override
  Map<String, Object?> toJson() => {'type': 'system', 'command': command.name};
  @override
  bool operator ==(Object other) => other is RunCommand && other.command == command;
  @override
  int get hashCode => command.hashCode;
}

/// Only on the page that Deck makes itself during a meeting, so never saved.
class ControlMeeting extends ButtonAction {
  const ControlMeeting(this.bundleId, this.kind, this.control);
  final String bundleId;
  final MeetingKind kind;
  final MeetingControl control;

  @override
  Map<String, Object?> toJson() => throw UnsupportedError('not part of a saved deck');
  @override
  bool operator ==(Object other) =>
      other is ControlMeeting && other.bundleId == bundleId && other.kind == kind && other.control == control;
  @override
  int get hashCode => Object.hash(bundleId, kind, control);
}

@immutable
class DeckButton {
  const DeckButton({required this.id, required this.label, required this.glyph, required this.action, this.width = 1});

  final int id;
  final String label;

  /// Apps show their real icon instead when it is available.
  final DeckGlyph glyph;
  final ButtonAction action;

  /// Columns that a widget would like in a panel, see [DeckKey.width].
  final int width;

  /// Only widgets have more to show when they are wider.
  int get wantedWidth => action is ShowWidget ? width : 1;

  /// Where its picture comes from, for an [AppPicture].
  String? get picture => switch (action) { OpenApp(:final bundleId) => bundleId, _ => site };

  /// The site whose own icon it shows, until the user picks another one.
  String? get site => switch (action) {
        OpenUrl(:final url) when glyph == DeckGlyph.link => SiteIcons.originOf(url),
        _ => null,
      };

  DeckButton copyWith({String? label, DeckGlyph? glyph, ButtonAction? action, int? width}) => DeckButton(
        id: id,
        label: label ?? this.label,
        glyph: glyph ?? this.glyph,
        action: action ?? this.action,
        width: width ?? this.width,
      );

  Map<String, Object?> toJson() => {'id': id, 'label': label, 'glyph': glyph.name, 'action': action.toJson(), if (width != 1) 'width': width};
  factory DeckButton.fromJson(Map<String, Object?> j) => DeckButton(
        id: j['id']! as int,
        label: j['label']! as String,
        glyph: DeckGlyph.values.asNameMap()[j['glyph']] ?? DeckGlyph.app,
        action: ButtonAction.fromJson((j['action']! as Map).cast()),
        width: (j['width'] as int? ?? 1).clamp(1, DeckBlock.panelColumns),
      );
}

/// One spot on the deck: which block, and which place inside it.
typedef Spot = ({int block, int index});

@immutable
class ConfigBlock {
  const ConfigBlock({required this.id, required this.size, required this.buttons});

  final int id;
  final BlockSize size;

  /// As in [DeckBlock.keys]. Null is an empty spot.
  final List<DeckButton?> buttons;

  static const panelColumns = DeckBlock.panelColumns;

  BlockShape get shape => shapeOf(size, buttons.length);
  bool get isEmpty => buttons.nonNulls.isEmpty;

  /// As in [DeckBlock.spans].
  List<int> get spans => DeckBlock.spansOf(size, [for (final b in buttons) b?.wantedWidth]);

  /// The spot that [index] is part of, which is another one under a wide button.
  int ownerOf(int index) {
    final spans = this.spans;
    var owner = index;
    while (spans[owner] == 0) {
      owner--;
    }
    return owner;
  }

  ConfigBlock copyWith({BlockSize? size, List<DeckButton?>? buttons}) =>
      ConfigBlock(id: id, size: size ?? this.size, buttons: buttons ?? this.buttons);

  Map<String, Object?> toJson() => {'id': id, 'size': size.name, 'buttons': [for (final b in buttons) b?.toJson()]};
  factory ConfigBlock.fromJson(Map<String, Object?> j) => ConfigBlock(
        id: j['id']! as int,
        size: BlockSize.values.byName(j['size']! as String),
        buttons: [for (final b in j['buttons']! as List) b == null ? null : DeckButton.fromJson((b as Map).cast())],
      );
}

@immutable
class ConfigPage {
  const ConfigPage({required this.id, required this.name, this.blocks = const []});

  final int id;
  final String name;

  /// In reading order.
  final List<ConfigBlock> blocks;

  Iterable<DeckButton> get buttons => blocks.expand((b) => b.buttons).nonNulls;

  /// How many of the [DeckGrid.maxRows] rows are taken.
  int get rows => DeckGrid.rowsOf([for (final b in blocks) b.shape]);

  Spot? get firstFreeSpot {
    for (final b in blocks) {
      final spans = b.spans;
      final i = b.buttons.indexed.where((x) => x.$2 == null && spans[x.$1] > 0).firstOrNull?.$1;
      if (i != null) return (block: b.id, index: i);
    }
    return null;
  }

  ConfigPage copyWith({String? name, List<ConfigBlock>? blocks}) =>
      ConfigPage(id: id, name: name ?? this.name, blocks: blocks ?? this.blocks);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'blocks': [for (final b in blocks) b.toJson()]};
  factory ConfigPage.fromJson(Map<String, Object?> j) => ConfigPage(
        id: j['id']! as int,
        name: j['name']! as String,
        blocks: [for (final b in j['blocks']! as List) ConfigBlock.fromJson((b as Map).cast())],
      );
}

/// The whole deck. Immutable: every edit returns a new one. Edits that change
/// the shape of a page return null when the result would not fit on it.
@immutable
class DeckConfig {
  const DeckConfig({required this.pages, required this.nextId, this.accent = DeckAccent.indigo});

  const DeckConfig.blank()
      : pages = const [ConfigPage(id: 1, name: 'Main')],
        nextId = 2,
        accent = DeckAccent.indigo;

  static const version = 2;

  /// Never empty.
  final List<ConfigPage> pages;

  /// Ids for pages, blocks and buttons. Only ever grows, so the id of a deleted
  /// button can never mean something else on a phone with an old layout.
  final int nextId;
  final DeckAccent accent;

  Iterable<ConfigBlock> get blocks => pages.expand((p) => p.blocks);
  Iterable<DeckButton> get buttons => pages.expand((p) => p.buttons);
  bool get hasShortcuts => buttons.any((b) => b.action is SendShortcut);

  /// Every app picture the deck needs.
  Set<AppPicture> get pictures => {
        for (final block in blocks)
          for (final b in block.buttons.nonNulls)
            if (b.picture case final source?) (bundleId: source, pixels: pixelsFor(block.size)),
      };

  /// Pictures go over slow Bluetooth, so only as large as they are drawn.
  static int pixelsFor(BlockSize size) => size == BlockSize.big ? 256 : 192;

  ConfigBlock? block(int id) => blocks.where((b) => b.id == id).firstOrNull;
  DeckButton? button(int id) => buttons.where((b) => b.id == id).firstOrNull;
  DeckButton? buttonAt(Spot spot) => block(spot.block)?.buttons[spot.index];
  Spot? spotOf(int buttonId) {
    for (final b in blocks) {
      final i = b.buttons.indexWhere((x) => x?.id == buttonId);
      if (i >= 0) return (block: b.id, index: i);
    }
    return null;
  }

  /// Null when the phone would not take another page.
  DeckConfig? addPage(String name) => pages.length >= DeckLayout.maxPages
      ? null
      : _with([...pages, ConfigPage(id: nextId, name: name)], nextId: nextId + 1);

  DeckConfig renamePage(int pageId, String name) => _mapPages((p) => p.id == pageId ? p.copyWith(name: name) : p);

  /// [to] is the index the page has afterwards.
  DeckConfig movePage(int from, int to) => _with(_moved(pages, from, to));

  /// Does nothing to the last page, a deck always has one.
  DeckConfig removePage(int pageId) =>
      pages.length == 1 ? this : _with([for (final p in pages) if (p.id != pageId) p]);

  /// Puts an empty block, a panel with one row, at the end of the page.
  DeckConfig? addBlock(int pageId, BlockSize size) {
    final block = ConfigBlock(
      id: nextId,
      size: size,
      buttons: List.filled(size == BlockSize.panel ? ConfigBlock.panelColumns : 1, null),
    );
    return _with(
      [for (final p in pages) p.id == pageId ? p.copyWith(blocks: [...p.blocks, block]) : p],
      nextId: nextId + 1,
    )._ifItFits;
  }

  DeckConfig? removeBlock(int blockId) =>
      _mapPages((p) => p.copyWith(blocks: [for (final b in p.blocks) if (b.id != blockId) b]))._ifItFits;

  /// [to] is the index the block has afterwards, on the same page.
  DeckConfig? moveBlock(int blockId, int to) => _mapPages((p) {
        final from = p.blocks.indexWhere((b) => b.id == blockId);
        return from < 0 ? p : p.copyWith(blocks: _moved(p.blocks, from, to));
      })._ifItFits;

  /// To the end of another page.
  DeckConfig? moveBlockToPage(int blockId, int pageId) {
    final moved = block(blockId)!;
    return _mapPages((p) => p.copyWith(blocks: [
          for (final b in p.blocks) if (b.id != blockId) b,
          if (p.id == pageId) moved,
        ]))._ifItFits;
  }

  /// Between [BlockSize.big] and [BlockSize.wide]. The button stays.
  DeckConfig? resizeBlock(int blockId, BlockSize size) {
    assert(size != BlockSize.panel && block(blockId)?.size != BlockSize.panel);
    return _mapBlocks((b) => b.id == blockId ? b.copyWith(size: size) : b)._ifItFits;
  }

  DeckConfig? addRow(int blockId) {
    if (block(blockId)!.shape.rows >= DeckBlock.maxPanelRows) return null;
    return _mapBlocks((b) => b.id == blockId
        ? b.copyWith(buttons: [...b.buttons, ...List.filled(ConfigBlock.panelColumns, null)])
        : b)._ifItFits;
  }

  /// Null for the only row of a panel: that is removing the block.
  DeckConfig? removeRow(int blockId, int row) {
    if (block(blockId)!.shape.rows == 1) return null;
    const n = ConfigBlock.panelColumns;
    return _mapBlocks((b) => b.id == blockId
        ? b.copyWith(buttons: [...b.buttons.take(row * n), ...b.buttons.skip((row + 1) * n)])
        : b)._ifItFits;
  }

  /// Puts a new button, with a new id, in a spot.
  DeckConfig addButton(Spot spot, {required String label, required DeckGlyph glyph, required ButtonAction action}) {
    final button = DeckButton(id: nextId, label: label, glyph: glyph, action: action);
    return _with(_put(spot, button).pages, nextId: nextId + 1);
  }

  DeckConfig updateButton(int id, DeckButton Function(DeckButton) change) =>
      _mapButtons((b) => b?.id == id ? change(b!) : b);

  DeckConfig removeButton(int id) => _mapButtons((b) => b?.id == id ? null : b);

  /// Moves a button, swapping with whatever is in the other spot.
  DeckConfig moveButton(int id, Spot to) {
    final from = spotOf(id);
    if (from == null || from == to) return this;
    return _put(from, buttonAt(to))._put(to, button(id));
  }

  /// Makes a widget in a panel [width] columns wide, moving it along its row if
  /// that helps. Null when there are not enough empty spots next to it.
  DeckConfig? setWidth(int id, int width) {
    final spot = spotOf(id)!, b = block(spot.block)!;
    if (b.size != BlockSize.panel) return null;
    const n = ConfigBlock.panelColumns;
    final spans = b.spans;
    bool free(int i) =>
        i >= spot.index && i < spot.index + spans[spot.index] || b.buttons[i] == null && spans[i] > 0;
    final row = spot.index ~/ n * n;
    final starts = [
      for (var start = row; start + width <= row + n; start++)
        if ([for (var i = start; i < start + width; i++) i].every(free)) start,
    ]..sort((a, b) => (a - spot.index).abs().compareTo((b - spot.index).abs()));
    if (starts.isEmpty) return null;
    return updateButton(id, (b) => b.copyWith(width: width)).moveButton(id, (block: b.id, index: starts.first));
  }

  /// With a page of our own at the end, for the phone only. Not when there are
  /// too many already.
  DeckConfig withLivePage(ConfigPage? page) =>
      page == null || pages.length >= DeckLayout.maxPages ? this : _with([...pages, page]);

  /// For undo: what the deck was, without giving out any id a second time.
  DeckConfig withIdsFrom(DeckConfig later) => _with(pages, nextId: max(nextId, later.nextId));

  DeckConfig withAccent(DeckAccent accent) =>
      accent == this.accent ? this : DeckConfig(pages: pages, nextId: nextId, accent: accent);

  DeckConfig? get _ifItFits => pages.any((p) => p.rows > DeckGrid.maxRows) ? null : this;

  static List<T> _moved<T>(List<T> list, int from, int to) {
    final next = [...list];
    return next..insert(to, next.removeAt(from));
  }

  DeckConfig _with(List<ConfigPage> pages, {int? nextId}) =>
      DeckConfig(pages: pages, nextId: nextId ?? this.nextId, accent: accent);
  DeckConfig _mapPages(ConfigPage Function(ConfigPage) f) => _with([for (final p in pages) f(p)]);
  DeckConfig _mapBlocks(ConfigBlock Function(ConfigBlock) f) =>
      _mapPages((p) => p.copyWith(blocks: [for (final b in p.blocks) f(b)]));
  DeckConfig _mapButtons(DeckButton? Function(DeckButton?) f) =>
      _mapBlocks((b) => b.copyWith(buttons: [for (final x in b.buttons) f(x)]));
  DeckConfig _put(Spot spot, DeckButton? button) =>
      _mapBlocks((b) => b.id == spot.block ? b.copyWith(buttons: [...b.buttons]..[spot.index] = button) : b);

  Map<String, Object?> toJson() =>
      {'version': version, 'nextId': nextId, 'accent': accent.name, 'pages': [for (final p in pages) p.toJson()]};

  /// Throws if the file is damaged or from another version of the app.
  factory DeckConfig.fromJson(Map<String, Object?> j) {
    if (j['version'] != version) throw FormatException('unsupported version ${j['version']}');
    final config = DeckConfig(
      pages: [for (final p in j['pages']! as List) ConfigPage.fromJson((p as Map).cast())],
      nextId: j['nextId']! as int,
      accent: DeckAccent.values.asNameMap()[j['accent']] ?? DeckAccent.indigo,
    );
    final ids = [
      for (final p in config.pages) p.id,
      for (final b in config.blocks) b.id,
      for (final b in config.buttons) b.id,
    ];
    if (config.pages.isEmpty || config.pages.length > DeckLayout.maxPages) throw const FormatException('bad page count');
    if (!config.blocks.every((b) => DeckBlock.validCount(b.size, b.buttons.length))) throw const FormatException('bad block');
    if (config._ifItFits == null) throw const FormatException('page too full');
    if (ids.toSet().length != ids.length) throw const FormatException('duplicate id');
    if (ids.any((id) => id >= config.nextId)) throw const FormatException('nextId is too low');
    return config;
  }
}

/// What the phone gets to see: names and pictures, never what a button does.
DeckLayout layoutOf(DeckConfig config, String? Function(AppPicture) iconHash) => DeckLayout(accent: config.accent, pages: [
      for (final page in config.pages)
        DeckPage(name: page.name, blocks: [
          for (final block in page.blocks)
            DeckBlock(id: block.id, size: block.size, keys: [
              for (final b in block.buttons)
                if (b == null) null else _keyOf(b, block.size, iconHash),
            ]),
        ]),
    ]);

DeckKey _keyOf(DeckButton b, BlockSize size, String? Function(AppPicture) iconHash) => DeckKey(
      id: b.id,
      label: b.label,
      glyph: b.glyph,
      isApp: b.action is OpenApp,
      widget: switch (b.action) { ShowWidget(:final kind) => kind.widget, _ => null },
      width: b.wantedWidth,
      iconHash: switch (b.picture) {
        null => null,
        final source => iconHash((bundleId: source, pixels: DeckConfig.pixelsFor(size))),
      },
      // A shortcut with a picture of its own says enough with that.
      combo: switch (b.action) {
        SendShortcut(:final combo) when b.glyph == DeckGlyph.keyboard => combo.display,
        _ => null,
      },
    );

/// Open apps as the ids of their buttons. An app on two pages has two.
DeckActivity activityOf(DeckConfig config, OpenApps open) {
  Set<int> idsOf(bool Function(String bundleId) test) => {
        for (final b in config.buttons)
          if (b.action case OpenApp(:final bundleId) when test(bundleId)) b.id,
      };
  return DeckActivity(running: idsOf(open.running.contains), active: idsOf((id) => id == open.active));
}

/// Adds https:// where it is missing. Null unless the result is an http or
/// https address.
String? normalizeUrl(String input) {
  var text = input.trim();
  final explicit = RegExp(r'^https?://', caseSensitive: false).hasMatch(text);
  if (!explicit) {
    // "github.com:8080" is a host with a port, "mailto:me" is another scheme.
    final otherScheme = RegExp(r'^[a-z][a-z0-9+.-]*:(?!\d+(?:[/?#]|$))', caseSensitive: false);
    if (otherScheme.hasMatch(text)) return null;
    text = 'https://$text';
  }
  if (text.contains(RegExp(r'\s'))) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  // A bare word is far more likely an unfinished address than an intranet host.
  if (!explicit && uri.host != 'localhost' && !RegExp(r'[^.]\.[^.]').hasMatch(uri.host)) return null;
  return text.replaceFirst(RegExp('^${uri.scheme}', caseSensitive: false), uri.scheme);
}
