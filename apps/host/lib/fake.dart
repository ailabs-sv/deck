import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:flutter/painting.dart';
import 'package:mac_actions/mac_actions.dart';

import 'agent_usage.dart';

/// For `--dart-define=FAKE=true`: more apps than [FakeMacActions], with drawn
/// icons, and the Accessibility permission missing until it is asked for.
class DemoMacActions extends FakeMacActions {
  DemoMacActions() {
    accessibility = false;
    apps = [
      for (final name in _names)
        MacApp(bundleId: _ids[name] ?? 'demo.$name', name: name, path: '/Applications/$name.app'),
    ];
    openApps = const OpenApps(
      running: {'com.apple.finder', 'com.apple.Safari', 'com.apple.Notes', 'demo.Music', 'demo.Visual Studio Code'},
      active: 'com.apple.Safari',
    );
  }

  static const _ids = {
    'Finder': 'com.apple.finder',
    'Notes': 'com.apple.Notes',
    'Safari': 'com.apple.Safari',
    'Terminal': 'com.apple.Terminal',
  };
  static const _names = [
    'App Store', 'Books', 'Calculator', 'Calendar', 'Claude', 'Figma', 'Finder', 'Mail', 'Maps', 'Messages', 'Music', 'Notes',
    'Photos', 'Reminders', 'Safari', 'Terminal', 'Visual Studio Code', 'Weather',
  ];

  @override
  Future<void> requestAccessibility() async {
    await super.requestAccessibility();
    Timer(const Duration(seconds: 2), () => accessibility = true);
  }

  static const _gib = 1 << 30;
  final _random = Random(1);
  final _running = Stopwatch()..start();
  var _cpu = .3;
  int _down = 0, _up = 0;

  /// Wanders about, so that the widgets have something to show.
  @override
  Future<SystemStats> systemStats() async {
    final seconds = _running.elapsedMilliseconds / 1000;
    _cpu = (_cpu + (_random.nextDouble() - .5) * .25).clamp(.05, .95);
    _down += _random.nextInt(5000000);
    _up += _random.nextInt(400000);
    return SystemStats(
      cpu: _cpu,
      cores: 12,
      memoryUsed: ((15 + 2 * sin(seconds / 15)) * _gib).round(),
      memoryTotal: 24 * _gib,
      diskFree: 212000000000,
      diskTotal: 494000000000,
      networkIn: _down,
      networkOut: _up,
      battery: max(.05, .8 - seconds / 6000),
      minutesLeft: max(5, 130 - seconds ~/ 60),
      volume: .5,
      micMuted: micMuted,
    );
  }

  @override
  Future<Uint8List?> appIcon(String bundleId, {int size = 128}) async {
    final index = apps.indexWhere((a) => a.bundleId == bundleId);
    if (index < 0) return null;
    final recorder = PictureRecorder();
    final side = size.toDouble();
    Canvas(recorder)
      ..drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(side * .08, side * .08, side * .84, side * .84), Radius.circular(side * .2)),
        Paint()..color = HSLColor.fromAHSL(1, index * 67 % 360, .7, .5).toColor(),
      )
      ..drawCircle(Offset(side / 2, side / 2), side * .2, Paint()..color = const Color(0xFFFFFFFF));
    final image = await recorder.endRecording().toImage(size, size);
    final png = await image.toByteData(format: ImageByteFormat.png);
    image.dispose();
    return png!.buffer.asUint8List();
  }
}

/// Two agents, one of them nearly used up.
class DemoAgentUsage implements AgentUsage {
  @override
  Future<List<Agent>> find() async => const [(id: 'claude', name: 'Claude'), (id: 'codex', name: 'Codex')];

  @override
  Future<DeckReading?> read(String agentId) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    return agentId == 'claude'
        ? const DeckReading(text: '62%', detail: 'resets in 1h 39m', level: .62, rows: [
            DeckReadingRow(label: 'Session', level: .62, text: '62%', detail: '1h 39m'),
            DeckReadingRow(label: 'Week', level: .83, text: '83%', detail: '5d 14h'),
            DeckReadingRow(label: 'Fable', level: .71, text: '71%', detail: '5d 14h'),
          ])
        : const DeckReading(text: '8%', detail: 'resets in 2d 3h', level: .08, rows: [
            DeckReadingRow(label: 'Session', level: .4, text: '40%', detail: '3h 5m'),
            DeckReadingRow(label: 'Week', level: .08, text: '8%', detail: '2d 3h'),
          ]);
  }
}

/// A link to a pretend phone that turns up after two seconds.
DeckLink demoLink() {
  final (mac, phone) = FakeLink.pair();
  unawaited(DeckSession(link: phone, cache: MemoryCache()).start());
  Timer(const Duration(seconds: 2), () => mac.setStatus(LinkStatus.connected));
  return mac;
}
