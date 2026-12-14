import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:deck_ui/deck_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'deck_button.dart';

/// A small panel next to what it is about, with the rest of the screen dimmed.
/// A tap anywhere else closes it. It is always there, so that it can fade.
class PopPanel extends StatefulWidget {
  const PopPanel({
    super.key,
    required this.open,
    required this.anchor,
    required this.area,
    required this.size,
    required this.label,
    required this.onClose,
    required this.child,
  });

  static const padding = 8.0;

  final bool open;

  /// What it belongs to, and the part of the screen it has to stay in.
  final Rect anchor, area;
  final Size size;
  final String label;
  final VoidCallback onClose;
  final Widget child;

  /// Above, below or beside [anchor], where there is room. Above comes first,
  /// because the hand is below.
  static Rect place(Rect anchor, Rect area, Size size) {
    const gap = DeckGrid.gap;
    final w = math.min(size.width, area.width), h = math.min(size.height, area.height);
    final x = (anchor.center.dx - w / 2).clamp(area.left, area.right - w);
    final y = (anchor.center.dy - h / 2).clamp(area.top, area.bottom - h);
    final places = [
      Rect.fromLTWH(x, anchor.top - gap - h, w, h),
      Rect.fromLTWH(x, anchor.bottom + gap, w, h),
      Rect.fromLTWH(anchor.right + gap, y, w, h),
      Rect.fromLTWH(anchor.left - gap - w, y, w, h),
    ];
    bool fits(Rect r) => area.inflate(.5).expandToInclude(r) == area.inflate(.5);
    return places.where(fits).firstOrNull ?? Rect.fromLTWH(x, y, w, h);
  }

  @override
  State<PopPanel> createState() => _PopPanelState();
}

class _PopPanelState extends State<PopPanel> with SingleTickerProviderStateMixin {
  static const _smallest = .94, _scrim = .62;

  late final _shown = AnimationController(
    vsync: this,
    duration: DeckMotion.fade,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener((status) {
      if (status.isDismissed) setState(() {});
    });
  late final _eased = CurvedAnimation(parent: _shown, curve: Curves.easeOut);

  /// What was open last, to show while it goes away.
  late PopPanel _last = widget;

  @override
  void initState() {
    super.initState();
    if (widget.open) unawaited(_shown.forward());
  }

  @override
  void didUpdateWidget(PopPanel old) {
    super.didUpdateWidget(old);
    if (widget.open) _last = widget;
    if (widget.open != old.open) unawaited(widget.open ? _shown.forward() : _shown.reverse());
  }

  @override
  void dispose() {
    _eased.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open && _shown.isDismissed) return const SizedBox.shrink();
    final c = DeckColors.of(context), still = isStill(context);
    final at = PopPanel.place(_last.anchor, _last.area, _last.size);
    final from = (_last.anchor.center - at.center);
    final panel = DecoratedBox(
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(DeckGrid.radius)),
      child: Padding(padding: const EdgeInsets.all(PopPanel.padding), child: _last.child),
    );
    final layers = Stack(fit: StackFit.expand, children: [
      Semantics(
        button: true,
        label: Copy.close,
        onTap: widget.onClose,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onClose,
          child: FadeTransition(
            opacity: _eased,
            child: RepaintBoundary(child: ColoredBox(color: c.ground.withValues(alpha: _scrim))),
          ),
        ),
      ),
      Positioned.fromRect(
        rect: at,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: _last.label,
          // Not a way to close it, unlike everything around it.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () {},
            child: FadeTransition(
              opacity: _eased,
              child: AnimatedBuilder(
                animation: _eased,
                builder: (_, child) => Transform.scale(
                  scale: still ? 1 : lerpDouble(_smallest, 1, _eased.value),
                  // Grows out of what it belongs to.
                  origin: Offset(
                    from.dx.clamp(-at.width / 2, at.width / 2),
                    from.dy.clamp(-at.height / 2, at.height / 2),
                  ),
                  child: child,
                ),
                child: RepaintBoundary(child: panel),
              ),
            ),
          ),
        ),
      ),
    ]);
    return PopScope(
      canPop: !widget.open,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && widget.open) widget.onClose();
      },
      child: IgnorePointer(
        ignoring: !widget.open,
        child: ExcludeSemantics(excluding: !widget.open, child: BlockSemantics(blocking: widget.open, child: layers)),
      ),
    );
  }
}
