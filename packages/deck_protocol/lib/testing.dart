/// Fakes for tests and for running either UI without Bluetooth.
library;

import 'dart:async';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import 'deck_protocol.dart';

/// Two links wired together in memory. Messages go through the real codec.
class FakeLink implements DeckLink {
  FakeLink._();

  static (FakeLink mac, FakeLink phone) pair() {
    final a = FakeLink._(), b = FakeLink._();
    a._peer = b;
    b._peer = a;
    return (a, b);
  }

  late final FakeLink _peer;
  final _in = StreamController<DeckMessage>.broadcast();
  final sent = <DeckMessage>[];

  @override
  final ValueNotifier<LinkStatus> status = ValueNotifier(LinkStatus.searching);
  @override
  Stream<DeckMessage> get messages => _in.stream;
  @override
  Future<void> start() async {}

  /// Sets both ends at once.
  void setStatus(LinkStatus s) {
    _peer.status.value = s;
    status.value = s;
  }

  @override
  Future<void> send(DeckMessage message) async {
    if (status.value != LinkStatus.connected) throw StateError('not connected');
    sent.add(message);
    _peer._in.add(DeckMessage.decode(message.encode()));
  }

  @override
  Future<void> dispose() async => _in.close();
}

class MemoryCache implements DeckCache {
  DeckLayout? layout;
  String? hostName;
  final icons = <String, Uint8List>{};

  @override
  Future<DeckLayout?> loadLayout() async => layout;
  @override
  Future<void> saveLayout(DeckLayout l) async => layout = l;
  @override
  Future<String?> loadHostName() async => hostName;
  @override
  Future<void> saveHostName(String name) async => hostName = name;
  @override
  Future<Uint8List?> loadIcon(String hash) async => icons[hash];
  @override
  Future<void> saveIcon(String hash, Uint8List png) async => icons[hash] = png;
  @override
  Future<void> keepOnlyIcons(Set<String> hashes) async => icons.removeWhere((h, _) => !hashes.contains(h));
}

/// Drives the phone UI by hand: set the fields, then call [update].
class FakeDeckController extends ChangeNotifier implements DeckController {
  FakeDeckController({this.layout = sampleLayout, this.status = LinkStatus.connected, this.hostName = 'MacBook Pro'});

  @override
  DeckLayout layout;
  @override
  LinkStatus status;
  @override
  String? hostName;
  @override
  DeckActivity activity = const DeckActivity(running: {1, 2, 3, 5}, active: {1});
  final icons = <String, Uint8List>{};
  final pressed = <int>[];

  /// What the next presses return, after [latency].
  PressStatus result = PressStatus.ok;
  Duration latency = const Duration(milliseconds: 40);

  void update(void Function() change) {
    change();
    notifyListeners();
  }

  @override
  Uint8List? icon(String hash) => icons[hash];
  @override
  Future<PressStatus> press(int keyId, {int? display}) async {
    pressed.add(keyId);
    if (display != null) sentTo.add((keyId, display));
    await Future<void>.delayed(latency);
    return status == LinkStatus.connected ? result : PressStatus.offline;
  }

  /// Presses that named a monitor, as (key, display).
  final sentTo = <(int, int)>[];

  /// As (key, block, index). The layout does not change by itself.
  final moves = <(int, int, int)>[];
  final accents = <DeckAccent>[];
  final readings = <int, ValueNotifier<DeckReading?>>{};

  @override
  List<DeckDisplay> displays = sampleDisplays;

  @override
  ValueNotifier<DeckReading?> reading(int keyId) => readings.putIfAbsent(keyId, () => ValueNotifier(null));

  @override
  Future<PressStatus> move(int keyId, {required int block, required int index}) async {
    moves.add((keyId, block, index));
    await Future<void>.delayed(latency);
    return status == LinkStatus.connected ? result : PressStatus.offline;
  }

  @override
  void setAccent(DeckAccent accent) => accents.add(accent);
}

const sampleDisplays = [
  DeckDisplay(id: 1, name: 'Studio Display', frame: Rect.fromLTWH(0, 0, 2048, 1152)),
  DeckDisplay(id: 2, name: 'Built-in Display', frame: Rect.fromLTWH(2048, 300, 1512, 982)),
];

/// The approved "dense" page, and a second one made mostly of shortcuts.
const sampleLayout = DeckLayout(pages: [
  DeckPage(name: 'Main', blocks: [
    DeckBlock(id: 101, size: BlockSize.big, keys: [DeckKey(id: 1, label: 'Cursor', isApp: true)]),
    DeckBlock(id: 102, size: BlockSize.big, keys: [DeckKey(id: 2, label: 'Figma', isApp: true)]),
    DeckBlock(id: 103, size: BlockSize.panel, keys: [
      DeckKey(id: 3, label: 'Chrome', isApp: true),
      DeckKey(id: 4, label: 'Slack', isApp: true),
      DeckKey(id: 5, label: 'Ghostty', isApp: true),
      DeckKey(id: 6, label: 'Notion', isApp: true),
      DeckKey(id: 7, label: 'Linear', isApp: true),
      DeckKey(id: 8, label: 'Claude', isApp: true),
      DeckKey(id: 9, label: 'Discord', isApp: true),
      DeckKey(id: 10, label: 'Raycast', isApp: true),
      DeckKey(id: 11, label: 'Xcode', isApp: true),
      DeckKey(id: 12, label: 'Granola', isApp: true),
      DeckKey(id: 13, label: 'Calendar', isApp: true),
      DeckKey(id: 14, label: 'Music', isApp: true),
    ]),
    DeckBlock(id: 104, size: BlockSize.panel, keys: [
      DeckKey(id: 15, label: 'Copy', glyph: DeckGlyph.copy),
      DeckKey(id: 16, label: 'Paste', glyph: DeckGlyph.paste),
      DeckKey(id: 17, label: 'Undo', glyph: DeckGlyph.undo),
      DeckKey(id: 18, label: 'Redo', glyph: DeckGlyph.redo),
    ]),
    DeckBlock(id: 105, size: BlockSize.wide, keys: [DeckKey(id: 19, label: 'Screenshot', glyph: DeckGlyph.screenshot)]),
    DeckBlock(id: 106, size: BlockSize.wide, keys: [DeckKey(id: 20, label: 'Lock', glyph: DeckGlyph.lock)]),
    DeckBlock(id: 107, size: BlockSize.wide, keys: [
      DeckKey(id: 21, label: 'Commands', glyph: DeckGlyph.keyboard, combo: '⇧⌘P'),
    ]),
    DeckBlock(id: 108, size: BlockSize.wide, keys: [
      DeckKey(id: 22, label: 'Reload', glyph: DeckGlyph.keyboard, combo: '⌘R'),
    ]),
  ]),
  DeckPage(name: 'Design', blocks: [
    DeckBlock(id: 109, size: BlockSize.panel, keys: [
      DeckKey(id: 23, label: 'Figma', isApp: true),
      DeckKey(id: 24, label: 'Cursor', isApp: true),
      DeckKey(id: 25, label: 'GitHub', glyph: DeckGlyph.link),
      null,
    ]),
    DeckBlock(id: 110, size: BlockSize.wide, keys: [
      DeckKey(id: 26, label: 'Frame', glyph: DeckGlyph.keyboard, combo: 'F'),
    ]),
    DeckBlock(id: 111, size: BlockSize.wide, keys: [
      DeckKey(id: 27, label: 'Component', glyph: DeckGlyph.keyboard, combo: '⌥⌘K'),
    ]),
    DeckBlock(id: 112, size: BlockSize.wide, keys: [
      DeckKey(id: 28, label: 'Zoom to fit', glyph: DeckGlyph.keyboard, combo: '⇧1'),
    ]),
  ]),
]);
