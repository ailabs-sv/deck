import 'dart:async';
import 'dart:math' as math;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'pictures.dart';
import 'presses.dart';

/// The system's "remove animations". Fades stay, nothing moves.
bool isStill(BuildContext context) => MediaQuery.disableAnimationsOf(context) || MediaQuery.reduceMotionOf(context);

/// Sideways and back, for a no.
final shakePath = TweenSequence<double>([
  for (final (from, to, weight) in const [(0.0, -7.0, 18.0), (-7.0, 6.0, 24.0), (6.0, -3.0, 24.0), (-3.0, 2.0, 18.0), (2.0, 0.0, 16.0)])
    TweenSequenceItem(tween: Tween(begin: from, end: to).chain(CurveTween(curve: Curves.easeOut)), weight: weight),
]);

/// One button. It listens for itself, so that nothing around it has to rebuild.
class DeckButton extends StatefulWidget {
  const DeckButton({
    super.key,
    required this.deckKey,
    required this.size,
    required this.besideApps,
    required this.controller,
    required this.activity,
    required this.presses,
    required this.pictures,
    required this.away,
    required this.live,
    required this.onDeadTap,
  });

  final DeckKey deckKey;
  final BlockSize size;
  final bool besideApps;
  final DeckController controller;
  final ValueListenable<DeckActivity> activity;
  final Presses presses;
  final Pictures pictures;

  /// The button that was lifted off the page, if any.
  final ValueListenable<int?> away;

  /// False while there is no Mac.
  final ValueListenable<bool> live;
  final VoidCallback onDeadTap;

  @override
  State<DeckButton> createState() => _DeckButtonState();
}

class _DeckButtonState extends State<DeckButton> with TickerProviderStateMixin {
  // "preserve": under "remove animations" Flutter would otherwise play these
  // twenty times faster. What moves is left out by hand instead.
  AnimationController _controller(Duration duration) =>
      AnimationController(vsync: this, duration: duration, animationBehavior: AnimationBehavior.preserve);

  /// 0 free, 1 held down. Unbounded, because letting go overshoots a little.
  late final _press = AnimationController.unbounded(vsync: this, value: 0, animationBehavior: AnimationBehavior.preserve);
  late final _trace = _controller(DeckMotion.trace);
  late final _breath = _controller(DeckMotion.breath);
  late final _check = _controller(DeckMotion.checkHold + DeckMotion.fade);
  late final _shake = _controller(DeckMotion.shake);

  late ValueListenable<KeyState> _state;
  late KeyState _seen;
  late Uint8List? _icon = _findIcon();
  late bool _running = _isIn(widget.activity.value.running), _active = _isIn(widget.activity.value.active);
  late var _displays = widget.controller.displays;
  ValueListenable<DeckReading?>? _reading;
  int? _pointer;
  Offset _downAt = Offset.zero;

  bool _isIn(Set<int> ids) => ids.contains(widget.deckKey.id);
  Uint8List? _findIcon() => widget.pictures.of(widget.deckKey);

  @override
  void initState() {
    super.initState();
    _trace.value = 1;
    _listen();
    if (_seen.waiting) unawaited(_breath.repeat(reverse: true));
  }

  @override
  void didUpdateWidget(DeckButton old) {
    super.didUpdateWidget(old);
    _unlisten(old);
    _listen();
    _icon = _findIcon();
    _displays = widget.controller.displays;
    _running = _isIn(widget.activity.value.running);
    _active = _isIn(widget.activity.value.active);
  }

  @override
  void dispose() {
    _unlisten(widget);
    for (final c in [_press, _trace, _breath, _check, _shake]) {
      c.dispose();
    }
    super.dispose();
  }

  void _listen() {
    _state = widget.presses.state(widget.deckKey.id)..addListener(_pressesChanged);
    _seen = _state.value;
    widget.controller.addListener(_macChanged);
    widget.activity.addListener(_activityChanged);
    widget.away.addListener(_awayChanged);
    if (widget.deckKey.widget != null) {
      _reading = widget.controller.reading(widget.deckKey.id)..addListener(_readingChanged);
    }
  }

  void _unlisten(DeckButton from) {
    _state.removeListener(_pressesChanged);
    from.controller.removeListener(_macChanged);
    from.activity.removeListener(_activityChanged);
    from.away.removeListener(_awayChanged);
    _reading?.removeListener(_readingChanged);
    _reading = null;
  }

  void _macChanged() {
    final icon = _findIcon(), displays = widget.controller.displays;
    final moreToSay = widget.deckKey.isApp && !listEquals(displays, _displays);
    if (identical(icon, _icon) && !moreToSay) return;
    setState(() {
      _icon = icon;
      _displays = displays;
    });
  }

  void _readingChanged() => setState(() {});

  /// The one that was lifted has to be at rest when it comes back.
  void _awayChanged() {
    if (widget.away.value == widget.deckKey.id) _release();
  }

  void _activityChanged() {
    final running = _isIn(widget.activity.value.running), active = _isIn(widget.activity.value.active);
    if (running == _running && active == _active) return;
    setState(() {
      _running = running;
      _active = active;
    });
  }

  void _pressesChanged() {
    final before = _seen, now = _state.value;
    _seen = now;
    if (now.used > before.used) unawaited(_trace.forward(from: 0));
    if (now.done > before.done) unawaited(_check.forward(from: 0));
    if (now.failed > before.failed) {
      _check.value = 0;
      unawaited(_trace.animateTo(1, duration: DeckMotion.fade));
      if (!isStill(context)) unawaited(_shake.forward(from: 0));
    }
    if (now.waiting != before.waiting) {
      unawaited(now.waiting ? _breath.repeat(reverse: true) : _breath.animateBack(0, duration: DeckMotion.fade));
    }
    if (now.failure != before.failure) setState(() {});
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null || !widget.live.value) return;
    _pointer = event.pointer;
    _downAt = event.position;
    unawaited(HapticFeedback.selectionClick());
    unawaited(_press.animateTo(1, duration: DeckMotion.pressIn, curve: Curves.easeOut));
  }

  void _move(PointerMoveEvent event) {
    // From here on it is a swipe, not a press.
    if ((event.position - _downAt).distance > kTouchSlop) _up(event);
  }

  void _up(PointerEvent event) {
    if (event.pointer == _pointer) _release();
  }

  void _release() {
    if (_pointer == null) return;
    _pointer = null;
    unawaited(_press.animateTo(0, duration: DeckMotion.pressOut, curve: DeckMotion.spring));
  }

  /// For those who cannot hold and look for the monitor in a menu.
  Map<CustomSemanticsAction, VoidCallback>? get _monitors => !widget.deckKey.isApp || _displays.length < 2
      ? null
      : {
          for (final d in _displays)
            CustomSemanticsAction(label: Copy.openOn(d.name)): () {
              if (widget.live.value) unawaited(widget.presses.press(widget.deckKey, display: d.id));
            },
        };

  void _tap() => widget.live.value ? widget.presses.tap(widget.deckKey) : widget.onDeadTap();

  @override
  Widget build(BuildContext context) {
    final still = isStill(context), key = widget.deckKey;
    final failure = _seen.failure == null ? null : Copy.failure(_seen.failure!).label;
    final reading = _reading?.value;
    return Semantics(
      button: true,
      label: key.label,
      toggled: key.widget == DeckWidget.toggle ? reading?.on : null,
      customSemanticsActions: _monitors,
      value: failure ?? _words(reading) ?? (_active ? 'In use' : _running ? 'Open' : null),
      selected: key.isApp ? _active : null,
      excludeSemantics: true,
      onTap: _tap,
      child: Listener(
        // Not GestureDetector.onTapDown: that waits to see if it is a swipe.
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
          child: CustomPaint(
            painter: _Raised(
              color: DeckColors.of(context).raised,
              press: _press,
              trace: _trace,
              // The highlight is already there, in the same colour.
              hidden: _active,
            ),
            child: AnimatedBuilder(
              animation: Listenable.merge([_press, _shake]),
              builder: (_, face) => Transform(
                alignment: Alignment.center,
                transform: still
                    ? Matrix4.identity()
                    : (Matrix4.translationValues(_shake.isAnimating ? shakePath.evaluate(_shake) : 0, 0, 0)
                      ..scaleByDouble(_scale, _scale, 1, 1)),
                child: face,
              ),
              child: KeyFace(
                deckKey: key,
                size: widget.size,
                icon: _icon,
                label: failure,
                reading: reading,
                running: _running,
                active: _active,
                besideApps: widget.besideApps,
                wrapArt: (art) => _Art(
                  breath: _breath,
                  check: _check,
                  still: still,
                  start: widget.size != BlockSize.panel,
                  child: KeyedSubtree(key: ValueKey(_icon != null), child: art),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String? _words(DeckReading? reading) {
    final words = [?reading?.text, ?reading?.detail].where((w) => w.isNotEmpty);
    return words.isEmpty ? null : words.join(', ');
  }

  double get _scale => 1 - (1 - DeckMotion.pressScale) * _press.value;
}

/// The tone behind a button that is held down, or was the last one used.
class _Raised extends CustomPainter {
  _Raised({required this.color, required this.press, required this.trace, required this.hidden})
      : super(repaint: Listenable.merge([press, trace]));

  final Color color;
  final Animation<double> press, trace;
  final bool hidden;

  static const _fade = Interval(DeckMotion.traceHold, 1, curve: Curves.easeIn);

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = math.max(press.value, 1 - _fade.transform(trace.value)).clamp(0.0, 1.0);
    if (hidden || alpha == 0) return;
    canvas.drawRRect(highlightShape(Offset.zero & size), Paint()..color = color.withValues(alpha: alpha));
  }

  @override
  bool shouldRepaint(_Raised old) =>
      old.color != color || old.hidden != hidden || old.press != press || old.trace != trace;
}

/// What "raised" looks like in a spot, for a press as for the app in use.
RRect highlightShape(Rect spot) =>
    RRect.fromRectAndRadius(spot.deflate(DeckGrid.inset), const Radius.circular(DeckGrid.radius - DeckGrid.inset));

/// The picture of a button: breathes while waiting, turns into a check when an
/// action is done, and fades from the glyph to the icon.
class _Art extends StatelessWidget {
  const _Art({required this.breath, required this.check, required this.still, required this.start, required this.child});

  final Animation<double> breath;
  final AnimationController check;
  final bool still;

  /// At the left of its place instead of centred.
  final bool start;
  final Widget child;

  static final _breathing = Tween(begin: 1.0, end: DeckMotion.breathLow).chain(CurveTween(curve: Curves.easeInOut));

  /// 0 the picture, 1 the check: there in 140 ms, back when the hold is over.
  double get _shown {
    final total = check.duration!.inMilliseconds, ms = check.value * total, hold = DeckMotion.checkHold.inMilliseconds;
    return check.isAnimating ? (ms < hold ? ms / 140 : (total - ms) / (total - hold)).clamp(0.0, 1.0) : 0;
  }

  double get _drawn => still
      ? 1
      : Curves.easeOut.transform(
          (check.value * check.duration!.inMilliseconds / DeckMotion.checkDraw.inMilliseconds).clamp(0.0, 1.0),
        );

  @override
  Widget build(BuildContext context) {
    final alignment = start ? Alignment.centerLeft : Alignment.center;
    final ink = DeckColors.of(context).ink;
    return AnimatedBuilder(
      animation: Listenable.merge([breath, check]),
      builder: (_, picture) {
        final shown = _shown;
        return CustomPaint(
          foregroundPainter: shown == 0 ? null : _Check(ink.withValues(alpha: shown), _drawn, alignment),
          child: Opacity(
            opacity: _breathing.evaluate(breath) * (1 - shown),
            child: Transform.scale(scale: still ? 1 : 1 - .2 * shown, child: picture),
          ),
        );
      },
      child: AnimatedSwitcher(
        duration: DeckMotion.fade,
        layoutBuilder: (current, previous) => Stack(
          alignment: alignment,
          clipBehavior: Clip.none,
          // The old picture must not take room, or it would move the new one.
          children: [for (final p in previous) Positioned(child: IgnorePointer(child: p)), ?current],
        ),
        child: child,
      ),
    );
  }
}

class _Check extends CustomPainter {
  const _Check(this.color, this.drawn, this.alignment);

  final Color color;
  final double drawn;
  final Alignment alignment;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.height, 30.0);
    final box = alignment.inscribe(Size.square(side), Offset.zero & size), unit = side / 24;
    final path = Path()
      ..moveTo(5, 12.5)
      ..lineTo(9.5, 17)
      ..lineTo(19, 7.5);
    final line = path.computeMetrics().first;
    canvas
      ..translate(box.left, box.top)
      ..scale(unit)
      ..drawPath(
        line.extractPath(0, line.length * drawn),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_Check old) => old.drawn != drawn || old.color != color || old.alignment != alignment;
}
