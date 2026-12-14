import 'package:deck_protocol/deck_protocol.dart';
import 'package:mac_actions/mac_actions.dart';

import 'agent_usage.dart';
import 'deck_config.dart';
import 'live.dart';

typedef ShortcutPreset = ({String label, DeckGlyph glyph, KeyCombo combo});

const _cmd = {KeyModifier.command};

const shortcutPresets = <ShortcutPreset>[
  (label: 'Copy', glyph: DeckGlyph.copy, combo: KeyCombo.copy),
  (label: 'Paste', glyph: DeckGlyph.paste, combo: KeyCombo.paste),
  (label: 'Cut', glyph: DeckGlyph.cut, combo: KeyCombo(keyCode: 0x07, keyLabel: 'X', modifiers: _cmd)),
  (label: 'Undo', glyph: DeckGlyph.undo, combo: KeyCombo(keyCode: 0x06, keyLabel: 'Z', modifiers: _cmd)),
  (
    label: 'Redo',
    glyph: DeckGlyph.redo,
    combo: KeyCombo(keyCode: 0x06, keyLabel: 'Z', modifiers: {KeyModifier.shift, KeyModifier.command}),
  ),
  (label: 'Screenshot', glyph: DeckGlyph.screenshot, combo: KeyCombo.screenshot),
  (
    label: 'Lock',
    glyph: DeckGlyph.lock,
    combo: KeyCombo(keyCode: 0x0C, keyLabel: 'Q', modifiers: {KeyModifier.control, KeyModifier.command}),
  ),
];

/// The label and icon a new button starts with. The label goes to the phone,
/// so it must not give away the address.
({String label, DeckGlyph glyph}) defaultLook(ButtonAction action) {
  switch (action) {
    case OpenApp(:final name):
      return (label: name, glyph: DeckGlyph.app);
    case SendShortcut(:final combo):
      for (final p in shortcutPresets) {
        if (p.combo == combo) return (label: p.label, glyph: p.glyph);
      }
      return (label: 'Shortcut', glyph: DeckGlyph.keyboard);
    case OpenUrl(:final url):
      final name = Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '').split('.').first;
      final readable = RegExp(r'^[a-z][a-z-]+$').hasMatch(name) && name != 'localhost';
      return (label: readable ? name[0].toUpperCase() + name.substring(1) : 'Website', glyph: DeckGlyph.link);
    case ShowWidget(:final kind, :final label):
      return (label: label, glyph: kind.glyph);
    case ControlMeeting(:final control):
      return switch (control) {
        MeetingControl.mute => (label: 'Mute', glyph: DeckGlyph.mic),
        MeetingControl.camera => (label: 'Camera', glyph: DeckGlyph.camera),
        MeetingControl.hand => (label: 'Hand', glyph: DeckGlyph.hand),
        MeetingControl.leave => (label: 'Leave', glyph: DeckGlyph.leave),
      };
    case RunCommand(:final command):
      return switch (command) {
        SystemCommand.playPause => (label: 'Play/Pause', glyph: DeckGlyph.play),
        SystemCommand.next => (label: 'Next', glyph: DeckGlyph.next),
        SystemCommand.previous => (label: 'Previous', glyph: DeckGlyph.previous),
        SystemCommand.volumeUp => (label: 'Volume up', glyph: DeckGlyph.volumeUp),
        SystemCommand.volumeDown => (label: 'Volume down', glyph: DeckGlyph.volumeDown),
        SystemCommand.mute => (label: 'Mute', glyph: DeckGlyph.mute),
        SystemCommand.displayOff => (label: 'Display off', glyph: DeckGlyph.displayOff),
      };
  }
}

/// macOS virtual key codes (kVK_*) by the label they have on a US keyboard.
const macKeys = <String, int>{
  'A': 0x00, 'B': 0x0B, 'C': 0x08, 'D': 0x02, 'E': 0x0E, 'F': 0x03, 'G': 0x05, 'H': 0x04, 'I': 0x22,
  'J': 0x26, 'K': 0x28, 'L': 0x25, 'M': 0x2E, 'N': 0x2D, 'O': 0x1F, 'P': 0x23, 'Q': 0x0C, 'R': 0x0F,
  'S': 0x01, 'T': 0x11, 'U': 0x20, 'V': 0x09, 'W': 0x0D, 'X': 0x07, 'Y': 0x10, 'Z': 0x06,
  '0': 0x1D, '1': 0x12, '2': 0x13, '3': 0x14, '4': 0x15, '5': 0x17, '6': 0x16, '7': 0x1A, '8': 0x1C, '9': 0x19,
  'Space': 0x31, 'Return': 0x24, 'Tab': 0x30, 'Escape': 0x35, 'Delete': 0x33, 'Forward delete': 0x75,
  '←': 0x7B, '→': 0x7C, '↑': 0x7E, '↓': 0x7D,
  'Home': 0x73, 'End': 0x77, 'Page up': 0x74, 'Page down': 0x79,
  '-': 0x1B, '=': 0x18, '[': 0x21, ']': 0x1E, r'\': 0x2A, ';': 0x29, "'": 0x27, ',': 0x2B, '.': 0x2F, '/': 0x2C,
  '`': 0x32,
  'F1': 0x7A, 'F2': 0x78, 'F3': 0x63, 'F4': 0x76, 'F5': 0x60, 'F6': 0x61, 'F7': 0x62, 'F8': 0x64, 'F9': 0x65,
  'F10': 0x6D, 'F11': 0x67, 'F12': 0x6F, 'F13': 0x69, 'F14': 0x6B, 'F15': 0x71, 'F16': 0x6A, 'F17': 0x40,
  'F18': 0x4F, 'F19': 0x50, 'F20': 0x5A,
};

/// This app. It is no use on its own deck.
const ownBundleId = 'dev.wmorales.deckHost';

/// Apps most people want within reach, the likeliest first.
const _wellKnown = [
  'com.todesktop.230313mzl4w4u92', // Cursor
  'com.microsoft.VSCode', 'com.apple.dt.Xcode', 'com.figma.Desktop', 'com.google.Chrome', 'company.thebrowser.Browser',
  'com.apple.Safari', 'org.mozilla.firefox', 'com.tinyspeck.slackmacgap', 'com.microsoft.teams2', 'us.zoom.xos',
  'com.mitchellh.ghostty', 'com.googlecode.iterm2', 'com.apple.Terminal', 'notion.id', 'md.obsidian', 'com.linear',
  'com.anthropic.claudefordesktop', 'com.openai.chat', 'com.hnc.Discord', 'net.whatsapp.WhatsApp', 'com.apple.mail',
  'com.apple.MobileSMS', 'com.apple.iCal', 'com.apple.Notes', 'com.apple.reminders', 'com.spotify.client',
  'com.apple.Music', 'com.apple.Photos', 'com.apple.Maps', 'com.apple.Preview', 'com.apple.calculator',
  'com.apple.systempreferences',
  'com.apple.finder', // Always open, so that says nothing about wanting it.
];

/// The deck a new user starts with: the open apps, filled up with well-known
/// ones, then actions. Always without empty spots.
DeckConfig defaultConfig(List<MacApp> installed, OpenApps open) {
  // Unknown ones come after the rest, but before the Finder.
  double rank(String id) => _wellKnown.contains(id) ? _wellKnown.indexOf(id).toDouble() : _wellKnown.length - 1.5;
  final byId = {for (final a in installed) if (a.bundleId != ownBundleId) a.bundleId: a};
  final openNow = [for (final id in open.running) if (byId.containsKey(id)) id]
    ..sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : byId[a]!.name.compareTo(byId[b]!.name));
  final apps = [
    for (final id in {...openNow, ..._wellKnown})
      if (byId[id] case final app?) OpenApp(id, name: app.name),
  ];

  final big = apps.take(2);
  final rest = [...apps.skip(2).take(12)];
  // What does not fill a row of the panel gets a block of its own.
  final inPanel = rest.length - rest.length % ConfigBlock.panelColumns;
  final left = rest.skip(inPanel);
  const reload = SendShortcut(KeyCombo(keyCode: 0x0F, keyLabel: 'R', modifiers: _cmd));
  const commands = SendShortcut(
      KeyCombo(keyCode: 0x23, keyLabel: 'P', modifiers: {KeyModifier.shift, KeyModifier.command}));
  SendShortcut preset(String label) => SendShortcut(shortcutPresets.firstWhere((p) => p.label == label).combo);

  var config = const DeckConfig.blank();
  void add(BlockSize size, List<ButtonAction> actions) =>
      config = _withBlock(config, size, actions, names: {reload: 'Reload', commands: 'Commands'});

  for (final a in big) {
    add(BlockSize.big, [a]);
  }
  if (inPanel > 0) add(BlockSize.panel, rest.sublist(0, inPanel));
  add(BlockSize.panel, [for (final label in const ['Copy', 'Paste', 'Undo', 'Redo']) preset(label)]);
  for (final action in [
    ...left,
    preset('Screenshot'),
    preset('Lock'),
    if (left.length.isEven) commands, // So that the last tile has a partner.
    reload,
  ]) {
    add(BlockSize.wide, [action]);
  }
  return config;
}

/// [config] with a page about the Mac itself at the end, or null when there
/// are too many pages already.
DeckConfig? withSystemPage(DeckConfig config, List<Agent> agents) {
  var next = config.addPage('System');
  if (next == null) return null;
  for (final (size, actions) in [
    (BlockSize.big, const [ShowWidget(WidgetKind.cpu)]),
    (BlockSize.big, const [ShowWidget(WidgetKind.memory)]),
    (BlockSize.wide, const [ShowWidget(WidgetKind.disk)]),
    (BlockSize.wide, const [ShowWidget(WidgetKind.network)]),
    (
      BlockSize.panel,
      const [
        ShowWidget(WidgetKind.caffeine),
        ShowWidget(WidgetKind.microphone),
        ShowWidget(WidgetKind.timer),
        ShowWidget(WidgetKind.clock),
      ],
    ),
    for (final a in agents.take(2)) (BlockSize.big, [ShowWidget(WidgetKind.agent, agent: a.id, agentName: a.name)]),
    (
      BlockSize.panel,
      const [
        RunCommand(SystemCommand.previous),
        RunCommand(SystemCommand.playPause),
        RunCommand(SystemCommand.next),
        RunCommand(SystemCommand.mute),
      ],
    ),
  ]) {
    next = _withBlock(next!, size, actions);
  }
  return next;
}

/// Adds a block with these buttons to the end of the last page.
DeckConfig _withBlock(DeckConfig config, BlockSize size, List<ButtonAction> actions, {Map<ButtonAction, String> names = const {}}) {
  var next = config.addBlock(config.pages.last.id, size)!;
  final block = next.pages.last.blocks.last.id;
  for (var rows = 1; rows * ConfigBlock.panelColumns < actions.length; rows++) {
    next = next.addRow(block)!;
  }
  for (final (i, action) in actions.indexed) {
    final look = defaultLook(action);
    next = next.addButton((block: block, index: i), label: names[action] ?? look.label, glyph: look.glyph, action: action);
  }
  return next;
}
