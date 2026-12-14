import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'accent_panel.dart';
import 'copy.dart';
import 'deck_button.dart';
import 'hold_layer.dart';
import 'idle_veil.dart';
import 'page_view.dart';
import 'pictures.dart';
import 'presses.dart';
import 'spots.dart';
import 'steady.dart';
import 'strip.dart';

class DeckScreen extends StatefulWidget {
  const DeckScreen({super.key, required this.controller, required this.onTheme, this.onStripLongPress});

  final DeckController controller;
  final ValueChanged<Brightness> onTheme;
  final void Function(BuildContext context)? onStripLongPress;

  @override
  State<DeckScreen> createState() => _DeckScreenState();
}

class _DeckScreenState extends State<DeckScreen> with SingleTickerProviderStateMixin {
  static const _slide = Duration(milliseconds: 360);

  late final _status = SteadyStatus(widget.controller);
  late final _activity = SteadyActivity(widget.controller, _status);
  late final _presses = Presses(widget.controller, _activity, onOffline: _lost);
  late final _live = ValueNotifier(_connected);
  late final _light = AnimationController(
    vsync: this,
    duration: DeckMotion.cascade,
    reverseDuration: DeckMotion.fade,
    value: _connected ? 1 : 0,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _pictures = Pictures(widget.controller);
  final _hold = Hold(), _accentAt = ValueNotifier<Rect?>(null);
  final _pages = PageController(), _page = ValueNotifier(0), _nudges = ValueNotifier(0);
  late var _layout = widget.controller.layout;

  /// The page being slid to after a tap on its name.
  int? _goingTo;
  var _pageOpacity = 1.0;

  bool get _connected => _status.value == LinkStatus.connected;

  @override
  void initState() {
    super.initState();
    _status.addListener(_statusChanged);
    widget.controller.addListener(_layoutChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_layoutChanged);
    _presses.dispose();
    _activity.dispose();
    _status.dispose();
    for (final d in [_live, _page, _nudges, _pages, _accentAt]) {
      d.dispose();
    }
    _light.dispose();
    _hold.dispose();
    super.dispose();
  }

  void _statusChanged() {
    if (_connected == _live.value) return;
    _live.value = _connected;
    if (!_connected) _presses.forgetAll();
    unawaited(_connected ? _light.forward() : _light.reverse());
  }

  /// A press found no Mac, which may be news to the screen.
  bool _lost() {
    _status.settle();
    if (_connected) return false;
    _nudge();
    return true;
  }

  void _nudge() => _nudges.value++;

  void _layoutChanged() {
    final layout = widget.controller.layout;
    if (layout == _layout) return;
    setState(() => _layout = layout);
    _pictures.keepOnly(layout.keys);
    final last = math.max(0, layout.pages.length - 1);
    if (_page.value <= last) return;
    _page.value = last;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients) _pages.jumpToPage(last);
    });
  }

  Future<void> _goTo(int page) async {
    if (page == _page.value) return;
    _page.value = _goingTo = page;
    if (isStill(context)) {
      setState(() => _pageOpacity = 0);
      await Future<void>.delayed(DeckMotion.fade ~/ 2);
      if (!mounted) return;
      if (_goingTo == page) _pages.jumpToPage(page);
      setState(() => _pageOpacity = 1);
    } else {
      await _pages.animateToPage(page, duration: _slide, curve: DeckMotion.ease);
    }
    if (!mounted || _goingTo != page) return;
    _goingTo = null;
    // Somewhere else, if a finger stopped it halfway.
    if (_pages.hasClients) _page.value = _pages.page!.round();
  }

  bool get _resting {
    final at = _pages.hasClients ? _pages.page : null;
    return at != null && (at - _page.value).abs() < .001;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IdleVeil(
          status: _status,
          child: LayoutBuilder(builder: (context, box) {
            final frame = _Frame.of(context, box.biggest);
            final strip = Strip(
              controller: widget.controller,
              status: _status,
              failure: _presses.failure,
              nudges: _nudges,
              page: _page,
              onPage: _goTo,
              onStatus: (at) => _accentAt.value = at,
              onTheme: widget.onTheme,
              turned: frame.sideways,
              camera: frame.camera,
              onLongPress: widget.onStripLongPress,
            );
            final area = frame.margin.deflateRect(frame.pages);
            return Stack(fit: StackFit.expand, children: [
              HoldLayer(
                hold: _hold,
                controller: widget.controller,
                activity: _activity,
                presses: _presses,
                pictures: _pictures,
                live: _live,
                light: _light,
                page: _page,
                area: area,
                resting: () => _resting,
                onPage: _goTo,
                child: Stack(children: [
                  Positioned.fromRect(rect: frame.pages, child: _buildPages(frame)),
                  Positioned.fromRect(
                    rect: frame.strip,
                    child: RepaintBoundary(
                      child: RotatedBox(quarterTurns: frame.sideways ? 3 : 0, child: strip),
                    ),
                  ),
                ]),
              ),
              AccentPanel(anchor: _accentAt, live: _live, controller: widget.controller, area: area),
            ]);
          }),
        ),
      );

  Widget _buildPages(_Frame frame) {
    if (_layout.pages.isEmpty) {
      return ValueListenableBuilder(
        valueListenable: _status,
        builder: (context, status, _) =>
            Sentence(Copy.toDo(status) ?? (status == LinkStatus.connected ? Copy.noPages : Copy.firstRun)),
      );
    }
    return AnimatedOpacity(
      opacity: _pageOpacity,
      duration: DeckMotion.fade ~/ 2,
      child: PageView.builder(
        controller: _pages,
        pageSnapping: false, // [_PagePhysics] does that.
        physics: _PagePhysics(() => _hold.free),
        // Keeps the neighbours ready, so that a swipe does not start by building one.
        allowImplicitScrolling: true,
        onPageChanged: (page) {
          if (_goingTo == null) _page.value = page;
        },
        itemCount: _layout.pages.length,
        itemBuilder: (context, i) => Padding(
          padding: frame.margin,
          child: DeckPageView(
            page: _layout.pages[i],
            size: frame.margin.deflateSize(frame.pages.size),
            controller: widget.controller,
            activity: _activity,
            presses: _presses,
            pictures: _pictures,
            hold: _hold,
            live: _live,
            light: _light,
            onDeadTap: _nudge,
          ),
        ),
      ),
    );
  }
}

/// Ordinary pages, except that a finger which was already down cannot swipe
/// them away under a button that is being held.
class _PagePhysics extends PageScrollPhysics {
  const _PagePhysics(this.free, {super.parent});

  final bool Function() free;

  @override
  _PagePhysics applyTo(ScrollPhysics? ancestor) => _PagePhysics(free, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      free() ? super.applyPhysicsToUserOffset(position, offset) : 0;

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) =>
      super.createBallisticSimulation(position, free() ? velocity : 0);
}

/// Where the strip and the pages go, around the camera and the system's bars.
class _Frame {
  _Frame({required this.sideways, required this.strip, required this.pages, required this.margin, required this.camera});

  final bool sideways;

  /// The strip's box, and the stretch of it behind the camera, from its start.
  final Rect strip;
  final ({double start, double end})? camera;

  /// Pages slide through this, with [margin] around each.
  final Rect pages;
  final EdgeInsets margin;

  static const _upright = 42.0, _sideways = 36.0;

  factory _Frame.of(BuildContext context, Size size) {
    const gap = DeckGrid.gap;
    final safe = MediaQuery.paddingOf(context);
    // Something longer than half an edge leaves no room next to it.
    final cameras = [
      for (final f in MediaQuery.displayFeaturesOf(context))
        if (f.type == DisplayFeatureType.cutout && f.bounds.longestSide < size.shortestSide / 2) f.bounds,
    ];
    final w = size.width, h = size.height;

    if (h >= w) {
      // Android says where the camera is, so the strip can go around it. When
      // the system only says how much to leave free, it goes below that.
      final camera = cameras.where((c) => c.center.dy < h / 4).firstOrNull;
      final top = camera == null ? safe.top : 0.0, thick = math.max(_upright, camera?.bottom ?? 0);
      final left = math.max(gap, safe.left), right = math.max(gap, safe.right);
      return _Frame(
        sideways: false,
        strip: Rect.fromLTRB(left - gap, top + 9, w - right + gap, top + thick + 1),
        camera: camera == null ? null : (start: camera.left - left + gap, end: camera.right - left + gap),
        pages: Rect.fromLTRB(0, top + thick + gap, w, h),
        margin: EdgeInsets.fromLTRB(left, 0, right, math.max(gap, safe.bottom)),
      );
    }

    // The strip goes where the camera is, or else the page would lose space on
    // both sides. It reads upwards, so it starts at the bottom.
    final left = cameras.where((c) => c.center.dx < w / 4).firstOrNull;
    final right = cameras.where((c) => c.center.dx > w * 3 / 4).firstOrNull;
    final camera = left ?? right, onRight = left == null && right != null;
    final thick = math.max(_sideways, left?.right ?? (right == null ? 0.0 : w - right.left));
    final edge = camera == null ? safe.left : 0.0;
    final top = math.max(gap, safe.top), bottom = math.max(gap, safe.bottom);
    final length = h - top - bottom + 2 * gap;
    return _Frame(
      sideways: true,
      strip: onRight
          ? Rect.fromLTWH(w - thick - 2, top - gap, thick - 6, length)
          : Rect.fromLTWH(edge + gap, top - gap, thick - 6, length),
      camera: camera == null ? null : (start: h - bottom + gap - camera.bottom, end: h - bottom + gap - camera.top),
      pages: onRight ? Rect.fromLTRB(0, 0, w - thick, h) : Rect.fromLTRB(edge + thick, 0, w, h),
      margin: EdgeInsets.fromLTRB(
        onRight ? math.max(gap, safe.left) : gap,
        top,
        onRight ? gap : math.max(gap, safe.right),
        bottom,
      ),
    );
  }
}
