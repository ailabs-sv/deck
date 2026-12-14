import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'deck_button.dart';
import 'spots.dart';

/// Under the buttons of a page, while one is being dragged: outlines of the
/// empty spots, and the tone of the spot it would land in.
class DropSpots extends StatefulWidget {
  const DropSpots({super.key, required this.page, required this.size, required this.hold});

  final DeckPage page;
  final Size size;
  final Hold hold;

  @override
  State<DropSpots> createState() => _DropSpotsState();
}

class _DropSpotsState extends State<DropSpots> with TickerProviderStateMixin {
  AnimationController _controller(Duration duration) =>
      AnimationController(vsync: this, duration: duration, animationBehavior: AnimationBehavior.preserve);

  late final _shown = _controller(DeckMotion.fade);
  late final _over = _controller(DeckMotion.fade ~/ 2);

  /// As they were when last needed, so that they can fade out in place.
  var _spots = <Spot>[];
  var _empty = <Rect>[];
  Rect? _target, _before;

  @override
  void initState() {
    super.initState();
    widget.hold.drag.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    widget.hold.drag.removeListener(_changed);
    _shown.dispose();
    _over.dispose();
    super.dispose();
  }

  void _changed() {
    final drag = widget.hold.drag.value;
    if (drag == null) {
      _spots = [];
      unawaited(_shown.reverse());
      return;
    }
    if (_spots.isEmpty) {
      _spots = spotsOf(widget.page, widget.size);
      _empty = [for (final s in _spots) if (s.key == null || s.key!.id == drag.key) s.rect];
      _target = _before = null;
      unawaited(_shown.forward());
    }
    final target = _spots.where((s) => s.block == drag.block && s.index == drag.index).firstOrNull?.rect;
    if (target == _target) return;
    _before = _target;
    _target = target;
    unawaited(_over.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _Painter(this, DeckColors.of(context))));
}

class _Painter extends CustomPainter {
  _Painter(this.state, this.colors) : super(repaint: Listenable.merge([state._shown, state._over]));

  final _DropSpotsState state;
  final DeckColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = state._shown.value, over = state._over.value;
    if (shown == 0) return;
    void outline(Rect spot, double opacity) => canvas.drawRRect(
          highlightShape(spot).deflate(.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = colors.muted.withValues(alpha: opacity * shown),
        );
    void fill(Rect? spot, double opacity) {
      if (spot == null || opacity == 0) return;
      canvas.drawRRect(highlightShape(spot), Paint()..color = colors.raised.withValues(alpha: opacity * shown));
      // So that it also shows on the app in use, which has this tone already.
      outline(spot, opacity * .6);
    }

    for (final spot in state._empty) {
      outline(spot, .3);
    }
    fill(state._before, 1 - over);
    fill(state._target, over);
  }

  @override
  bool shouldRepaint(_Painter old) => old.colors != colors;
}
