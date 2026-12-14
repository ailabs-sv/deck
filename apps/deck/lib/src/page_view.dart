import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'deck_button.dart';
import 'drop_spots.dart';
import 'pictures.dart';
import 'presses.dart';
import 'spots.dart';

/// One page: the surfaces, the highlight that travels over all of them, the
/// spots to drop a button on, then the buttons. Each is a layer of its own, and movement only ever repaints.
class DeckPageView extends StatefulWidget {
  const DeckPageView({
    super.key,
    required this.page,
    required this.size,
    required this.controller,
    required this.activity,
    required this.presses,
    required this.pictures,
    required this.hold,
    required this.live,
    required this.light,
    required this.onDeadTap,
  });

  final DeckPage page;
  final Size size;
  final DeckController controller;
  final ValueListenable<DeckActivity> activity;
  final Presses presses;
  final Pictures pictures;
  final Hold hold;
  final ValueListenable<bool> live;

  /// 0 dimmed because there is no Mac, 1 lit.
  final Animation<double> light;
  final VoidCallback onDeadTap;

  @override
  State<DeckPageView> createState() => _DeckPageViewState();
}

typedef _Spot = ({DeckKey key, BlockSize size, bool besideApps});

class _DeckPageViewState extends State<DeckPageView> with TickerProviderStateMixin {
  late final _travel = AnimationController(
    vsync: this,
    duration: DeckMotion.travel,
    value: 1,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener((status) {
      if (status.isCompleted) setState(_forgetGone);
    });
  late final _highlight = _Highlight(this);

  var _blocks = <_Moving<void>>[];
  var _spots = <_Moving<_Spot>>[];
  int? _highlighted;

  /// The held button, which is drawn above the page meanwhile.
  late int? _away = widget.hold.away.value;

  @override
  void initState() {
    super.initState();
    widget.activity.addListener(_followMac);
    widget.hold.away.addListener(_awayChanged);
    _place(animate: false, still: true);
  }

  @override
  void didUpdateWidget(DeckPageView old) {
    super.didUpdateWidget(old);
    if (widget.activity != old.activity) {
      old.activity.removeListener(_followMac);
      widget.activity.addListener(_followMac);
    }
    final resized = widget.size != old.size;
    if (resized || widget.page != old.page) _place(animate: !resized, still: isStill(context));
  }

  @override
  void dispose() {
    widget.activity.removeListener(_followMac);
    widget.hold.away.removeListener(_awayChanged);
    _travel.dispose();
    _highlight.dispose();
    super.dispose();
  }

  void _place({required bool animate, required bool still}) {
    final blocks = widget.page.blocks;
    final at = DeckGrid.arrange([for (final b in blocks) b.shape], widget.size);
    final t = _travel.value;
    _blocks = _Moving.next(_blocks, t, jump: still, [
      for (final (i, b) in blocks.indexed) (b.id, null, at.blocks[i]),
    ]);
    _spots = _Moving.next(_spots, t, jump: still, [
      for (final (i, b) in blocks.indexed)
        for (final s in b.place(at.keys[i]))
          if (s.key case final key?) (key.id, (key: key, size: s.size, besideApps: b.hasApps), s.rect),
    ]);
    // It is brought to its new place by hand, and must not be seen twice.
    _spots = [
      for (final m in _spots)
        if (m.id != _away)
          m
        else if (!m.gone)
          _Moving(m.id, m.what, from: m.to, to: m.to, fadeFrom: 1),
    ];
    if (animate) {
      unawaited(_travel.forward(from: 0));
    } else {
      _travel.value = 1;
      _forgetGone();
    }
    _aim(animate: animate, still: still, duration: DeckMotion.travel, curve: DeckMotion.ease);
  }

  void _forgetGone() {
    _blocks = [..._blocks.where((m) => !m.gone)];
    _spots = [..._spots.where((m) => !m.gone)];
  }

  void _awayChanged() {
    final back = _away;
    _away = widget.hold.away.value;
    _followMac();
    // Its highlight came with it.
    final spot = _spots.where((m) => !m.gone && m.id == back).firstOrNull;
    if (_away == null && spot != null && _highlighted == back) _highlight.jumpTo(spot.to);
  }

  void _followMac() =>
      _aim(animate: true, still: isStill(context), duration: DeckMotion.highlight, curve: DeckMotion.spring);

  void _aim({required bool animate, required bool still, required Duration duration, required Curve curve}) {
    final active = widget.activity.value.active;
    final candidates = _spots.where((m) => !m.gone && m.id != _away && active.contains(m.id));
    final spot = candidates.where((m) => m.id == _highlighted).firstOrNull ?? candidates.firstOrNull;
    _highlighted = spot?.id;
    if (spot == null) {
      _highlight.leave();
    } else if (animate) {
      _highlight.moveTo(spot.to, still: still, duration: duration, curve: curve);
    } else {
      _highlight.jumpTo(spot.to);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = DeckColors.of(context);
    return Stack(fit: StackFit.expand, children: [
      RepaintBoundary(child: CustomPaint(painter: _Surfaces(_blocks, _travel, colors.surface))),
      RepaintBoundary(child: CustomPaint(painter: _HighlightPainter(_highlight, colors.raised))),
      DropSpots(page: widget.page, size: widget.size, hold: widget.hold),
      RepaintBoundary(
        // Flow moves and fades its children while painting, each in its own layer.
        child: Flow(
          delegate: _Placing(_spots, _travel, widget.light, widget.hold.away, cascade: !isStill(context)),
          children: [for (final m in _spots) m.gone ? _goneButton(m) : _button(m)],
        ),
      ),
      if (widget.page.blocks.isEmpty) const Sentence(Copy.emptyPage),
    ]);
  }

  Widget _button(_Moving<_Spot> m) => DeckButton(
        key: ValueKey(m.id),
        deckKey: m.what.key,
        size: m.what.size,
        besideApps: m.what.besideApps,
        controller: widget.controller,
        activity: widget.activity,
        presses: widget.presses,
        pictures: widget.pictures,
        away: widget.hold.away,
        live: widget.live,
        onDeadTap: widget.onDeadTap,
      );

  Widget _goneButton(_Moving<_Spot> m) => IgnorePointer(
        key: ObjectKey(m),
        child: ExcludeSemantics(
          child: KeyFace(
            deckKey: m.what.key,
            size: m.what.size,
            besideApps: m.what.besideApps,
            icon: widget.pictures.of(m.what.key),
            reading: m.what.key.widget == null ? null : widget.controller.reading(m.id).value,
          ),
        ),
      );
}

/// One sentence in the middle, where buttons would be.
class Sentence extends StatelessWidget {
  const Sentence(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: deckText(size: 16, color: DeckColors.of(context).muted).copyWith(height: 1.4),
          ),
        ),
      );
}

/// A block or button on its way from one place and opacity to another.
class _Moving<T> {
  _Moving(this.id, this.what, {required this.from, required this.to, required this.fadeFrom, this.gone = false});

  final int id;
  final T what;
  final Rect from, to;
  final double fadeFrom;

  /// No longer on the page, only still fading out.
  final bool gone;

  Rect rect(double t) => Rect.lerp(from, to, DeckMotion.ease.transform(t))!;
  double opacity(double t) => lerpDouble(fadeFrom, gone ? 0 : 1, t)!;

  /// What becomes of [before], of which [t] was done, to end up at [places].
  /// With [jump], what moves fades out here and in there.
  static List<_Moving<T>> next<T>(List<_Moving<T>> before, double t, List<(int, T, Rect)> places, {required bool jump}) {
    final stays = <int, _Moving<T>>{}, gone = <_Moving<T>>[];
    final target = {for (final (id, _, rect) in places) id: rect};
    for (final m in before) {
      if (!m.gone && target.containsKey(m.id) && (!jump || target[m.id] == m.to)) {
        stays[m.id] = m;
      } else {
        final here = m.rect(t);
        gone.add(_Moving(m.id, m.what, from: here, to: here, fadeFrom: m.opacity(t), gone: true));
      }
    }
    return [
      ...gone,
      for (final (id, what, rect) in places)
        _Moving(id, what, from: stays[id]?.rect(t) ?? rect, to: rect, fadeFrom: stays[id]?.opacity(t) ?? 0),
    ];
  }
}

class _Surfaces extends CustomPainter {
  _Surfaces(this.blocks, this.travel, this.color) : super(repaint: travel);

  final List<_Moving<void>> blocks;
  final Animation<double> travel;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in blocks) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(b.rect(travel.value), const Radius.circular(DeckGrid.radius)),
        Paint()..color = color.withValues(alpha: b.opacity(travel.value)),
      );
    }
  }

  @override
  bool shouldRepaint(_Surfaces old) => old.blocks != blocks || old.color != color;
}

class _Placing extends FlowDelegate {
  _Placing(this.spots, this.travel, this.light, this.away, {required this.cascade})
      : super(repaint: Listenable.merge([travel, light, away]));

  final List<_Moving<_Spot>> spots;
  final Animation<double> travel, light;
  final ValueListenable<int?> away;
  final bool cascade;

  /// How much of the cascade one button takes to light up.
  static const _share = .45;

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) => BoxConstraints.tight(spots[i].to.size);

  @override
  void paintChildren(FlowPaintingContext context) {
    for (final (i, spot) in spots.indexed) {
      // Between sizes it grows or shrinks on the way, as far as it fits.
      final rect = spot.rect(travel.value), size = spot.to.size;
      final scale = rect.size == size ? 1.0 : math.min(rect.width / size.width, rect.height / size.height);
      final offset = rect.center - size.center(Offset.zero) * scale;
      context.paintChild(
        i,
        transform: Matrix4.translationValues(offset.dx, offset.dy, 0)..scaleByDouble(scale, scale, 1, 1),
        opacity: spot.id == away.value ? 0 : spot.opacity(travel.value) * _lit(spot.to.top / context.size.height),
      );
    }
  }

  double _lit(double height) {
    var lit = light.value;
    if (cascade && light.status == AnimationStatus.forward) lit = ((lit - height * (1 - _share)) / _share).clamp(0, 1);
    return lerpDouble(DeckMotion.offlineOpacity, 1, lit)!;
  }

  @override
  bool shouldRelayout(_Placing old) => old.spots != spots;
  @override
  bool shouldRepaint(_Placing old) => old.spots != spots || old.cascade != cascade;
}

/// The tone behind the app in use. One per page.
class _Highlight {
  _Highlight(TickerProvider vsync)
      : _move = AnimationController(vsync: vsync, value: 1, animationBehavior: AnimationBehavior.preserve),
        _show = AnimationController(
          vsync: vsync,
          duration: DeckMotion.fade,
          animationBehavior: AnimationBehavior.preserve,
        );

  static const _smallest = .92;

  final AnimationController _move, _show;
  Rect _from = Rect.zero, _to = Rect.zero;
  Curve _curve = DeckMotion.spring;
  var _still = false;

  Listenable get changes => Listenable.merge([_move, _show]);

  Rect get _rect => _still ? _to : Rect.lerp(_from, _to, _curve.transform(_move.value))!;

  void jumpTo(Rect spot) {
    _from = _to = spot;
    _move.value = 1;
    _show.value = 1;
  }

  void moveTo(Rect spot, {required bool still, required Duration duration, required Curve curve}) {
    if (_show.value == 0) {
      _from = _to = spot;
      _move.value = 1;
    } else if (spot != _to) {
      _from = _rect;
      _to = spot;
      _curve = curve;
      _move.duration = still ? DeckMotion.fade : duration;
      unawaited(_move.forward(from: 0));
    }
    _still = still;
    unawaited(_show.forward());
  }

  void leave() => unawaited(_show.reverse());

  void paint(Canvas canvas, Color color) {
    void draw(Rect spot, double opacity) {
      if (opacity > 0) canvas.drawRRect(highlightShape(spot), Paint()..color = color.withValues(alpha: opacity));
    }

    final shown = _show.value;
    if (_still) {
      draw(_from, shown * (1 - _move.value));
      draw(_to, shown * _move.value);
      return;
    }
    final growing = _show.status == AnimationStatus.forward;
    final scale = growing ? lerpDouble(_smallest, 1, DeckMotion.spring.transform(shown))! : 1.0, rect = _rect;
    draw(Rect.fromCenter(center: rect.center, width: rect.width * scale, height: rect.height * scale), shown);
  }

  void dispose() {
    _move.dispose();
    _show.dispose();
  }
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter(this.highlight, this.color) : super(repaint: highlight.changes);

  final _Highlight highlight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => highlight.paint(canvas, color);

  @override
  bool shouldRepaint(_HighlightPainter old) => old.color != color || old.highlight != highlight;
}
