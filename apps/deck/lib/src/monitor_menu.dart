import 'dart:math' as math;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'pop_panel.dart';

/// The monitors as they stand on the desk, small enough to fit in a menu and
/// large enough to touch.
class MonitorMap {
  const MonitorMap._(this.size, this.tiles);

  final Size size;

  /// One per display, in the same order.
  final List<Rect> tiles;

  static const touch = 48.0, _gap = 4.0;
  static const _comfortable = Size(272, 176);

  factory MonitorMap.of(List<DeckDisplay> displays, Size max) {
    final frames = [for (final d in displays) d.frame];
    final all = frames.reduce((a, b) => a.expandToInclude(b));
    double fit(Size box) => math.min(box.width / all.width, box.height / all.height);
    final shortest = frames.map((f) => f.shortestSide).reduce(math.min);
    final scale = math.max(
      fit(Size(math.min(_comfortable.width, max.width), math.min(_comfortable.height, max.height))),
      (touch + _gap) / shortest,
    );
    final overlap = [
      for (final (i, a) in frames.indexed)
        for (final b in frames.skip(i + 1)) a.deflate(1).overlaps(b.deflate(1)),
    ].contains(true);
    if (overlap || scale > fit(max)) return MonitorMap._grid(displays.length, max);
    return MonitorMap._(all.size * scale, [
      for (final f in frames)
        Rect.fromLTWH(
          (f.left - all.left) * scale,
          (f.top - all.top) * scale,
          f.width * scale,
          f.height * scale,
        ).deflate(_gap / 2),
    ]);
  }

  /// For an arrangement that is too long to draw: in order, all alike.
  factory MonitorMap._grid(int count, Size max) {
    const tile = Size(104, 66);
    final columns = (max.width ~/ tile.width).clamp(1, math.max(1, math.sqrt(count).ceil())).toInt();
    final rows = (count / columns).ceil();
    final h = math.max(touch + _gap, math.min(tile.height, max.height / rows));
    return MonitorMap._(Size(columns * tile.width, rows * h), [
      for (var i = 0; i < count; i++)
        Rect.fromLTWH(i % columns * tile.width, i ~/ columns * h, tile.width, h).deflate(_gap / 2),
    ]);
  }
}

/// Where an app can go. The contents of a [PopPanel].
class MonitorMenu extends StatelessWidget {
  const MonitorMenu({super.key, required this.displays, required this.map, required this.onChosen});

  final List<DeckDisplay> displays;
  final MonitorMap map;
  final ValueChanged<DeckDisplay> onChosen;

  @override
  Widget build(BuildContext context) => Stack(children: [
        for (final (i, d) in displays.indexed)
          Positioned.fromRect(
            rect: map.tiles[i],
            child: _Monitor(
              key: ValueKey(d.id),
              name: d.name,
              // Concentric with the panel where there is room for it.
              radius: math.min(DeckGrid.radius - PopPanel.padding, map.tiles[i].shortestSide / 4),
              onTap: () => onChosen(d),
            ),
          ),
      ]);
}

class _Monitor extends StatefulWidget {
  const _Monitor({super.key, required this.name, required this.radius, required this.onTap});

  final String name;
  final double radius;
  final VoidCallback onTap;

  @override
  State<_Monitor> createState() => _MonitorState();
}

class _MonitorState extends State<_Monitor> {
  var _down = false;

  void _press(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context);
    return Semantics(
      button: true,
      label: Copy.openOn(widget.name),
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: DeckMotion.pressIn,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: _down ? Color.lerp(c.raised, c.muted, .35) : c.raised,
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: Text(
              widget.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: deckText(size: 13, color: c.ink),
            ),
          ),
        ),
      ),
    );
  }
}
