import 'dart:async';
import 'dart:math' as math;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'deck_button.dart';
import 'steady.dart';

/// Page names, the Mac's status and the theme switch, along the edge with the
/// camera. It is always written from left to right here; the screen turns it.
class Strip extends StatefulWidget {
  const Strip({
    super.key,
    required this.controller,
    required this.status,
    required this.failure,
    required this.nudges,
    required this.page,
    required this.onPage,
    required this.onStatus,
    required this.onTheme,
    required this.turned,
    this.camera,
    this.onLongPress,
  });

  final DeckController controller;
  final SteadyStatus status;
  final ValueListenable<PressStatus?> failure;

  /// Goes up when a button was touched that cannot do anything without a Mac.
  final ValueListenable<int> nudges;
  final ValueListenable<int> page;
  final ValueChanged<int> onPage;
  /// The Mac's name was tapped, here on the screen. Only while connected.
  final ValueChanged<Rect> onStatus;
  final ValueChanged<Brightness> onTheme;

  /// Whether the screen shows this turned to read upwards.
  final bool turned;

  /// The stretch that the camera takes up.
  final ({double start, double end})? camera;
  final void Function(BuildContext context)? onLongPress;

  @override
  State<Strip> createState() => _StripState();
}

class _StripState extends State<Strip> with TickerProviderStateMixin {
  static const _patience = Duration(seconds: 10);
  static const _left = 22.0, _right = 18.0, _space = 14.0;

  late final _shake = AnimationController(
    vsync: this,
    duration: DeckMotion.shake,
    animationBehavior: AnimationBehavior.preserve,
  );
  Timer? _timer;
  var _wasConnected = false, _patient = true;

  @override
  void initState() {
    super.initState();
    widget.nudges.addListener(_nudge);
    widget.status.addListener(_statusChanged);
    _statusChanged();
    _timer = Timer(_patience, () => setState(() => _patient = false));
  }

  @override
  void dispose() {
    widget.nudges.removeListener(_nudge);
    widget.status.removeListener(_statusChanged);
    _timer?.cancel();
    _shake.dispose();
    super.dispose();
  }

  void _nudge() => unawaited(_shake.forward(from: 0));

  void _statusChanged() => _wasConnected |= widget.status.value == LinkStatus.connected;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: widget.onLongPress == null ? null : () => widget.onLongPress!(context),
          child: ListenableBuilder(
            listenable: Listenable.merge([widget.controller, widget.status, widget.failure]),
            builder: (context, _) => LayoutBuilder(builder: (context, box) => _row(context, box.maxWidth)),
          ),
        ),
      );

  Widget _row(BuildContext context, double length) {
    final status = widget.status.value, pages = widget.controller.layout.pages;
    final failure = widget.failure.value;
    // With no page the sentence in the middle already says what to do.
    final toDo = pages.isEmpty ? null : Copy.toDo(status);
    final message = toDo ?? (failure == null ? null : Copy.failure(failure).message);
    final (state, text) = switch (status) {
      LinkStatus.connected => (_Dot.solid, widget.controller.hostName ?? 'Mac'),
      _ when Copy.toDo(status) != null => (_Dot.ring, null),
      _ when _wasConnected => (_Dot.ring, Copy.reconnecting),
      _ when _patient => (_Dot.breathing, Copy.connecting),
      _ => (_Dot.ring, Copy.searching),
    };

    final left = AnimatedSwitcher(
      duration: DeckMotion.fade,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
      child: message == null
          ? _Names(pages: pages, page: widget.page, onPage: widget.onPage)
          : _shaken(
              key: ValueKey(message),
              still: toDo == null,
              Padding(
                padding: const EdgeInsets.only(left: _space / 2),
                child: Semantics(
                  liveRegion: true,
                  child: _Message(message),
                ),
              ),
            ),
    );
    final right = Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: _shaken(
          _Status(dot: state, text: text, onTap: status == LinkStatus.connected ? widget.onStatus : null),
        ),
      ),
      _ThemeSwitch(onTheme: widget.onTheme, turned: widget.turned),
    ]);

    // Names start half a space further left, because each has that much around
    // it to touch.
    var start = _left - _space / 2, end = length;
    final camera = widget.camera;
    if (camera != null) {
      final middle = (camera.start + camera.end) / 2 / length;
      if (middle > .25 && middle < .75) {
        return Stack(children: [
          Positioned(left: start, width: camera.start - 8 - start, top: 0, bottom: 0, child: left),
          Positioned(
            left: camera.end + 8,
            right: 0,
            top: 0,
            bottom: 0,
            child: Align(alignment: Alignment.centerRight, child: right),
          ),
        ]);
      }
      if (middle <= .25) start = math.max(start, camera.end + 8);
      if (middle >= .75) end = math.min(end, camera.start - 8 + _right);
    }
    return Padding(
      padding: EdgeInsets.only(left: start, right: length - end),
      child: Row(children: [
        Expanded(child: Align(alignment: Alignment.centerLeft, child: left)),
        ConstrainedBox(constraints: BoxConstraints(maxWidth: (end - start) * .45 + _Status.before), child: right),
      ]),
    );
  }

  Widget _shaken(Widget child, {Key? key, bool still = false}) => AnimatedBuilder(
        key: key,
        animation: _shake,
        builder: (context, child) {
          final moving = _shake.isAnimating && !still, fadeOnly = isStill(context);
          return Opacity(
            opacity: moving && fadeOnly ? 1 - .7 * (1 - (2 * _shake.value - 1).abs()) : 1,
            child: Transform.translate(
              offset: Offset(moving && !fadeOnly ? shakePath.evaluate(_shake) : 0, 0),
              child: child,
            ),
          );
        },
        child: child,
      );
}

/// What to do about something, on two lines at most. The camera can leave so
/// little room that only smaller letters fit.
class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  static const _lines = 2, _sizes = [14.0, 13.0, 12.0];

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final ink = DeckColors.of(context).ink;
        final painter = TextPainter(textDirection: TextDirection.ltr, maxLines: _lines);
        final size = _sizes.firstWhere((s) {
          painter
            ..text = TextSpan(text: text, style: deckText(size: s, color: ink))
            ..layout(maxWidth: box.maxWidth);
          return !painter.didExceedMaxLines;
        }, orElse: () => _sizes.last);
        painter.dispose();
        return Text(
          text,
          maxLines: _lines,
          textScaler: TextScaler.noScaling,
          style: deckText(size: size, color: ink),
        );
      });
}

class _Names extends StatelessWidget {
  const _Names({required this.pages, required this.page, required this.onPage});

  final List<DeckPage> pages;
  final ValueListenable<int> page;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ValueListenableBuilder(
          valueListenable: page,
          builder: (context, current, _) => Row(children: [
            for (final (i, p) in pages.indexed) _PageName(p.name, selected: i == current, onTap: () => onPage(i)),
          ]),
        ),
      );
}

class _PageName extends StatefulWidget {
  const _PageName(this.name, {required this.selected, required this.onTap});

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PageName> createState() => _PageNameState();
}

class _PageNameState extends State<_PageName> {
  @override
  void initState() {
    super.initState();
    if (widget.selected) _reveal(Duration.zero);
  }

  @override
  void didUpdateWidget(_PageName old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) _reveal(isStill(context) ? Duration.zero : DeckMotion.highlight);
  }

  void _reveal(Duration duration) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(Scrollable.ensureVisible(context, alignment: .5, duration: duration, curve: DeckMotion.ease));
        }
      });

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context);
    return Semantics(
      button: true,
      selected: widget.selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: double.infinity,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: _StripState._space / 2),
          child: AnimatedDefaultTextStyle(
            duration: DeckMotion.fade,
            style: deckText(size: 14, color: widget.selected ? c.ink : c.muted),
            child: Text(widget.name, maxLines: 1, softWrap: false),
          ),
        ),
      ),
    );
  }
}

enum _Dot { solid, ring, breathing }

class _Status extends StatefulWidget {
  const _Status({required this.dot, required this.text, required this.onTap});

  /// Room to its left, which also counts as touching it.
  static const before = 12.0;

  final _Dot dot;
  final String? text;
  final ValueChanged<Rect>? onTap;

  @override
  State<_Status> createState() => _StatusState();
}

class _StatusState extends State<_Status> with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _opacity =
      _breath.drive(Tween(begin: 1.0, end: DeckMotion.breathLow).chain(CurveTween(curve: Curves.easeInOut)));

  @override
  void initState() {
    super.initState();
    _breathe();
  }

  @override
  void didUpdateWidget(_Status old) {
    super.didUpdateWidget(old);
    if (widget.dot != old.dot) _breathe();
  }

  void _breathe() => unawaited(
        widget.dot == _Dot.breathing ? _breath.repeat(reverse: true) : _breath.animateBack(0, duration: DeckMotion.fade),
      );

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  void _tap() {
    final box = context.findRenderObject()! as RenderBox;
    final at = Rect.fromLTRB(_Status.before, 0, box.size.width, box.size.height);
    widget.onTap!(MatrixUtils.transformRect(box.getTransformTo(null), at));
  }

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context), text = widget.text;
    final dot = widget.dot == _Dot.solid ? c.connected : c.ink;
    final status = Row(mainAxisSize: MainAxisSize.min, children: [
      RepaintBoundary(
        child: FadeTransition(
          opacity: _opacity,
          child: AnimatedContainer(
            duration: DeckMotion.fade,
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dot.withValues(alpha: widget.dot == _Dot.ring ? 0 : 1),
              border: Border.all(color: dot, width: 1.5),
            ),
          ),
        ),
      ),
      if (text != null) ...[
        const SizedBox(width: 8),
        Flexible(
          child: Semantics(
            liveRegion: true,
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: deckText(size: 14, color: c.muted)),
          ),
        ),
      ],
    ]);
    return Semantics(
      button: widget.onTap != null,
      hint: widget.onTap == null ? null : Copy.accent,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap == null ? null : _tap,
        child: Container(
          height: double.infinity,
          padding: const EdgeInsets.only(left: _Status.before),
          child: status,
        ),
      ),
    );
  }
}

class _ThemeSwitch extends StatelessWidget {
  const _ThemeSwitch({required this.onTheme, required this.turned});

  final ValueChanged<Brightness> onTheme;
  final bool turned;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: dark ? 'Light mode' : 'Dark mode',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTheme(dark ? Brightness.light : Brightness.dark),
        child: Container(
          height: double.infinity,
          padding: const EdgeInsets.only(left: 14, right: _StripState._right),
          child: RotatedBox(
            quarterTurns: turned ? 1 : 0, // The sun and moon stay upright.
            child: Icon(dark ? ThemeGlyphs.toLight : ThemeGlyphs.toDark, size: 20, color: DeckColors.of(context).muted),
          ),
        ),
      ),
    );
  }
}
