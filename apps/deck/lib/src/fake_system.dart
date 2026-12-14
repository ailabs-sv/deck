import 'dart:math' as math;

import 'package:deck_protocol/deck_protocol.dart';

DeckKey _widget(int id, String label, DeckGlyph glyph, DeckWidget widget) =>
    DeckKey(id: id, label: label, glyph: glyph, widget: widget);

/// Every kind of widget in every size, for the deck without a Mac.
final fakeSystemPage = DeckPage(name: 'System', blocks: [
  DeckBlock(id: 501, size: BlockSize.big, keys: [_widget(100, 'Processor', DeckGlyph.cpu, DeckWidget.meter)]),
  DeckBlock(id: 502, size: BlockSize.big, keys: [_widget(101, 'Claude', DeckGlyph.gauge, DeckWidget.limits)]),
  DeckBlock(id: 503, size: BlockSize.panel, keys: [
    _widget(102, 'Memory', DeckGlyph.memory, DeckWidget.meter),
    _widget(103, 'Limits', DeckGlyph.gauge, DeckWidget.limits),
    _widget(104, 'Time', DeckGlyph.clock, DeckWidget.value),
    _widget(105, 'Mic', DeckGlyph.mic, DeckWidget.toggle),
  ]),
  DeckBlock(id: 504, size: BlockSize.wide, keys: [_widget(106, 'Disk', DeckGlyph.disk, DeckWidget.meter)]),
  DeckBlock(id: 505, size: BlockSize.wide, keys: [_widget(107, 'Battery', DeckGlyph.battery, DeckWidget.value)]),
  DeckBlock(id: 506, size: BlockSize.wide, keys: [_widget(108, 'Keep awake', DeckGlyph.coffee, DeckWidget.toggle)]),
  DeckBlock(id: 507, size: BlockSize.wide, keys: [_widget(109, 'Codex', DeckGlyph.gauge, DeckWidget.limits)]),
  DeckBlock(id: 508, size: BlockSize.big, keys: [_widget(110, 'Timer', DeckGlyph.timer, DeckWidget.value)]),
  DeckBlock(id: 509, size: BlockSize.big, keys: [_widget(111, 'Mute', DeckGlyph.mute, DeckWidget.toggle)]),
]);

/// The readings of [fakeSystemPage], [seconds] after its Mac was started. [on]
/// has the ids of the toggles that are on.
Map<int, DeckReading> fakeReadings(int seconds, Set<int> on, DateTime now) {
  double wave(int at, double period, double low, double high) =>
      low + (high - low) * (.5 + .35 * math.sin(at / period) + .15 * math.sin(at / period * 3.7));
  String percent(double level) => '${(level * 100).round()}%';
  String two(int n) => '$n'.padLeft(2, '0');

  final cpu = wave(seconds, 7, .06, .85), memory = wave(seconds, 40, .55, .8), disk = .71;
  final session = (.42 + seconds / 900) % 1, week = (.18 + seconds / 9000) % 1;
  final left = 1500 - seconds % 1500;
  final rows = [
    DeckReadingRow(label: 'Session', level: session, text: percent(session), detail: '1h 39m'),
    DeckReadingRow(label: 'Week', level: week, text: percent(week), detail: '3d 4h'),
  ];
  final limits = DeckReading(text: percent(session), detail: '1h 39m left', level: session, rows: rows);
  DeckReading toggle(int id, String whenOn, String whenOff) =>
      DeckReading(text: on.contains(id) ? whenOn : whenOff, on: on.contains(id));
  return {
    100: DeckReading(
      text: percent(cpu),
      detail: '10 cores',
      level: cpu,
      trend: [for (var i = DeckReading.maxTrend - 1; i >= 0; i--) wave(seconds - i, 7, .06, .85)],
    ),
    101: limits,
    102: DeckReading(
      text: percent(memory),
      detail: '${(memory * 24).toStringAsFixed(1)} of 24 GB',
      level: memory,
      trend: [for (var i = DeckReading.maxTrend - 1; i >= 0; i--) wave(seconds - i, 40, .55, .8)],
    ),
    103: limits,
    104: DeckReading(text: '${two(now.hour)}:${two(now.minute)}', detail: '${two(now.day)}.${two(now.month)}.'),
    105: toggle(105, 'On', 'Off'),
    106: DeckReading(text: percent(disk), detail: '289 GB free', level: disk),
    107: const DeckReading(text: '84%', detail: 'Charging', level: .84),
    108: toggle(108, 'On', 'Off'),
    109: limits,
    110: DeckReading(text: '${two(left ~/ 60)}:${two(left % 60)}', detail: 'Focus'),
    111: toggle(111, 'Muted', 'Sound on'),
  };
}
