import 'dart:math' as math;

import 'package:deck_protocol/deck_protocol.dart';

/// Two pages with every widget in every size, next to plain buttons.
const widgetPages = [
  DeckPage(name: 'Mac', blocks: [
    DeckBlock(id: 1, size: BlockSize.big, keys: [_cpu]),
    DeckBlock(id: 2, size: BlockSize.big, keys: [_limits]),
    DeckBlock(id: 3, size: BlockSize.panel, keys: [
      DeckKey(id: 1, label: 'Chrome', isApp: true),
      DeckKey(id: 110, label: 'Battery', glyph: DeckGlyph.battery, widget: DeckWidget.meter),
      DeckKey(id: 111, label: 'Microphone', glyph: DeckGlyph.micOff, widget: DeckWidget.toggle),
      DeckKey(id: 2, label: 'Slack', isApp: true),
    ]),
    DeckBlock(id: 4, size: BlockSize.wide, keys: [DeckKey(id: 112, label: 'Memory', glyph: DeckGlyph.memory, widget: DeckWidget.meter)]),
    DeckBlock(id: 5, size: BlockSize.wide, keys: [DeckKey(id: 113, label: 'Clock', glyph: DeckGlyph.clock, widget: DeckWidget.value)]),
    DeckBlock(id: 6, size: BlockSize.wide, keys: [DeckKey(id: 114, label: 'Keep awake', glyph: DeckGlyph.coffee, widget: DeckWidget.toggle)]),
    DeckBlock(id: 7, size: BlockSize.wide, keys: [DeckKey(id: 200, label: 'Screenshot', glyph: DeckGlyph.screenshot)]),
    DeckBlock(id: 8, size: BlockSize.panel, keys: [
      DeckKey(id: 201, label: 'Copy', glyph: DeckGlyph.copy),
      DeckKey(id: 115, label: 'CPU', glyph: DeckGlyph.cpu, widget: DeckWidget.meter),
      DeckKey(id: 116, label: 'Clock', glyph: DeckGlyph.clock, widget: DeckWidget.value),
      DeckKey(id: 117, label: 'Awake', glyph: DeckGlyph.coffee, widget: DeckWidget.toggle),
      DeckKey(id: 118, label: 'Memory', glyph: DeckGlyph.memory, widget: DeckWidget.meter),
      DeckKey(id: 119, label: 'Claude', glyph: DeckGlyph.gauge, widget: DeckWidget.limits),
      DeckKey(id: 120, label: 'Network', glyph: DeckGlyph.network, widget: DeckWidget.value),
      DeckKey(id: 121, label: 'Mic', glyph: DeckGlyph.mic, widget: DeckWidget.toggle),
    ]),
  ]),
  DeckPage(name: 'Work', blocks: [
    DeckBlock(id: 11, size: BlockSize.big, keys: [DeckKey(id: 130, label: 'Clock', glyph: DeckGlyph.clock, widget: DeckWidget.value)]),
    DeckBlock(id: 12, size: BlockSize.big, keys: [DeckKey(id: 131, label: 'Keep awake', glyph: DeckGlyph.coffee, widget: DeckWidget.toggle)]),
    DeckBlock(id: 13, size: BlockSize.big, keys: [DeckKey(id: 132, label: 'Disk', glyph: DeckGlyph.disk, widget: DeckWidget.meter)]),
    DeckBlock(id: 14, size: BlockSize.big, keys: [DeckKey(id: 202, label: 'Screenshot', glyph: DeckGlyph.screenshot)]),
    DeckBlock(id: 15, size: BlockSize.wide, keys: [DeckKey(id: 133, label: 'Claude Code', glyph: DeckGlyph.gauge, widget: DeckWidget.limits)]),
    DeckBlock(id: 16, size: BlockSize.wide, keys: [DeckKey(id: 134, label: 'Focus', glyph: DeckGlyph.timer, widget: DeckWidget.meter)]),
    DeckBlock(id: 17, size: BlockSize.wide, keys: [DeckKey(id: 135, label: 'Battery', glyph: DeckGlyph.battery, widget: DeckWidget.meter)]),
    DeckBlock(id: 18, size: BlockSize.wide, keys: [DeckKey(id: 136, label: 'Network', glyph: DeckGlyph.network, widget: DeckWidget.value)]),
    DeckBlock(id: 19, size: BlockSize.big, keys: [DeckKey(id: 137, label: 'Codex', glyph: DeckGlyph.gauge, widget: DeckWidget.limits)]),
    DeckBlock(id: 20, size: BlockSize.big, keys: [DeckKey(id: 138, label: 'Microphone', glyph: DeckGlyph.mic, widget: DeckWidget.toggle)]),
  ]),
];

const _cpu = DeckKey(id: 101, label: 'CPU', glyph: DeckGlyph.cpu, widget: DeckWidget.meter);
const _limits = DeckKey(id: 102, label: 'Claude Code', glyph: DeckGlyph.gauge, widget: DeckWidget.limits);

final cpuTrend = [for (var i = 0; i < 40; i++) (.36 + .16 * math.sin(i / 4) + .1 * math.sin(i * 1.7) + (i == 27 ? .25 : 0)).clamp(0.0, 1.0)];

const limitRows = [
  DeckReadingRow(label: 'Session', level: .66, text: '66%', detail: '1h 39m'),
  DeckReadingRow(label: 'Week', level: .93, text: '93%', detail: '5d 14h'),
  DeckReadingRow(label: 'Fable', level: 1, text: '100%', detail: '5d 14h'),
  DeckReadingRow(label: 'Opus', level: .41, text: '41%', detail: '2d 3h'),
];

final _cpuNow = DeckReading(text: '42%', detail: '12 cores', level: .42, trend: cpuTrend);
final _memoryNow = DeckReading(text: '15.2 GB', detail: 'of 24 GB', level: .63, trend: [for (var i = 0; i < 40; i++) .55 + .08 * (i / 40) + .02 * math.sin(i / 2)]);
const _clockNow = DeckReading(text: '14:05', detail: 'Mon 14 Dec');
const _networkNow = DeckReading(text: '1.2 MB/s', detail: '↑ 80 KB/s');
const _awakeNow = DeckReading(text: 'On', detail: '1h 20m', on: true);
const _micOpen = DeckReading(text: 'Live', on: false);
final _limitsNow = DeckReading(text: '66%', detail: 'resets in 1h 39m', level: .66, rows: limitRows.take(3).toList());

final sampleReadings = <int, DeckReading>{
  101: _cpuNow,
  102: _limitsNow,
  110: const DeckReading(text: '80%', detail: 'Charging', level: .8),
  111: const DeckReading(text: 'Muted', on: true),
  112: _memoryNow,
  113: _clockNow,
  114: _awakeNow,
  115: _cpuNow,
  116: _clockNow,
  117: _awakeNow,
  118: _memoryNow,
  119: _limitsNow,
  120: _networkNow,
  121: _micOpen,
  130: _clockNow,
  131: _awakeNow,
  132: const DeckReading(text: '212 GB', detail: 'free of 494 GB', level: .57),
  133: _limitsNow,
  134: const DeckReading(text: '24:10', detail: 'Tap to pause', level: .96, on: true),
  135: const DeckReading(text: '5%', detail: '18m left', level: .05),
  136: _networkNow,
  137: const DeckReading(text: '41%', detail: 'resets in 2d 3h', level: .41, rows: limitRows),
  138: _micOpen,
};
