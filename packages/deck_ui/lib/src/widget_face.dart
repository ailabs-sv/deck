import 'dart:math' as math;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'colors.dart';
import 'key_face.dart';
import 'motion.dart';
import 'text.dart';

/// What is drawn for a key with a [DeckKey.widget]: a number as large as its
/// place allows, a bar or a sparkline, and the name on the same line as the
/// names next to it. Where everything goes depends on the size of the spot and
/// never on the reading, so nothing moves when one arrives or changes.
///
/// For [BlockSize.panel] this is only the picture; [KeyFace] adds the name.
class WidgetFace extends StatelessWidget {
  const WidgetFace({
    super.key,
    required this.deckKey,
    required this.reading,
    required this.size,
    required this.spot,
    required this.slot,
    required this.glyph,
    this.label,
    this.wrapArt,
  });

  final DeckKey deckKey;

  /// Null while unknown.
  final DeckReading? reading;
  final BlockSize size;
  final Size spot;

  /// In a panel: how high the pictures are, and how high a plain glyph is.
  final double slot, glyph;
  final String? label;
  final Widget Function(Widget art)? wrapArt;

  /// Below this a wide block has no room for a number, a bar and a name.
  static const minWideHeight = 64.0;

  static const unknown = '–';

  static const _left = 17.0, _right = 16.0;

  DeckWidget get _kind => deckKey.widget!;
  String get _text => switch (reading?.text) { null || '' => unknown, final text => text };
  String get _detail => reading?.detail ?? '';

  /// Empty when there is nothing to measure, which is not the same as zero.
  List<double> get _levels => reading == null ? const [0] : [?reading!.level].map(_unit).toList();
  List<double> get _rowLevels {
    final rows = _rows;
    return rows.isEmpty ? _levels : [for (final r in rows) _unit(r.level)];
  }

  List<DeckReadingRow> get _rows => reading?.rows.take(DeckReading.maxRows).toList() ?? const [];

  Widget _art(Widget art) => wrapArt?.call(art) ?? art;

  @override
  Widget build(BuildContext context) => switch ((size, _kind)) {
        (BlockSize.panel, DeckWidget.toggle) => _art(_Toggle(on: reading?.on ?? false, glyph: deckKey.glyph, extent: glyph, tile: glyph * 1.36, rest: Alignment.center)),
        (BlockSize.panel, _) => _art(_panel(context)),
        (BlockSize.wide, DeckWidget.toggle) => _wideToggle(context),
        (BlockSize.wide, _) => _wide(context),
        (BlockSize.big, DeckWidget.toggle) => _bigToggle(context),
        (BlockSize.big, _) => _big(context),
      };

  /// At most [count] rows, without losing the ones that matter.
  List<DeckReadingRow> _tightest(int count) {
    final rows = _rows;
    if (rows.length <= count) return rows;
    // By index, because two rows can be equal.
    final order = [for (var i = 0; i < rows.length; i++) i]..sort((a, b) => _unit(rows[a].level).compareTo(_unit(rows[b].level)));
    return [for (final i in order.take(count).toList()..sort()) rows[i]];
  }

  // Panel

  Widget _panel(BuildContext context) {
    final width = math.max(spot.width - 16, 0.0), height = math.min(slot, 32.0);
    final bar = (height * .15).clamp(3.0, 5.0), cap = height - bar - height * .24;
    final hasBar = _kind != DeckWidget.value;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0, // Without a bar too, so that numbers stand on one line.
          child: _Number(_text, cap: cap, width: width, center: true, quiet: _quiet),
        ),
        if (hasBar)
          Positioned(
            left: (width - math.min(width, 54)) / 2,
            width: math.min(width, 54),
            bottom: 0,
            height: bar,
            child: _Bars(_levels),
          ),
      ]),
    );
  }

  // Wide

  Widget _wide(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final width = spot.width - _left + 1 - _right, height = spot.height;
    final edge = math.min(17.0, height * .175), gap = (height * .115).clamp(7.0, 13.0);
    final nameLine = height - edge, nameTop = nameLine - scaler.scale(14) * DeckFont.cap;
    final hasBar = _kind != DeckWidget.value;
    const bar = 5.0;
    final barTop = nameTop - gap - bar;
    final numberLine = hasBar ? barTop - gap : nameTop - gap * 1.2;
    final cap = math.min(numberLine - edge, hasBar ? 34.0 : height * .33);
    final besideNumber = _Number.room(_text, cap: cap, width: width) + 16;
    // The time left is what matters for limits, so it gets a place of its own,
    // unless "1h 39m" would have to be broken for that.
    final detailStyle = readingText(size: 12.5, color: DeckColors.of(context).muted);
    final detailBesideNumber = _kind == DeckWidget.limits &&
        _detail.isNotEmpty &&
        _together(_detail).split(' ').every((part) => textWidth(part, detailStyle, scaler) <= width - besideNumber);
    return Stack(children: [
      Positioned(
        left: _left - 1,
        width: width,
        top: numberLine - cap,
        child: _art(_Number(_text, cap: cap, width: width, quiet: _quiet)),
      ),
      if (_kind == DeckWidget.meter && width - besideNumber >= 36)
        Positioned(
          left: _left - 1 + besideNumber,
          right: _right,
          top: numberLine - cap,
          height: cap,
          child: _Sparkline(reading?.trend ?? const []),
        ),
      if (detailBesideNumber)
        Positioned(
          left: _left - 1 + besideNumber,
          right: _right,
          bottom: height - numberLine - scaler.scale(12.5) * DeckFont.descent,
          child: Text(
            _together(_detail),
            maxLines: numberLine - scaler.scale(12.5) * (1.2 + DeckFont.cap) >= 4 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: detailStyle,
          ),
        ),
      if (hasBar) Positioned(left: _left - 1, right: _right, top: barTop, height: bar, child: _Bars(_rowLevels)),
      ..._nameLine(context, left: _left - 1, width: width, line: nameLine, size: 14, detail: detailBesideNumber ? '' : _detail),
    ]);
  }

  Widget _wideToggle(BuildContext context) {
    final tile = math.min(spot.height - 28, 46.0);
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 12),
      child: Row(children: [
        SizedBox(
          width: 56,
          child: Align(
            alignment: Alignment.centerLeft,
            child: _art(_Toggle(on: reading?.on ?? false, glyph: deckKey.glyph, extent: 30, tile: tile, rest: Alignment.centerLeft)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KeyName(text: label ?? deckKey.label, sizes: const [16, 14.5, 13]),
              const SizedBox(height: 1),
              _State(_text, _detail, size: 13),
            ],
          ),
        ),
      ]),
    );
  }

  // Big

  Widget _big(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context), c = DeckColors.of(context);
    final width = spot.width - _left - _right, height = spot.height;
    final nameLine = _bigNameLine(scaler), nameTop = nameLine - scaler.scale(16) * DeckFont.cap;
    final top = math.min(20.0, height * .12);
    final cap = switch (_kind) {
      DeckWidget.value => math.min(height * .18, 40.0),
      DeckWidget.limits => math.min(height * .15, 28.0), // Leaves room for four rows.
      _ => math.min(height * .18, 34.0),
    };
    final numberLine = top + cap;
    const bar = 6.0;
    final barTop = nameTop - 14 - bar;

    final detailSize = _kind == DeckWidget.value ? 16.0 : 14.0;
    final detailLine = numberLine + 13 + scaler.scale(detailSize) * DeckFont.cap;
    final detailFits = detailLine + 14 <= (_kind == DeckWidget.value ? nameTop : barTop);

    // Rows are counted from the bottom. Four always have room where this is a
    // full block, also while fewer are shown.
    final rowText = scaler.scale(12.5) * DeckFont.cap, rowHeight = rowText + 3.5 + 3, rowsBottom = nameTop - 14;
    final rowsRoom = rowsBottom - numberLine - 13;
    final pitch = math.min(rowHeight + 10, math.max((rowsRoom - rowHeight) / 3, rowHeight + 2.5));
    final rowsFit = math.max(0, ((rowsRoom - rowHeight) / pitch + 1.01).floor());
    final rows = _kind == DeckWidget.limits ? _tightest(rowsFit) : const <DeckReadingRow>[];
    final rowLevels = _kind == DeckWidget.limits && reading == null ? List.filled(math.min(3, rowsFit), 0.0) : [for (final r in rows) _unit(r.level)];
    final rowsTop = rowsBottom - rowHeight - pitch * (rowLevels.length - 1);
    final showDetail = detailFits && (rowLevels.isEmpty || detailLine + 12 <= rowsTop);

    return Stack(children: [
      Positioned(
        left: _left,
        width: width,
        top: top,
        child: _art(_Number(_text, cap: cap, width: width, quiet: _quiet)),
      ),
      if (showDetail && _detail.isNotEmpty)
        Positioned(
          left: _left,
          right: _right,
          top: detailLine - scaler.scale(detailSize) * DeckFont.ascent,
          child: Text(
            _detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: readingText(size: detailSize, color: c.muted),
          ),
        ),
      if (_kind == DeckWidget.meter && barTop - 14 - (detailLine + 14) >= 20)
        Positioned(
          left: _left,
          right: _right,
          top: detailLine + 14,
          height: barTop - 14 - (detailLine + 14),
          child: _Sparkline(reading?.trend ?? const []),
        ),
      if (_kind == DeckWidget.limits)
        for (final (i, level) in rowLevels.indexed)
          Positioned(
            left: _left,
            right: _right,
            top: rowsTop + i * pitch,
            height: rowHeight,
            child: _Row(rows.elementAtOrNull(i), level: level, textLine: rowText),
          ),
      if (_kind == DeckWidget.meter || (_kind == DeckWidget.limits && rowLevels.isEmpty))
        Positioned(left: _left, right: _right, top: barTop, height: bar, child: _Bars(_levels)),
      ..._nameLine(context, left: _left, width: width, line: nameLine, size: 16, detail: detailFits ? '' : _detail),
    ]);
  }

  Widget _bigToggle(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final nameTop = _bigNameLine(scaler) - scaler.scale(20) * DeckFont.cap;
    final tile = math.min(60.0, spot.height * .4);
    return Stack(children: [
      Positioned(
        left: _left,
        top: _left,
        child: _art(_Toggle(on: reading?.on ?? false, glyph: deckKey.glyph, extent: math.min(44, tile), tile: tile, rest: Alignment.topLeft)),
      ),
      if (nameTop - 10 - scaler.scale(15) >= _left + tile + 4)
        Positioned(
          left: _left,
          right: _right,
          bottom: spot.height - nameTop + 10 - scaler.scale(15) * DeckFont.descent,
          child: _State(_text, _detail, size: 15),
        ),
      Positioned(left: _left, right: _right, bottom: 14, child: KeyName(text: label ?? deckKey.label, sizes: const [20, 18, 16])),
    ]);
  }

  /// Where the name of a big button stands, whatever its size.
  double _bigNameLine(TextScaler scaler) => spot.height - 14 - scaler.scale(20) * DeckFont.descent;

  /// Something that can run but does not, such as a paused timer.
  bool get _quiet => reading?.on == false;

  /// The name, and the detail at the other end if both fit.
  List<Widget> _nameLine(BuildContext context,
      {required double left, required double width, required double line, required double size, required String detail}) {
    final scaler = MediaQuery.textScalerOf(context), c = DeckColors.of(context), name = label ?? deckKey.label;
    final style = readingText(size: size - 1, color: c.muted);
    final detailWidth = detail.isEmpty || label != null ? 0.0 : textWidth(detail, style, scaler).ceilToDouble();
    final both = detailWidth > 0 && textWidth(name, deckText(size: size, color: c.muted), scaler) + 10 + detailWidth <= width;
    return [
      Positioned(
        left: left,
        width: both ? width - detailWidth - 8 : width,
        bottom: spot.height - line - scaler.scale(size) * DeckFont.descent,
        child: KeyName(text: name, sizes: [size, size - 1.5], quiet: label == null),
      ),
      if (both)
        Positioned(
          left: left + width - detailWidth,
          width: detailWidth,
          bottom: spot.height - line - scaler.scale(size - 1) * DeckFont.descent,
          child: Text(detail, maxLines: 1, softWrap: false, textAlign: TextAlign.right, style: style),
        ),
    ];
  }
}

double _unit(double level) => level.isFinite ? level.clamp(0.0, 1.0) : 0;

/// Keeps a length of time such as "1h 39m" on one line.
String _together(String text) => text.replaceAll(RegExp(r'(?<=\d[dhms]) (?=\d)'), ' ');

/// The main thing, as high as the capitals of its letters ([cap]) and without
/// the space a line of text has around it. The unit is smaller and muted.
class _Number extends StatelessWidget {
  const _Number(this.text, {required this.cap, required this.width, this.center = false, this.quiet = false});

  final String text;
  final double cap, width;
  final bool center, quiet;

  static final _parts = RegExp(r'^([\d.,]+)(%| ?[A-Za-z°/]{1,5})$'), _time = RegExp(r'^\d{1,2}:\d\d$');
  static const _unitScale = .58;

  /// The size in px. It follows from the room, and the kind of text rather than
  /// the text itself: "9%" has the size that "100%" would have.
  static (double size, double width) _fit(String text, double cap, double width) {
    final size = math.max(cap / DeckFont.cap, 1.0);
    final wide = _width(_widest(text), size);
    if (wide <= width) return (size, wide);
    final scale = math.max((width / wide * 20).floor() / 20, math.min(1.0, 11 / size));
    return (size * scale, wide * scale);
  }

  static double _width(String text, double size) {
    final painter = TextPainter(text: _span(text, size, const Color(0xFF000000), null), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  static String _widest(String text) {
    if (_time.hasMatch(text)) return '00:00';
    final m = _parts.firstMatch(text);
    if (m == null) return text;
    final usual = m[2] == '%' ? '000' : '00.0';
    return '${m[1]!.length > usual.length ? m[1] : usual}${m[2]}';
  }

  /// A "1" as wide as the other digits has empty space before it, which shows
  /// above the name. It stays in percentages, or 19% to 20% would be a jump.
  static double _indent(String text) => text.startsWith('1') && !text.endsWith('%') ? .08 : 0;

  /// How much of [width] is taken, at most. The same for every percentage.
  static double room(String text, {required double cap, required double width}) =>
      _fit(text == WidgetFace.unknown ? '100%' : text, cap, width).$2;

  static TextSpan _span(String text, double size, Color ink, Color? muted) {
    final m = _parts.firstMatch(text), style = readingText(size: size, color: ink);
    if (m == null) return TextSpan(text: text, style: style);
    return TextSpan(text: m[1], style: style, children: [
      TextSpan(text: m[2], style: readingText(size: size * _unitScale, color: muted ?? ink)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context), size = _fit(text, cap, width).$1;
    return SizedBox(
      width: width,
      height: cap,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: center ? 0 : -_indent(text) * size,
          right: 0,
          // Smaller text stands on the same line.
          top: cap - size * DeckFont.ascent,
          child: Text.rich(
            _span(text, size, quiet || text == WidgetFace.unknown ? c.muted : c.ink, c.muted),
            // It is as large as fits already.
            textScaler: TextScaler.noScaling,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: center ? TextAlign.center : null,
          ),
        ),
      ]),
    );
  }
}

/// "On · 1h 20m", or only "On" when that is too long.
class _State extends StatelessWidget {
  const _State(this.text, this.detail, {required this.size});

  final String text, detail;
  final double size;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final style = readingText(size: size, color: DeckColors.of(context).muted), both = '$text · $detail';
        final fits = detail.isNotEmpty && textWidth(both, style, MediaQuery.textScalerOf(context)) <= box.maxWidth;
        return Text(fits ? both : text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
      });
}

/// One of the limits: its name, what is left, until when, and a bar.
class _Row extends StatelessWidget {
  const _Row(this.row, {required this.level, required this.textLine});

  final DeckReadingRow? row;
  final double level, textLine;

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context), scaler = MediaQuery.textScalerOf(context);
    final quiet = readingText(size: 12.5, color: c.muted), loud = quiet.copyWith(color: c.ink);
    final top = textLine - scaler.scale(12.5) * DeckFont.ascent;
    return LayoutBuilder(builder: (context, box) {
      final row = this.row, width = box.maxWidth;
      final texts = <Widget>[];
      if (row != null) {
        final level = math.min(math.max(textWidth(row.text, loud, scaler), textWidth('100%', loud, scaler)).ceilToDouble(), width * .5);
        final detail = row.detail == null ? 0.0 : textWidth(row.detail!, quiet, scaler).ceilToDouble();
        final name = textWidth(row.label, quiet, scaler);
        final all = detail > 0 && name + 8 + detail + 8 + level <= width;
        Widget text(String text, TextStyle style, {double? left, double? right, required double width}) => Positioned(
              left: left,
              right: right,
              width: width,
              top: top,
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: right == null ? null : TextAlign.right, style: style),
            );
        texts.addAll([
          text(row.label, quiet, left: 0, width: math.max(0, width - level - 8 - (all ? detail + 8 : 0))),
          if (all) text(row.detail!, quiet, right: level + 8, width: detail),
          text(row.text, loud, right: 0, width: level),
        ]);
      }
      return Stack(clipBehavior: Clip.none, children: [
        ...texts,
        Positioned(left: 0, right: 0, bottom: 0, height: 3, child: _Bars([level])),
      ]);
    });
  }
}

/// A glyph that gets a tile behind it when it is on. Off, it looks like the
/// glyph of any other button, [extent] high.
class _Toggle extends StatelessWidget {
  const _Toggle({required this.on, required this.glyph, required this.extent, required this.tile, required this.rest});

  final bool on;
  final DeckGlyph glyph;
  final double extent, tile;

  /// Where in the place of the tile the glyph is when it is off, so that it is
  /// in line with the glyphs of other buttons.
  final Alignment rest;

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context);
    // In a panel the tile reaches past its place, so that names stay in line.
    final box = rest == Alignment.center ? extent : tile;
    return SizedBox.square(
      dimension: box,
      child: TweenAnimationBuilder(
        tween: Tween(end: on ? 1.0 : 0.0),
        duration: _still(context) ? Duration.zero : DeckMotion.reading,
        curve: DeckMotion.ease,
        builder: (_, t, _) => CustomPaint(
          painter: _TilePainter(c.ink.withValues(alpha: t), tile * (.8 + .2 * t)),
          child: Transform.translate(
            offset: Offset(rest.x, rest.y) * ((box - extent) / 2 * (1 - t)),
            child: Transform.scale(
              scale: 1 + (tile * .56 / extent - 1) * t,
              child: OverflowBox(
                minWidth: 0,
                minHeight: 0,
                maxWidth: extent,
                maxHeight: extent,
                child: Icon(glyphIcon(glyph), size: extent, color: Color.lerp(c.ink, c.surface, t)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TilePainter extends CustomPainter {
  const _TilePainter(this.color, this.side);

  final Color color;
  final double side;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0) return;
    canvas.drawRSuperellipse(
      RSuperellipse.fromRectAndRadius(Rect.fromCircle(center: size.center(Offset.zero), radius: side / 2), Radius.circular(side * .28)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TilePainter old) => old.color != color || old.side != side;
}

bool _still(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// Thin bars next to each other, one for each level. No levels, no bars.
class _Bars extends StatelessWidget {
  const _Bars(this.levels);

  final List<double> levels;

  @override
  Widget build(BuildContext context) {
    final ink = DeckColors.of(context).ink;
    return _Eased(
      value: levels,
      painter: (t, from, to) => _BarsPainter(t, from, to, ink),
      between: (from, to, t) => [for (var i = 0; i < to.length; i++) _between(from, to, i, t)],
    );
  }
}

double _between(List<double> from, List<double> to, int i, double t) {
  final a = from.elementAtOrNull(i) ?? 0;
  return a + (to[i] - a) * t;
}

/// Paints the way from one list of numbers to the next. Only paints: while it
/// moves nothing is built or laid out, and at rest nothing runs.
class _Eased extends StatefulWidget {
  const _Eased({required this.value, required this.painter, required this.between});

  final List<double> value;
  final CustomPainter Function(Animation<double> t, List<double> from, List<double> to) painter;

  /// Where to go on from when a new value arrives on the way.
  final List<double> Function(List<double> from, List<double> to, double t) between;

  @override
  State<_Eased> createState() => _EasedState();
}

class _EasedState extends State<_Eased> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: DeckMotion.reading, value: 1);
  late final _t = _controller.drive(CurveTween(curve: DeckMotion.ease));
  late List<double> _from = widget.value;

  @override
  void didUpdateWidget(_Eased old) {
    super.didUpdateWidget(old);
    if (listEquals(old.value, widget.value)) return;
    _from = widget.between(_from, old.value, _t.value);
    if (_still(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: widget.painter(_t, _from, widget.value)));
}

abstract class _EasedPainter extends CustomPainter {
  _EasedPainter(this.t, this.from, this.to, this.ink) : super(repaint: t);

  final Animation<double> t;
  final List<double> from, to;
  final Color ink;

  @override
  bool shouldRepaint(_EasedPainter old) => old.ink != ink || old.t != t || !listEquals(old.from, from) || !listEquals(old.to, to);
}

class _BarsPainter extends _EasedPainter {
  _BarsPainter(super.t, super.from, super.to, super.ink);

  static const _gap = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (to.isEmpty) return;
    final width = (size.width - _gap * (to.length - 1)) / to.length;
    if (width <= 0) return;
    final radius = Radius.circular(size.height / 2);
    final track = Paint()..color = ink.withValues(alpha: .12), fill = Paint()..color = ink;
    for (var i = 0; i < to.length; i++) {
      final left = i * (width + _gap), level = _between(from, to, i, t.value);
      RRect part(double width) => RRect.fromRectAndRadius(Rect.fromLTWH(left, 0, width, size.height), radius);
      canvas.drawRRect(part(width), track);
      // Never less than a dot, so that "almost nothing" is not "nothing".
      if (level > 0) canvas.drawRRect(part(math.max(math.min(size.height, width), width * level)), fill);
    }
  }
}

/// The last levels, the newest at the right. Always from 0 to 1, so that its
/// height means the same every time.
class _Sparkline extends StatelessWidget {
  const _Sparkline(this.trend);

  final List<double> trend;

  @override
  Widget build(BuildContext context) {
    final ink = DeckColors.of(context).ink;
    return _Eased(
      value: [for (final v in trend) _unit(v)],
      painter: (t, from, to) => _SparklinePainter(t, from, to, ink),
      between: (_, to, _) => to,
    );
  }
}

class _SparklinePainter extends _EasedPainter {
  _SparklinePainter(super.t, super.from, super.to, super.ink);

  static const _line = 1.75, _dot = 2.75;

  @override
  void paint(Canvas canvas, Size size) {
    if (to.length < 2) return;
    final last = to.length - 1, right = size.width - _dot, step = right / (DeckReading.maxTrend - 1);
    double y(double level) => size.height - _line / 2 - level * (size.height - _line / 2 - _dot);
    // It moves one step to the left, and the new end grows out of the old one.
    final t = from.length < 2 ? 1.0 : this.t.value, end = Offset(right, y(to[last - 1] + (to[last] - to[last - 1]) * t));
    final path = Path();
    for (var i = 0; i < last; i++) {
      final at = Offset(right - (last - i - (1 - t)) * step, y(to[i]));
      i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
    }
    path.lineTo(end.dx, end.dy);
    final start = right - (last - (1 - t)) * step;
    final area = Path.from(path)
      ..lineTo(right, size.height)
      ..lineTo(start, size.height)
      ..close();
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..drawPath(area, Paint()..color = ink.withValues(alpha: .07))
      ..drawPath(
        path,
        Paint()
          ..color = ink.withValues(alpha: .55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = _line
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(end, _dot, Paint()..color = ink)
      ..restore();
  }
}
