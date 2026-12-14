import 'dart:ui';

import 'package:flutter/foundation.dart';

/// What a widget shows right now. The Mac writes the words, so a new widget
/// needs no new version of the phone app. Goes over the air unencrypted: never
/// put an account, an address or an amount of money in it.
@immutable
class DeckReading {
  const DeckReading({this.text = '', this.detail, this.level, this.on, this.trend = const [], this.rows = const []});

  /// The main thing, short: "42%", "14:05", "On".
  final String text;

  /// A little more, where there is room: "12.3 of 24 GB".
  final String? detail;

  /// 0 to 1.
  final double? level;

  /// For [DeckWidget.toggle].
  final bool? on;

  /// Past levels, oldest first, 0 to 1. At most [maxTrend].
  final List<double> trend;

  /// For [DeckWidget.limits]. At most [maxRows], the tightest is in [level].
  final List<DeckReadingRow> rows;

  static const maxTrend = 40, maxRows = 4, _maxText = 60;

  Map<String, Object?> toJson() => {
        't': text,
        if (detail != null) 'd': detail,
        if (level != null) 'l': _short(level!),
        if (on != null) 'o': on,
        if (trend.isNotEmpty) 'h': [for (final v in trend) (v * 100).round()],
        if (rows.isNotEmpty) 'r': [for (final r in rows) r.toJson()],
      };

  factory DeckReading.fromJson(Map<String, Object?> j) => DeckReading(
        text: _text(j['t']! as String),
        detail: _textOrNull(j['d']),
        level: _level(j['l']),
        on: j['o'] as bool?,
        trend: [for (final v in (j['h'] as List? ?? const []).take(maxTrend)) _level((v as num) / 100)!],
        rows: [for (final r in (j['r'] as List? ?? const []).take(maxRows)) DeckReadingRow.fromJson((r as Map).cast())],
      );

  static double _short(double v) => (v.clamp(0, 1) * 1000).round() / 1000;
  static double? _level(Object? v) => v == null ? null : (v as num).toDouble().clamp(0.0, 1.0);
  static String _text(String s) => s.length > _maxText ? s.substring(0, _maxText) : s;
  static String? _textOrNull(Object? s) => s == null ? null : _text(s as String);

  @override
  bool operator ==(Object other) =>
      other is DeckReading &&
      other.text == text &&
      other.detail == detail &&
      other.level == level &&
      other.on == on &&
      listEquals(other.trend, trend) &&
      listEquals(other.rows, rows);
  @override
  int get hashCode => Object.hash(text, detail, level, on, Object.hashAll(trend), Object.hashAll(rows));
}

/// One line of a [DeckReading]: "Session", .83, "83%", "1h 39m".
@immutable
class DeckReadingRow {
  const DeckReadingRow({required this.label, required this.level, required this.text, this.detail});

  final String label;
  final double level;
  final String text;
  final String? detail;

  Map<String, Object?> toJson() =>
      {'n': label, 'l': DeckReading._short(level), 't': text, if (detail != null) 'd': detail};

  factory DeckReadingRow.fromJson(Map<String, Object?> j) => DeckReadingRow(
        label: DeckReading._text(j['n']! as String),
        level: DeckReading._level(j['l']!)!,
        text: DeckReading._text(j['t']! as String),
        detail: DeckReading._textOrNull(j['d']),
      );

  @override
  bool operator ==(Object other) =>
      other is DeckReadingRow && other.label == label && other.level == level && other.text == text && other.detail == detail;
  @override
  int get hashCode => Object.hash(label, level, text, detail);
}

/// A monitor of the Mac, placed as in System Settings.
@immutable
class DeckDisplay {
  const DeckDisplay({required this.id, required this.name, required this.frame});

  final int id;
  final String name;

  /// In points, y down. Only good for drawing where the monitors are.
  final Rect frame;

  static const maxDisplays = 8;

  /// Stands for "the monitor after the one that its window is on" in a press.
  /// Only the Mac knows which one that is. Real ids are never negative.
  static const other = -1;

  Map<String, Object?> toJson() => {
        'i': id,
        'n': name,
        'f': [frame.left.round(), frame.top.round(), frame.width.round(), frame.height.round()],
      };

  factory DeckDisplay.fromJson(Map<String, Object?> j) {
    final [x, y, w, h] = [for (final v in j['f']! as List) (v as num).toDouble()];
    if (w <= 0 || h <= 0) throw const FormatException('bad display');
    return DeckDisplay(id: j['i']! as int, name: DeckReading._text(j['n']! as String), frame: Rect.fromLTWH(x, y, w, h));
  }

  @override
  bool operator ==(Object other) =>
      other is DeckDisplay && other.id == id && other.name == name && other.frame == frame;
  @override
  int get hashCode => Object.hash(id, name, frame);
}
