
import 'dart:convert';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

final png = Uint8List.fromList(List.generate(5000, (i) => i % 251));
final pngHash = contentHash(png);

DeckLayout layoutWithIcon(String label) => DeckLayout(pages: [
      DeckPage(name: 'P', blocks: [
        DeckBlock(id: 2, size: BlockSize.big, keys: [DeckKey(id: 1, label: label, iconHash: pngHash, isApp: true)]),
      ]),
    ]);

const cpu = DeckReading(text: '42%', detail: '8 cores', level: .42, trend: [.1, .42]);
const limits = DeckReading(text: '66%', level: .66, rows: [
  DeckReadingRow(label: 'Session', level: .66, text: '66%', detail: '1h 39m'),
  DeckReadingRow(label: 'Week', level: .93, text: '93%'),
]);

/// One widget, with key id 5.
const widgetLayout = DeckLayout(accent: DeckAccent.pink, pages: [
  DeckPage(name: 'P', blocks: [
    DeckBlock(id: 4, size: BlockSize.wide, keys: [DeckKey(id: 5, label: 'CPU', widget: DeckWidget.meter)]),
  ]),
]);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('messages', () {
    test('every type survives a round trip', () {
      final all = <DeckMessage>[
        const HelloMessage(layoutHash: 'abc'),
        const HelloMessage(),
        const WelcomeMessage(hostName: 'Mac de José 🎛'),
        const LayoutMessage(sampleLayout),
        IconRequestMessage([pngHash]),
        IconMessage(pngHash, png),
        const PressMessage(seq: 3, keyId: 9),
        const AckMessage(seq: 3, status: PressStatus.needsPermission),
        const ActivityMessage(DeckActivity(running: {1, 2}, active: {2})),
        const ActivityMessage(DeckActivity.none),
        const PressMessage(seq: 3, keyId: 9, display: 4),
        const ReadingsMessage({7: cpu, 8: limits, 9: DeckReading(text: 'On', on: true)}),
        const DisplaysMessage(sampleDisplays),
        const MoveMessage(seq: 4, keyId: 9, block: 2, index: 3),
        const AccentMessage(DeckAccent.teal),
      ];
      for (final m in all) {
        final back = DeckMessage.decode(m.encode());
        expect(back.runtimeType, m.runtimeType);
        expect(back.encode(), m.encode());
      }
    });

    test('garbage throws FormatException and nothing else', () {
      for (final b in [
        <int>[], [0], [99, 1], [1], [3, 0x7b, 0x7d], [5, 1, 2], [6, ...'{"s":"x","k":1}'.codeUnits],
        [7, ...'{"s":1,"r":"nope"}'.codeUnits], [4, ...'{"h":[1]}'.codeUnits], [1, 0xff, 0xfe],
        [5, ...List.filled(40, 0xff)], [8, ...'{"r":["x"],"a":[]}'.codeUnits], [8, ...'{"r":[1]}'.codeUnits],
        [9, ...'{"x":{"t":""}}'.codeUnits], [9, ...'{"1":{}}'.codeUnits], [10, ...'{"d":[{"i":1,"n":"","f":[0,0,0,0]}]}'.codeUnits],
        [11, ...'{"s":1,"k":1}'.codeUnits], [12, ...'{"c":"red"}'.codeUnits],
      ]) {
        expect(() => DeckMessage.decode(Uint8List.fromList(b)), throwsFormatException, reason: '$b');
      }
    });

    test('a layout the phone could not draw is refused', () {
      DeckLayout back(List<DeckBlock> blocks) => DeckLayout.fromJson(
          (jsonDecode(jsonEncode(DeckLayout(pages: [DeckPage(name: 'P', blocks: blocks)]).toJson())) as Map).cast());
      DeckBlock block(BlockSize size, int count, {int id = 1}) => DeckBlock(id: id, size: size, keys: List.filled(count, null));
      for (final (size, good) in [(BlockSize.big, {1}), (BlockSize.wide, {1}), (BlockSize.panel, {4, 8, 12, 16})]) {
        for (var n = 0; n <= 20; n++) {
          expect(() => back([block(size, n)]), good.contains(n) ? returnsNormally : throwsFormatException, reason: '$size $n');
        }
      }
      expect(() => back([for (var i = 0; i < 65; i++) block(BlockSize.wide, 1, id: i)]), throwsFormatException);
      expect(() => back([block(BlockSize.wide, 1), block(BlockSize.big, 1)]), throwsFormatException);
      // The format from before blocks, which an old phone may still have cached.
      expect(() => DeckMessage.decode(Uint8List.fromList([3, ...'{"p":[{"n":"Main","s":[null]}]}'.codeUnits])),
          throwsFormatException);
    });

    test('layout hash follows visible changes', () {
      expect(layoutWithIcon('a').hash, layoutWithIcon('a').hash);
      expect(layoutWithIcon('a').hash, isNot(layoutWithIcon('b').hash));
    });
  });

  group('sessions', () {
    late FakeLink mac, phone;
    late ValueNotifier<DeckLayout> layout;
    late ValueNotifier<DeckActivity> activity;
    late ValueNotifier<Map<int, DeckReading>> readings;
    late ValueNotifier<List<DeckDisplay>> displays;
    final sentTo = <int?>[], moved = <(int, int, int)>[], accents = <DeckAccent>[];
    late MemoryCache cache;
    late DeckSession deck;
    final pressed = <int>[];
    late Future<PressStatus> Function(int) onPress;

    setUp(() async {
      for (final list in [pressed, sentTo, moved, accents]) {
        list.clear();
      }
      readings = ValueNotifier({});
      displays = ValueNotifier(sampleDisplays);
      onPress = (id) async {
        pressed.add(id);
        return PressStatus.ok;
      };
      (mac, phone) = FakeLink.pair();
      layout = ValueNotifier(layoutWithIcon('one'));
      activity = ValueNotifier(DeckActivity.none);
      cache = MemoryCache();
      await HostSession(
        link: mac,
        hostName: 'Mac',
        layout: layout,
        activity: activity,
        icon: (h) async => h == pngHash ? png : null,
        readings: readings,
        displays: displays,
        onPress: (id, display) {
          sentTo.add(display);
          return onPress(id);
        },
        onMove: (id, block, index) async {
          moved.add((id, block, index));
          layout.value = layoutWithIcon('moved');
          return PressStatus.ok;
        },
        onAccent: accents.add,
      ).start();
      deck = DeckSession(link: phone, cache: cache, pressTimeout: const Duration(milliseconds: 100));
      await deck.start();
    });

    test('first connection delivers name, layout and icons, and caches them', () async {
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(deck.hostName, 'Mac');
      expect(deck.layout, layout.value);
      expect(deck.icon(pngHash), png);
      expect((cache.layout, cache.hostName, cache.icons.keys.single), (layout.value, 'Mac', pngHash));
    });

    test('reconnecting with a current cache sends no layout or icon again', () async {
      mac.setStatus(LinkStatus.connected);
      await settle();
      mac.setStatus(LinkStatus.searching);
      mac.sent.clear();
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect([for (final m in mac.sent) m.runtimeType], [WelcomeMessage, ActivityMessage, DisplaysMessage]);
    });

    test('activity arrives on connecting and on change, and ends with the connection', () async {
      activity.value = const DeckActivity(running: {1});
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(deck.activity, const DeckActivity(running: {1}));
      activity.value = const DeckActivity(running: {1}, active: {1});
      await settle();
      expect(deck.activity.active, {1});
      mac.sent.clear();
      activity.value = const DeckActivity(running: {1}, active: {1});
      await settle();
      expect(mac.sent, isEmpty);
      mac.setStatus(LinkStatus.searching);
      expect(deck.activity, DeckActivity.none);
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(deck.activity.active, {1});
    });

    test('edits arrive live, including ones made while disconnected', () async {
      mac.setStatus(LinkStatus.connected);
      await settle();
      layout.value = layoutWithIcon('two');
      await settle();
      expect(deck.layout, layout.value);
      mac.setStatus(LinkStatus.searching);
      layout.value = layoutWithIcon('three');
      await settle();
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(deck.layout, layout.value);
    });

    test('readings reach their widget alone, and only when they changed', () async {
      layout.value = widgetLayout;
      readings.value = {5: cpu, 99: cpu};
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(deck.layout.accent, DeckAccent.pink);
      expect((deck.reading(5).value, deck.reading(99).value), (cpu, null));
      mac.sent.clear();
      var notified = 0;
      deck.addListener(() => notified++);
      readings.value = {5: cpu, 99: cpu};
      await settle();
      expect(mac.sent, isEmpty);
      readings.value = {5: limits, 99: cpu};
      await settle();
      expect((mac.sent.single as ReadingsMessage).readings, {5: limits});
      expect((deck.reading(5).value, notified), (limits, 0));
      mac.setStatus(LinkStatus.searching);
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect((mac.sent.last as ReadingsMessage).readings.keys, {5, 99});
    });

    test('a widget added while connected gets its reading after the layout', () async {
      mac.setStatus(LinkStatus.connected);
      await settle();
      layout.value = widgetLayout;
      readings.value = {5: cpu};
      await settle();
      expect(deck.reading(5).value, cpu);
    });

    test('monitors arrive, and only a known one can be chosen', () async {
      expect(deck.displays, isEmpty);
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(deck.displays, sampleDisplays);
      expect(await deck.press(1, display: 2), PressStatus.ok);
      expect(await deck.press(1, display: 77), PressStatus.cannotMove);
      expect(await deck.press(1, display: DeckDisplay.other), PressStatus.ok);
      expect(sentTo, [2, DeckDisplay.other]);
      displays.value = [sampleDisplays.first];
      await settle();
      expect(deck.displays, [sampleDisplays.first]);
      mac.setStatus(LinkStatus.searching);
      expect(deck.displays, isEmpty);
    });

    test('a move is done when the new layout is here', () async {
      expect(await deck.move(1, block: 2, index: 0), PressStatus.offline);
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(await deck.move(1, block: 2, index: 0), PressStatus.ok);
      expect(deck.layout, layoutWithIcon('moved'));
      expect(await deck.move(42, block: 2, index: 0), PressStatus.unknownKey);
      expect(moved, [(1, 2, 0)]);
      deck.setAccent(DeckAccent.lime);
      await settle();
      expect(accents, [DeckAccent.lime]);
    });

    test('press reports every outcome', () async {
      expect(await deck.press(1), PressStatus.offline);
      mac.setStatus(LinkStatus.connected);
      await settle();
      expect(await deck.press(1), PressStatus.ok);
      expect(await deck.press(42), PressStatus.unknownKey);
      expect(pressed, [1]);
      onPress = (_) => throw 'boom';
      expect(await deck.press(1), PressStatus.failed);
      onPress = (_) => Future.delayed(const Duration(seconds: 1), () => PressStatus.ok);
      expect(await deck.press(1), PressStatus.timeout);
      final p = deck.press(1);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      mac.setStatus(LinkStatus.searching);
      expect(await p, PressStatus.offline);
    });
  });
}
