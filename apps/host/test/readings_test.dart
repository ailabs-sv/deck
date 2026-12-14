import 'dart:async';

import 'package:deck_host/deck_config.dart';
import 'package:deck_host/readings.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

import 'support.dart';

class _Mac extends FakeMacActions {
  var samples = 0;
  Completer<void>? hold;
  SystemStats Function()? stats;

  @override
  Future<SystemStats> systemStats() async {
    samples++;
    final s = stats?.call() ?? await super.systemStats();
    await hold?.future;
    return s;
  }
}

SystemStats stats({
  double cpu = .42,
  int down = 0,
  int up = 0,
  double? battery = .8,
  bool charging = false,
  int? minutesLeft,
  bool? micMuted = false,
}) =>
    SystemStats(
      cpu: cpu,
      cores: 12,
      memoryUsed: (15.2 * (1 << 30)).round(),
      memoryTotal: 24 << 30,
      diskFree: 212000000000,
      diskTotal: 494000000000,
      networkIn: down,
      networkOut: up,
      battery: battery,
      charging: charging,
      minutesLeft: minutesLeft,
      micMuted: micMuted,
    );

void main() {
  late _Mac mac;
  late FakeAgents agents;
  late Readings readings;
  late Duration slept;
  var rings = 0;

  /// In the fake time of [tester], starting at 14:04:50 on Monday 14 December.
  void start(WidgetTester tester, List<ButtonAction> widgets, {bool use24Hours = true}) {
    mac = _Mac()..stats = stats;
    agents = FakeAgents();
    rings = 0;
    slept = Duration.zero;
    final begin = tester.binding.clock.now(), noon = DateTime(2026, 12, 14, 14, 4, 50);
    readings = Readings(
      mac,
      agents: agents,
      ring: () => rings++,
      now: () => noon.add(tester.binding.clock.now().difference(begin) + slept),
      use24Hours: () => use24Hours,
    )..show(deckOf(widgets));
  }

  testWidgets('the words for each measurement', (tester) async {
    const all = [
      ShowWidget(WidgetKind.cpu),
      ShowWidget(WidgetKind.memory),
      ShowWidget(WidgetKind.disk),
      ShowWidget(WidgetKind.battery),
      ShowWidget(WidgetKind.network),
      ShowWidget(WidgetKind.microphone),
    ];
    start(tester, all);
    DeckReading? of(ButtonAction a) => readings.values.value[deckOf(all).buttons.firstWhere((b) => b.action == a).id];
    await tester.pump();
    expect(of(all[0]), const DeckReading(text: '42%', detail: '12 cores', level: .42, trend: [.42]));
    expect(of(all[1]), const DeckReading(text: '15.2 GB', detail: 'of 24 GB', level: .63, trend: [.63]));
    expect(of(all[2]), const DeckReading(text: '212 GB', detail: 'free of 494 GB', level: .57));
    expect(of(all[3]), const DeckReading(text: '80%', level: .8));
    expect(of(all[4]), isNull, reason: 'a rate needs two samples');
    expect(of(all[5]), const DeckReading(text: 'On', on: false));

    mac.stats = () => stats(down: 2400000, up: 160000, minutesLeft: 130, micMuted: true);
    await tester.pump(Readings.samplePause);
    expect(of(all[3]), const DeckReading(text: '80%', detail: '2h 10m left', level: .8));
    expect(of(all[4]), const DeckReading(text: '1.2 MB/s', detail: '↑ 80 KB/s'));
    expect(of(all[5]), const DeckReading(text: 'Muted', on: true));

    mac.stats = () => stats(down: 10, up: 10, charging: true, minutesLeft: 60, micMuted: null);
    await tester.pump(Readings.samplePause);
    expect(of(all[3])!.detail, 'Charging');
    expect(of(all[4])!.text, '1.2 MB/s', reason: 'counters that go back say nothing');
    expect(of(all[5]), const DeckReading(text: 'None'));

    mac.stats = () => stats(battery: null);
    await tester.pump(Readings.samplePause);
    expect(of(all[3]), const DeckReading(text: 'Power'));
    readings.dispose();
  });

  test('network rates', () {
    expect(
      [for (final r in [0, 400, 80000, 999499, 999500, 1.24e6, 9.96e6, 120e6, 1.2e9]) networkRate(r.toDouble())],
      ['0 KB/s', '0 KB/s', '80 KB/s', '999 KB/s', '1.0 MB/s', '1.2 MB/s', '10 MB/s', '120 MB/s', '1.2 GB/s'],
    );
  });

  testWidgets('measures only while somebody can see a widget that needs it', (tester) async {
    const cpu = ShowWidget(WidgetKind.cpu);
    start(tester, const [cpu]);
    await tester.pump(const Duration(seconds: 9));
    expect(mac.samples, 5);

    readings.windowVisible = false;
    await tester.pump(const Duration(minutes: 5));
    expect(mac.samples, 5);

    readings.phoneConnected = true;
    await tester.pump();
    expect(mac.samples, 6, reason: 'at once');
    await tester.pump(const Duration(seconds: 2));
    expect(mac.samples, 7);

    readings.show(deckOf(const [ShowWidget(WidgetKind.clock)]));
    await tester.pump(const Duration(minutes: 1));
    expect(mac.samples, 7, reason: 'the clock needs no measurements');
    readings.phoneConnected = false;
    // The test fails by itself if a timer is left, since nothing is disposed.
  });

  testWidgets('the trend is bounded, and what looks the same is not sent again', (tester) async {
    const battery = ShowWidget(WidgetKind.battery), cpu = ShowWidget(WidgetKind.cpu);
    start(tester, const [battery]);
    await tester.pump();
    var changes = 0;
    readings.values.addListener(() => changes++);
    mac.stats = () => stats(battery: .801, cpu: .9);
    await tester.pump(const Duration(seconds: 20));
    expect(changes, 0);

    readings.show(deckOf(const [cpu]));
    for (var i = 0; i < DeckReading.maxTrend + 5; i++) {
      mac.stats = () => stats(cpu: i / 100);
      await tester.pump(Readings.samplePause);
    }
    final trend = readings.values.value.values.single.trend;
    expect((trend.length, trend.last), (DeckReading.maxTrend, .44));
    readings.dispose();
  });

  testWidgets('no rate is made up over a nap', (tester) async {
    start(tester, const [ShowWidget(WidgetKind.network)]);
    await tester.pump();
    mac.stats = () => stats(down: 2000000);
    await tester.pump(Readings.samplePause);
    expect(readings.values.value.values.single.text, '1.0 MB/s');
    slept = const Duration(hours: 1);
    mac.stats = () => stats(down: 900000000);
    await tester.pump(Readings.samplePause);
    expect(readings.values.value.values.single.text, '1.0 MB/s');
    mac.stats = () => stats(down: 900000000);
    await tester.pump(Readings.samplePause);
    expect(readings.values.value.values.single.text, '0 KB/s');
    readings.dispose();
  });

  testWidgets('the clock changes on the minute, also after a nap', (tester) async {
    start(tester, const [ShowWidget(WidgetKind.clock)]);
    DeckReading clock() => readings.values.value.values.single;
    expect(clock(), const DeckReading(text: '14:04', detail: 'Mon 14 Dec'));
    await tester.pump(const Duration(milliseconds: 9990));
    expect(clock().text, '14:04');
    await tester.pump(const Duration(milliseconds: 10));
    expect(clock().text, '14:05');
    slept = const Duration(hours: 10);
    await tester.pump(const Duration(seconds: 10));
    expect(clock(), const DeckReading(text: '00:05', detail: 'Tue 15 Dec'));
    readings.dispose();

    start(tester, const [ShowWidget(WidgetKind.clock)], use24Hours: false);
    expect(clock().text, '2:04 PM');
    slept = const Duration(hours: 10);
    readings.phoneConnected = true;
    expect(clock().text, '12:04 AM');
    readings.dispose();
  });

  testWidgets('keep awake says for how long, and ends with its button', (tester) async {
    const caffeine = ShowWidget(WidgetKind.caffeine);
    start(tester, const [caffeine]);
    DeckReading shown() => readings.values.value.values.single;
    expect(shown(), const DeckReading(text: 'Off', on: false));
    expect(await readings.tap(caffeine), MacActionResult.ok);
    expect((mac.awake, shown()), (true, const DeckReading(text: 'On', detail: 'Just now', on: true)));
    await tester.pump(const Duration(minutes: 1));
    expect(shown().detail, 'For 1m');
    await tester.pump(const Duration(minutes: 64));
    expect(shown().detail, 'For 1h 5m');

    // Two taps at once are off and on again.
    await Future.wait([readings.tap(caffeine), readings.tap(caffeine)]);
    expect(mac.calls, ['keepAwake true', 'keepAwake false', 'keepAwake true']);

    readings.show(deckOf(const [copy]));
    await tester.pump();
    expect(mac.awake, isFalse);
    readings.show(deckOf(const [caffeine]));
    await readings.tap(caffeine);
    await readings.release();
    expect((mac.awake, shown().text), (false, 'Off'));
    readings.dispose();
    await tester.pump();
  });

  testWidgets('the microphone, with a measurement on its way that is out of date', (tester) async {
    const microphone = ShowWidget(WidgetKind.microphone);
    start(tester, const [microphone]);
    mac.stats = null;
    await tester.pump(const Duration(seconds: 1));
    DeckReading shown() => readings.values.value.values.single;
    mac.hold = Completer();
    await tester.pump(Readings.samplePause);
    expect(await readings.tap(microphone), MacActionResult.ok);
    expect((mac.micMuted, shown().text), (true, 'Muted'));
    mac.hold!.complete();
    await tester.pump();
    expect(shown().text, 'Muted');
    await readings.tap(microphone);
    expect((mac.micMuted, shown().text), (false, 'On'));

    mac.micMuted = null;
    await tester.pump(Readings.samplePause);
    expect((shown().text, await readings.tap(microphone)), ('None', MacActionResult.failed));
    readings.dispose();
  });

  testWidgets('the focus timer starts, pauses, rings and resets', (tester) async {
    const timer = ShowWidget(WidgetKind.timer);
    start(tester, const [timer]);
    DeckReading shown() => readings.values.value.values.single;
    expect(shown(), const DeckReading(text: '25:00', detail: 'Tap to start', level: 1));
    await readings.tap(timer);
    expect(shown(), const DeckReading(text: '25:00', detail: 'Tap to pause', level: 1));
    var changes = 0;
    readings.values.addListener(() => changes++);
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect((shown().text, shown().level, changes), ('23:30', .94, 90));
    await readings.tap(timer);
    expect((shown().text, shown().detail), ('23:30', 'Tap to start'));
    await tester.pump(const Duration(minutes: 3));
    expect((shown().text, changes), ('23:30', 91));

    // It rings on time with nobody looking, and after a nap.
    await readings.tap(timer);
    readings.windowVisible = false;
    changes = 0;
    await tester.pump(const Duration(minutes: 1));
    slept = const Duration(minutes: 20);
    await tester.pump(const Duration(minutes: 2, seconds: 29));
    expect(rings, 0);
    await tester.pump(const Duration(seconds: 1));
    expect((rings, shown()), (1, const DeckReading(text: 'Done', detail: 'Tap to reset', level: 0)));
    await readings.tap(timer);
    expect(shown().text, '25:00');

    // Taken off the deck while it runs: no ringing from nowhere.
    await readings.tap(timer);
    readings.show(deckOf(const [copy]));
    await tester.pump(const Duration(minutes: 30));
    expect(rings, 1);
    // Not disposed: the test fails by itself if a timer is left.
  });

  group('agents', () {
    const good = DeckReading(text: '62%', level: .62, rows: [
      DeckReadingRow(label: 'Session', level: .62, text: '62%', detail: '1h 39m'),
    ]);
    DeckReading? shown([int i = 0]) => readings.values.value[readings.values.value.keys.elementAtOrNull(i)];

    testWidgets('are asked one at a time, every five minutes while visible', (tester) async {
      start(tester, const [copy]);
      final first = Completer<DeckReading?>();
      agents.answers['claude'] = () => first.future;
      agents.answers['codex'] = () async => null;
      readings.show(deckOf(const [claude, codex, claude]));
      await tester.pump();
      expect(agents.asked, ['claude']);
      expect(readings.values.value, isEmpty);
      first.complete(good);
      await tester.pump();
      expect(agents.asked, ['claude', 'codex']);
      expect(readings.values.value.values.map((r) => r.text), ['62%', 'No limits', '62%']);

      await tester.pump(const Duration(minutes: 4, seconds: 59));
      expect(agents.asked, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      expect(agents.asked, hasLength(4));

      readings.windowVisible = false;
      await tester.pump(const Duration(hours: 1));
      expect(agents.asked, hasLength(4));
      readings.windowVisible = true;
      await tester.pump();
      expect(agents.asked, hasLength(6));
      readings.dispose();
    });

    testWidgets('are asked again on a tap, not too often, and after the reset', (tester) async {
      start(tester, const [copy]);
      agents.answers['claude'] = () async => good;
      readings.show(deckOf(const [claude]));
      await tester.pump();
      expect(await readings.tap(claude), MacActionResult.ok);
      await tester.pump(const Duration(seconds: 19));
      expect(agents.asked, hasLength(1));
      agents.answers['claude'] = () async => const DeckReading(text: '1%', rows: [
            DeckReadingRow(label: 'Week', level: .5, text: '50%', detail: '5d 14h'),
            DeckReadingRow(label: 'Session', level: .01, text: '1%', detail: '2m'),
          ]);
      await tester.pump(const Duration(seconds: 1));
      await readings.tap(claude);
      await tester.pump();
      expect((agents.asked.length, shown()!.text), (2, '1%'));
      await tester.pump(const Duration(minutes: 3));
      expect(agents.asked, hasLength(3), reason: 'the session is full again');
      readings.dispose();
    });

    testWidgets('keep the last good answer', (tester) async {
      start(tester, const [claude]);
      await tester.pump();
      expect(shown(), const DeckReading(text: '–', detail: 'No answer'));
      agents.answers['claude'] = () async => good;
      await tester.pump(Readings.agentPause);
      expect(shown(), good);
      agents.answers.clear();
      await tester.pump(Readings.agentPause);
      expect((agents.asked.length, shown()), (3, good));
      readings.dispose();
    });

    test('times back from text', () {
      expect(parseDuration('5d 14h'), const Duration(days: 5, hours: 14));
      expect(parseDuration('1h 39m'), const Duration(hours: 1, minutes: 39));
      expect(parseDuration('12m'), const Duration(minutes: 12));
      expect([parseDuration(null), parseDuration(''), parseDuration('soon')], [null, null, null]);
    });
  });
}
