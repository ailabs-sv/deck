import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'deck_button.dart';
import 'monitor_menu.dart';
import 'pictures.dart';
import 'pop_panel.dart';
import 'presses.dart';
import 'spots.dart';

/// Holding a button lifts it off its page. From there it can be opened on
/// another monitor, or dragged to another spot.
///
/// This sits around the pages instead of in the buttons, because a held button
/// outlives its place: the page can be swiped away or change under it.
class HoldLayer extends StatefulWidget {
  const HoldLayer({
    super.key,
    required this.hold,
    required this.controller,
    required this.activity,
    required this.presses,
    required this.pictures,
    required this.live,
    required this.light,
    required this.page,
    required this.area,
    required this.resting,
    required this.onPage,
    required this.child,
  });

  final Hold hold;
  final DeckController controller;
  final ValueListenable<DeckActivity> activity;
  final Presses presses;
  final Pictures pictures;
  final ValueListenable<bool> live;
  final Animation<double> light;
  final ValueListenable<int> page;

  /// Where the buttons of a page are while it stands still.
  final Rect area;

  /// False while the pages are moving.
  final bool Function() resting;
  final ValueChanged<int> onPage;
  final Widget child;

  static const after = Duration(milliseconds: 380);
  static const pageTurn = Duration(milliseconds: 600);

  /// This close to the side of the screen, the next page comes.
  static const edge = 28.0;

  /// For the new layout, after the Mac has said that all is well.
  static const patience = Duration(seconds: 1);

  @override
  State<HoldLayer> createState() => _HoldLayerState();
}

enum _Phase {
  /// Off the page, at its own place. Perhaps with the menu next to it.
  lifted,
  dragging,

  /// Dropped. The Mac has not answered yet.
  waiting,

  /// On its way to the spot it belongs to now.
  landing,
}

class _Held {
  _Held(this.spot, this.key, this.downAt);

  /// Where it came from, which also decides its size until it lands.
  final Spot spot;
  final DeckKey key;
  final Offset downAt;

  var phase = _Phase.lifted;
  var menu = false;

  /// Where it lands. [to] is null when it has no place on this page any more.
  Rect from = Rect.zero;
  double scale = 1;
  Spot? to;
  VoidCallback? landed;
}

class _HoldLayerState extends State<HoldLayer> with TickerProviderStateMixin {
  static const _liftScale = 1.06, _catchUp = Duration(milliseconds: 160);

  /// A large button shrinks to about this while it is dragged, or it would
  /// hide the spot it is going to. Never to less than half.
  static const _draggedSide = 136.0;

  /// The part of a landing in which one size makes way for another. Short,
  /// because two pictures at once look like a mistake.
  static const _change = Interval(0, .3);

  AnimationController _controller([Duration? duration]) =>
      AnimationController(vsync: this, duration: duration, animationBehavior: AnimationBehavior.preserve);

  /// 0 pressed down, 1 lifted. Unbounded, because it overshoots a little.
  late final _lift = AnimationController.unbounded(vsync: this, value: 0, animationBehavior: AnimationBehavior.preserve);

  /// From its place to under the finger, once it is clear that it is a drag.
  late final _follow = _controller(_catchUp);
  late final _landing = _controller()
    ..addStatusListener((status) {
      if (status.isCompleted) _finish();
    });
  late final _breath = _controller(DeckMotion.breath);
  final _finger = ValueNotifier(Offset.zero);

  late var _pages = widget.controller.layout.pages;
  final _spots = <int, List<Spot>>{};
  late var _displays = widget.controller.displays;
  _Held? _held;
  Timer? _edgeTimer, _patience, _slow;
  var _edge = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_macChanged);
    widget.live.addListener(_liveChanged);
  }

  @override
  void didUpdateWidget(HoldLayer old) {
    super.didUpdateWidget(old);
    if (widget.area == old.area) return;
    // The phone was turned. Nothing is where it was.
    _spots.clear();
    if (_held == null) return;
    _stopTimers();
    _landing.stop();
    _held = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _letGo();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_macChanged);
    widget.live.removeListener(_liveChanged);
    _stopTimers();
    for (final c in [_lift, _follow, _landing, _breath]) {
      c.dispose();
    }
    _finger.dispose();
    super.dispose();
  }

  void _stopTimers() {
    _edgeTimer?.cancel();
    _patience?.cancel();
    _slow?.cancel();
    _edge = 0;
  }

  // What changes from the other side.

  void _liveChanged() {
    if (!widget.live.value) _land(back: true);
  }

  void _macChanged() {
    final displays = widget.controller.displays, pages = widget.controller.layout.pages;
    if (!listEquals(displays, _displays)) {
      _displays = displays;
      if (_held case final held? when held.menu) _land();
    }
    if (listEquals(pages, _pages)) return;
    _pages = pages;
    _spots.clear();
    final held = _held;
    if (held == null) return;
    if (held.phase != _Phase.waiting) return _land(back: true);
    final (_, now) = _find(held.key.id);
    final drag = widget.hold.drag.value;
    if (now?.block == drag?.block && now?.index == drag?.index || now == null) _land();
  }

  // Where things are.

  List<Spot> _spotsOf(int page) => page < 0 || page >= _pages.length
      ? const []
      : _spots[page] ??= [
          for (final s in spotsOf(_pages[page], widget.area.size))
            (
              block: s.block,
              index: s.index,
              key: s.key,
              size: s.size,
              besideApps: s.besideApps,
              rect: s.rect.shift(widget.area.topLeft),
            ),
        ];

  Spot? _spotAt(Offset at) =>
      _spotsOf(widget.page.value).where((s) => s.rect.inflate(DeckGrid.gap / 2).contains(at)).firstOrNull;

  (int, Spot?) _find(int keyId) {
    for (var page = 0; page < _pages.length; page++) {
      final spot = _spotsOf(page).where((s) => s.key?.id == keyId).firstOrNull;
      if (spot != null) return (page, spot);
    }
    return (-1, null);
  }

  Offset _local(Offset global) => (context.findRenderObject()! as RenderBox).globalToLocal(global);

  bool _mayHold(Offset global) {
    final at = _local(global);
    return widget.live.value &&
        _spotsOf(widget.page.value).any((s) => s.key != null && s.rect.contains(at));
  }

  // The finger.

  Drag? _start(Offset global) {
    final at = _local(global), spot = _spotAt(at), key = spot?.key;
    if (key == null || !widget.live.value || !widget.resting()) return null;
    if (_held?.phase == _Phase.landing) _finish();
    if (_held != null) return null;

    final held = _Held(spot!, key, at)..menu = key.isApp && _displays.length > 1;
    setState(() => _held = held);
    widget.hold.away.value = key.id;
    _finger.value = at;
    _follow.value = 0;
    _lift.value = 0;
    unawaited(_lift.animateTo(1, duration: DeckMotion.pressOut, curve: DeckMotion.spring));
    unawaited(HapticFeedback.mediumImpact());
    return _Finger(this, held);
  }

  void _moved(_Held held, Offset global) {
    if (held != _held) return;
    final at = _local(global);
    if (held.phase == _Phase.lifted && (at - held.downAt).distance > kTouchSlop) {
      setState(() => held
        ..phase = _Phase.dragging
        ..menu = false);
      isStill(context) ? _follow.value = 1 : unawaited(_follow.forward());
    }
    if (held.phase != _Phase.dragging) return;
    _finger.value = at;
    _aim(held);
    _watchEdge(held);
  }

  void _released(_Held held) {
    if (held != _held) return;
    if (held.phase == _Phase.dragging) {
      unawaited(_drop(held));
    } else if (!held.menu) {
      _land();
    }
  }

  void _cancelled(_Held held) {
    if (held == _held) _land(back: true);
  }

  void _aim(_Held held) {
    final over = _spotAt(_finger.value);
    widget.hold.drag.value = (key: held.key.id, block: over?.block, index: over?.index);
  }

  void _watchEdge(_Held held, [Duration wait = HoldLayer.pageTurn]) {
    final x = _finger.value.dx, width = context.size!.width;
    final edge = x < HoldLayer.edge ? -1 : x > width - HoldLayer.edge ? 1 : 0;
    if (edge == _edge) return;
    _edge = edge;
    _edgeTimer?.cancel();
    final next = widget.page.value + edge;
    if (edge == 0 || next < 0 || next >= _pages.length) return;
    _edgeTimer = Timer(wait, () {
      widget.onPage(next);
      _aim(held);
      // Staying there goes on to the page after that.
      _edge = 0;
      _watchEdge(held, HoldLayer.pageTurn + DeckMotion.travel);
    });
  }

  Future<void> _drop(_Held held) async {
    _stopTimers();
    final over = _spotAt(_finger.value);
    if (over == null || over.key?.id == held.key.id) return _land(back: true);

    setState(() => held.phase = _Phase.waiting);
    _slow = Timer(DeckMotion.waitingAfter, () => unawaited(_breath.repeat(reverse: true)));
    final id = held.key.id;
    final status = await widget.presses.move(id, block: over.block, index: over.index);
    // Landed already if the new layout was here first, or the Mac was lost.
    if (!mounted || held != _held || held.phase != _Phase.waiting) return;
    if (status == PressStatus.ok) {
      _patience = Timer(HoldLayer.patience, () => _land(back: true));
    } else {
      // Only a button that is back on its page can say what went wrong.
      _land(back: true, landed: () => unawaited(widget.presses.fail(id, status)));
    }
  }

  // The end.

  Rect get _rect => switch (_held!) {
        _Held(phase: _Phase.landing, :final from, :final to) =>
          isStill(context) ? from : Rect.lerp(from, to?.rect ?? from, DeckMotion.ease.transform(_landing.value))!,
        final held => Rect.fromCenter(
            center: Offset.lerp(
              held.spot.rect.center,
              // It shrinks around the finger.
              _finger.value - (held.downAt - held.spot.rect.center) * _draggedScale(held),
              _followed,
            )!,
            width: held.spot.rect.width,
            height: held.spot.rect.height,
          ),
      };

  double get _followed => Curves.easeOut.transform(_follow.value);

  double _draggedScale(_Held held) =>
      isStill(context) ? 1 : (_draggedSide / held.spot.rect.longestSide).clamp(.5, _liftScale);

  double _scale(_Held held) =>
      lerpDouble(lerpDouble(DeckMotion.pressScale, _liftScale, _lift.value), _draggedScale(held), _followed)!;

  /// Brings the button to the spot that it has now. With [back], to whatever
  /// page that is on.
  void _land({bool back = false, VoidCallback? landed}) {
    final held = _held;
    if (held == null || held.phase == _Phase.landing) return;
    _stopTimers();
    final from = _rect;
    final (page, to) = _find(held.key.id);
    final here = page == widget.page.value;
    setState(() => held
      ..from = from
      ..scale = _scale(held)
      ..to = here || back ? to : null
      ..landed = landed
      ..menu = false
      ..phase = _Phase.landing);
    if (!here && back && to != null) widget.onPage(page);
    widget.hold.drag.value = null;
    if (_breath.value > 0) unawaited(_breath.animateBack(0, duration: DeckMotion.fade));
    _landing.duration = isStill(context) || to?.rect == from ? DeckMotion.fade : DeckMotion.travel;
    unawaited(_landing.forward(from: 0));
  }

  void _finish() {
    final landed = _held?.landed;
    _landing.stop();
    setState(() => _held = null);
    _letGo();
    landed?.call();
  }

  void _letGo() {
    _breath.value = 0;
    widget.hold
      ..drag.value = null
      ..away.value = null;
  }

  void _openOn(DeckDisplay display) {
    unawaited(HapticFeedback.selectionClick());
    unawaited(widget.presses.press(_held!.key, display: display.id));
    _land();
  }

  @override
  Widget build(BuildContext context) {
    final held = _held, settings = MediaQuery.maybeGestureSettingsOf(context);
    final room = Size(widget.area.width - 2 * PopPanel.padding, widget.area.height - 2 * PopPanel.padding);
    final map = _displays.isEmpty ? null : MonitorMap.of(_displays, room);
    return Stack(fit: StackFit.expand, children: [
      RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          _HoldRecognizer: GestureRecognizerFactoryWithHandlers<_HoldRecognizer>(
            _HoldRecognizer.new,
            (r) => r
              ..allowed = _mayHold
              ..gestureSettings = settings
              ..onStart = _start,
          ),
        },
        child: widget.child,
      ),
      // Keeps other fingers from pressing and swiping meanwhile. Not once it is
      // dropped: a slow Mac must not block the rest of the deck.
      IgnorePointer(
        ignoring: held?.phase != _Phase.lifted && held?.phase != _Phase.dragging,
        child: const Listener(behavior: HitTestBehavior.opaque, child: SizedBox.expand()),
      ),
      PopPanel(
        open: held != null && held.menu,
        anchor: held == null ? Rect.zero : _lifted(held.spot.rect, _liftScale),
        area: widget.area,
        size: Size((map?.size.width ?? 0) + 2 * PopPanel.padding, (map?.size.height ?? 0) + 2 * PopPanel.padding),
        label: Copy.openWhere(held?.key.label ?? ''),
        onClose: _land,
        child: map == null ? const SizedBox() : MonitorMenu(displays: _displays, map: map, onChosen: _openOn),
      ),
      if (held != null)
        IgnorePointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(child: _heldButton(context, held)),
          ),
        ),
    ]);
  }

  static Rect _lifted(Rect r, double scale) =>
      Rect.fromCenter(center: r.center, width: r.width * scale, height: r.height * scale);

  Widget _heldButton(BuildContext context, _Held held) {
    final still = isStill(context), landing = held.phase == _Phase.landing;
    final to = held.to;
    _HeldFace face(Spot spot) => _HeldFace(
          // The layout may have given it another icon meanwhile.
          deckKey: spot.key ?? held.key,
          spot: spot,
          controller: widget.controller,
          activity: widget.activity,
          pictures: widget.pictures,
        );
    final from = face((
      block: held.spot.block,
      index: held.spot.index,
      key: held.key,
      size: held.spot.size,
      besideApps: held.spot.besideApps,
      rect: held.spot.rect,
    ));
    // In another size it looks different, so that one fades in on the way.
    final changes = landing &&
        (to == null || still && to.rect != held.from || to.size != held.spot.size || to.rect.size != held.spot.rect.size);
    final target = landing && changes && to != null ? face(to) : null;
    final colors = DeckColors.of(context);

    return AnimatedBuilder(
      animation: Listenable.merge([_lift, _follow, _landing, _breath, _finger, widget.light, widget.activity]),
      builder: (context, _) {
        final t = landing ? _landing.value : 0.0, rect = _rect;
        final light = lerpDouble(DeckMotion.offlineOpacity, 1, widget.light.value)!;
        final inUse = widget.activity.value.active.contains(held.key.id);
        final scale = still ? 1.0 : landing ? lerpDouble(held.scale, 1, DeckMotion.ease.transform(t))! : _scale(held);

        Widget at(Rect rect, double opacity, Widget face, Size own) {
          final fit = math.min(rect.width / own.width, rect.height / own.height) * scale;
          final corner = rect.center - own.center(Offset.zero) * fit;
          // Always laid out in the same place, only painted somewhere else.
          return Positioned(
            left: 0,
            top: 0,
            width: own.width,
            height: own.height,
            child: Transform(
              transform: Matrix4.translationValues(corner.dx, corner.dy, 0)..scaleByDouble(fit, fit, 1, 1),
              child: Opacity(opacity: opacity.clamp(0, 1), child: face),
            ),
          );
        }

        final breath = lerpDouble(1, DeckMotion.breathLow, Curves.easeInOut.transform(_breath.value))!;
        final raised = landing && !inUse || landing && to == null ? 1 - t : 1.0;
        final faded = still || to == null ? t : _change.transform(t);
        final end = still && to != null ? to.rect : rect;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _Plate([
                if (end != rect) ...[
                  (rect, 1 - t),
                  if (inUse) (end, t),
                ] else
                  (_lifted(rect, scale), raised),
              ], colors.raised, colors.ground, light),
            ),
          ),
          at(rect, (changes ? 1 - faded : 1) * breath * light, from, held.spot.rect.size),
          if (target != null) at(end, faded * light, target, to!.rect.size),
        ]);
      },
    );
  }
}

class _HoldRecognizer extends DelayedMultiDragGestureRecognizer {
  _HoldRecognizer() : super(delay: HoldLayer.after);

  bool Function(Offset global)? allowed;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (allowed?.call(event.position) ?? false) && super.isPointerAllowed(event);
}

class _Finger extends Drag {
  _Finger(this.layer, this.held);

  final _HoldLayerState layer;
  final _Held held;

  @override
  void update(DragUpdateDetails details) => layer._moved(held, details.globalPosition);
  @override
  void end(DragEndDetails details) => layer._released(held);
  @override
  void cancel() => layer._cancelled(held);
}

/// What the held button stands on, with a thin edge that keeps it apart from
/// whatever it is above.
class _Plate extends CustomPainter {
  const _Plate(this.places, this.color, this.edge, this.light);

  final List<(Rect, double)> places;
  final Color color, edge;
  final double light;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (rect, opacity) in places) {
      final shape = highlightShape(rect), alpha = opacity * light;
      canvas
        ..drawRRect(shape.inflate(2), Paint()..color = edge.withValues(alpha: alpha))
        ..drawRRect(shape, Paint()..color = color.withValues(alpha: alpha));
    }
  }

  @override
  bool shouldRepaint(_Plate old) => true;
}

/// The face of the held button, up to date like any other.
class _HeldFace extends StatelessWidget {
  const _HeldFace({
    required this.deckKey,
    required this.spot,
    required this.controller,
    required this.activity,
    required this.pictures,
  });

  final DeckKey deckKey;
  final Spot spot;
  final DeckController controller;
  final ValueListenable<DeckActivity> activity;
  final Pictures pictures;

  @override
  Widget build(BuildContext context) {
    final reading = deckKey.widget == null ? null : controller.reading(deckKey.id);
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: Listenable.merge([controller, activity, reading]),
        builder: (context, _) => KeyFace(
          deckKey: deckKey,
          size: spot.size,
          besideApps: spot.besideApps,
          icon: pictures.of(deckKey),
          running: activity.value.running.contains(deckKey.id),
          active: activity.value.active.contains(deckKey.id),
          reading: reading?.value,
        ),
      ),
    );
  }
}
