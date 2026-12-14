import 'dart:math' as math;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../deck_config.dart';
import '../deck_editor.dart';

/// What is being dragged: a button, to swap it, or a whole block, to move it.
sealed class DeckDrag {
  const DeckDrag();
}

class ButtonDrag extends DeckDrag {
  const ButtonDrag(this.buttonId);
  final int buttonId;
}

class BlockDrag extends DeckDrag {
  const BlockDrag(this.blockId);
  final int blockId;
}

/// The page as the phone draws it, at any scale, and editable: click to select,
/// drag to move. A single Tab stop: arrow keys move the selection, Option and
/// arrows the button.
class DeckPreview extends StatefulWidget {
  const DeckPreview({
    super.key,
    required this.editor,
    required this.page,
    required this.sideways,
    required this.selected,
    required this.onSelect,
    required this.focusNode,
  });

  final DeckEditor editor;
  final ConfigPage page;
  final bool sideways;
  final Spot? selected;
  final ValueChanged<Spot> onSelect;
  final FocusNode focusNode;

  /// The page on a Xiaomi 13, without the strip next to the camera.
  static const upright = Size(377, 815), onItsSide = Size(821, 377);

  @override
  State<DeckPreview> createState() => _DeckPreviewState();
}

class _DeckPreviewState extends State<DeckPreview> {
  DeckEditor get _editor => widget.editor;
  List<ConfigBlock> get _blocks => widget.page.blocks;

  int? _hoveredBlock;

  /// Where a drag would land right now.
  Spot? _overSpot;
  int? _overBlock;

  Arrangement get _at => DeckGrid.arrange(
        [for (final b in _blocks) b.shape],
        widget.sideways ? DeckPreview.onItsSide : DeckPreview.upright,
      );

  DeckPage get _shown => _editor.preview.pages[_editor.config.pages.indexWhere((p) => p.id == widget.page.id)];

  /// Every spot that can be selected, with its place.
  List<({Spot spot, Rect rect})> get _places {
    final at = _at;
    return [
      for (final (b, block) in _shown.blocks.indexed)
        for (final p in block.place(at.keys[b])) (spot: (block: block.id, index: p.index), rect: p.rect),
    ];
  }

  void _moveButton(int id, Spot to) {
    _editor.edit(_editor.config.moveButton(id, to));
    widget.onSelect(to);
  }

  DeckConfig? _moved(int blockId, int ontoBlock) =>
      _editor.config.moveBlock(blockId, _blocks.indexWhere((b) => b.id == ontoBlock));

  bool _accepts(DeckDrag drag, Spot spot) => switch (drag) {
        ButtonDrag(:final buttonId) => _editor.config.spotOf(buttonId) != spot,
        BlockDrag(:final blockId) => blockId != spot.block && _moved(blockId, spot.block) != null,
      };

  void _drop(DeckDrag drag, Spot spot) {
    switch (drag) {
      case ButtonDrag(:final buttonId):
        _moveButton(buttonId, spot);
      case BlockDrag(:final blockId):
        _editor.edit(_moved(blockId, spot.block)!);
        widget.onSelect((block: blockId, index: 0));
    }
    _hover(null, null);
  }

  void _hover(Spot? spot, int? block) => setState(() {
        _overSpot = spot;
        _overBlock = block;
      });

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final selected = widget.selected;
    if (event is KeyUpEvent || selected == null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isMetaPressed || keys.isControlPressed) return KeyEventResult.ignored;
    final button = _editor.config.buttonAt(selected);
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight => const Offset(1, 0),
      LogicalKeyboardKey.arrowUp => const Offset(0, -1),
      LogicalKeyboardKey.arrowDown => const Offset(0, 1),
      _ => null,
    };
    if (direction != null) {
      final next = _neighbour(selected, direction);
      if (next == null) return KeyEventResult.handled;
      if (!keys.isAltPressed) {
        widget.onSelect(next);
      } else if (button != null) {
        _moveButton(button.id, next);
      }
      return KeyEventResult.handled;
    }
    if (button != null &&
        (event.logicalKey == LogicalKeyboardKey.backspace || event.logicalKey == LogicalKeyboardKey.delete)) {
      _editor.edit(_editor.config.removeButton(button.id));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The closest spot that way, preferring the ones straight ahead.
  Spot? _neighbour(Spot from, Offset direction) {
    final places = _places;
    final start = places.firstWhere((p) => p.spot == from).rect;
    Spot? best;
    var bestDistance = double.infinity;
    for (final (:spot, :rect) in places) {
        final away = rect.center - start.center;
        final ahead = away.dx * direction.dx + away.dy * direction.dy;
        // Past our own edge, or it is not really in that direction.
        final clear = switch (direction) {
          Offset(dx: > 0) => rect.left >= start.right - 1,
          Offset(dx: < 0) => rect.right <= start.left + 1,
          Offset(dy: > 0) => rect.top >= start.bottom - 1,
          _ => rect.bottom <= start.top + 1,
        };
        if (spot == from || !clear) continue;
        final aside = direction.dx == 0 ? away.dx.abs() : away.dy.abs();
        final distance = ahead + aside * 3;
        if (distance < bestDistance) {
          best = spot;
          bestDistance = distance;
        }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final area = widget.sideways ? DeckPreview.onItsSide : DeckPreview.upright;
    return LayoutBuilder(builder: (context, box) {
      // Never larger than on the phone, where it is sharpest.
      final scale = math.max(.1, math.min(1.0, math.min(box.maxWidth / area.width, box.maxHeight / area.height)));
      return Center(
        child: Focus(
          focusNode: widget.focusNode,
          autofocus: true,
          onKeyEvent: _onKey,
          onFocusChange: (_) => setState(() {}),
          child: SizedBox.fromSize(
            size: area * scale,
            child: FittedBox(child: SizedBox.fromSize(size: area, child: _page(context, scale))),
          ),
        ),
      );
    });
  }

  Widget _page(BuildContext context, double scale) {
    final c = DeckColors.of(context);
    final at = _at;
    final page = _shown;
    final activity = _editor.previewActivity;

    Rect? active, selected;
    for (final (b, block) in page.blocks.indexed) {
      for (final p in block.place(at.keys[b])) {
        if (active == null && p.key != null && activity.active.contains(p.key!.id)) active = p.rect;
        if (widget.selected == (block: block.id, index: p.index)) selected = p.rect;
      }
    }

    return Stack(key: ValueKey((widget.page.id, widget.sideways)), clipBehavior: Clip.none, children: [
      if (page.blocks.isEmpty)
        Positioned.fill(
          child: Center(
            child: Text('Add a block to start this page.', style: deckText(size: 16, color: c.muted)),
          ),
        ),
      for (final (b, block) in page.blocks.indexed)
        _travelling(
          key: ValueKey('block-${block.id}'),
          rect: at.blocks[b],
          child: _tone(
            _overBlock == block.id ? c.raised : c.surface,
            DeckGrid.radius,
          ),
        ),
      _Highlight(rect: active?.deflate(DeckGrid.inset)),
      if (selected != null)
        _travelling(
          key: const ValueKey('selection'),
          rect: selected.deflate(DeckGrid.inset),
          duration: Duration.zero,
          // A new one for each spot, so that it answers a click at its strongest.
          child: _Selection(key: ValueKey(widget.selected), focused: widget.focusNode.hasPrimaryFocus),
        ),
      for (final (b, block) in page.blocks.indexed)
        for (final p in block.place(at.keys[b]))
          _travelling(
            // Follows its button. An empty spot stays where it is.
            key: ValueKey(p.key == null ? 'empty-${block.id}-${p.index}' : 'button-${p.key!.id}'),
            rect: p.rect,
            child: _spot(p, block, scale, activity),
          ),
      for (final (b, block) in page.blocks.indexed)
        if (page.blocks.length > 1 && (_hoveredBlock == block.id || widget.selected?.block == block.id))
          Positioned(
            key: ValueKey('grip-${block.id}'),
            left: at.blocks[b].center.dx - 32,
            top: at.blocks[b].top - 6,
            width: 64,
            height: 22,
            child: _grip(block, at.blocks[b].size, scale),
          ),
    ]);
  }

  Widget _tone(Color color, double radius) => AnimatedContainer(
        duration: DeckMotion.fade,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
      );

  Widget _travelling({required Key key, required Rect rect, required Widget child, Duration duration = DeckMotion.travel}) =>
      AnimatedPositioned.fromRect(
        key: key,
        rect: rect,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration,
        curve: DeckMotion.ease,
        child: _FadeIn(child: child),
      );

  /// The picture under the pointer is drawn outside the preview, so it has to
  /// be scaled by itself.
  Widget _lifted(Size size, double scale, Widget picture) => Opacity(
        opacity: .92,
        child: SizedBox.fromSize(
          size: size * scale,
          child: FittedBox(
            child: SizedBox.fromSize(size: size, child: Material(type: MaterialType.transparency, child: picture)),
          ),
        ),
      );

  Widget _face(DeckKey key, BlockSize size, DeckBlock block, DeckActivity activity) {
    Widget face([DeckReading? reading]) => KeyFace(
          deckKey: key,
          size: size,
          icon: key.iconHash == null ? null : _editor.icons.byHash(key.iconHash!),
          running: activity.running.contains(key.id),
          active: activity.active.contains(key.id),
          besideApps: block.hasApps,
          reading: reading,
        );
    return key.widget == null ? face() : _Live(values: _editor.readings.values, id: key.id, builder: face);
  }

  Widget _spot(PlacedKey place, DeckBlock block, double scale, DeckActivity activity) {
    final Spot spot = (block: block.id, index: place.index);
    final key = place.key, size = place.rect.size;
    final c = DeckColors.of(context);
    final missing = switch (_editor.config.buttonAt(spot)?.action) {
      OpenApp(:final bundleId) => _editor.icons.isMissing(bundleId),
      _ => false,
    };
    void select() {
      widget.focusNode.requestFocus();
      widget.onSelect(spot);
    }

    final plus = Center(child: Icon(LucideIcons300.plus, size: 20, color: c.muted));
    final Widget content;
    if (key == null) {
      content = plus;
    } else {
      final face = Opacity(opacity: missing ? DeckMotion.offlineOpacity : 1, child: _face(key, place.size, block, activity));
      content = Draggable<DeckDrag>(
        data: ButtonDrag(key.id),
        dragAnchorStrategy: (_, context, position) =>
            (context.findRenderObject()! as RenderBox).globalToLocal(position) * scale,
        feedback: _lifted(size, scale, Stack(fit: StackFit.expand, children: [
          Padding(
            padding: const EdgeInsets.all(DeckGrid.inset),
            child: _tone(c.raised, DeckGrid.radius - DeckGrid.inset),
          ),
          face,
        ])),
        childWhenDragging: plus,
        onDragEnd: (_) => _hover(null, null),
        child: ColoredBox(color: Colors.transparent, child: face),
      );
    }
    final lit = _overSpot == spot;
    return DragTarget<DeckDrag>(
      onWillAcceptWithDetails: (d) {
        final ok = _accepts(d.data, spot);
        _hover(ok && d.data is ButtonDrag ? spot : null, ok && d.data is BlockDrag ? spot.block : null);
        return ok;
      },
      onLeave: (_) => _hover(null, null),
      onAcceptWithDetails: (d) => _drop(d.data, spot),
      builder: (context, _, _) => Semantics(
        button: true,
        selected: widget.selected == spot,
        label: key == null ? 'Empty spot' : '${key.label}${missing ? ', not installed' : ''}',
        onTap: select,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hoveredBlock = spot.block),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: select,
            child: Stack(fit: StackFit.expand, children: [
              Padding(
                padding: const EdgeInsets.all(DeckGrid.inset),
                child: _tone(lit ? c.raised : c.raised.withValues(alpha: 0), DeckGrid.radius - DeckGrid.inset),
              ),
              content,
            ]),
          ),
        ),
      ),
    );
  }

  Widget _grip(DeckBlock block, Size size, double scale) {
    final c = DeckColors.of(context);
    final bar = Center(
      child: Container(
        width: 30,
        height: 5,
        decoration: BoxDecoration(color: c.muted, borderRadius: BorderRadius.circular(3)),
      ),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Tooltip(
        message: 'Drag to move the block',
        child: Draggable<DeckDrag>(
          data: BlockDrag(block.id),
          // Held by its bar, which is at the middle of the top edge.
          dragAnchorStrategy: (_, _, _) => Offset(size.width / 2, 5) * scale,
          feedback: _lifted(size, scale, _blockPicture(block, size)),
          onDragEnd: (_) => _hover(null, null),
          child: ColoredBox(color: Colors.transparent, child: bar),
        ),
      ),
    );
  }

  Widget _blockPicture(DeckBlock block, Size size) {
    return Stack(fit: StackFit.expand, children: [
      _tone(DeckColors.of(context).raised, DeckGrid.radius),
      for (final p in block.place(DeckGrid.spotsIn(block.shape, Offset.zero & size)))
        if (p.key case final key?)
          Positioned.fromRect(rect: p.rect, child: _face(key, p.size, block, DeckActivity.none)),
    ]);
  }
}

/// Draws one widget again when its own reading changes, and nothing else.
class _Live extends StatefulWidget {
  const _Live({required this.values, required this.id, required this.builder});

  final ValueListenable<Map<int, DeckReading>> values;
  final int id;
  final Widget Function(DeckReading? reading) builder;

  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  late DeckReading? _reading = widget.values.value[widget.id];

  @override
  void initState() {
    super.initState();
    widget.values.addListener(_changed);
  }

  @override
  void didUpdateWidget(_Live old) {
    super.didUpdateWidget(old);
    _reading = widget.values.value[widget.id];
  }

  @override
  void dispose() {
    widget.values.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final next = widget.values.value[widget.id];
    if (next != _reading) setState(() => _reading = next);
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: widget.builder(_reading));
}

/// Behind the app in use. Travels to the next one, fades out without one.
class _Highlight extends StatefulWidget {
  const _Highlight({required this.rect});
  final Rect? rect;

  @override
  State<_Highlight> createState() => _HighlightState();
}

class _HighlightState extends State<_Highlight> {
  late Rect? _last = widget.rect;

  @override
  void didUpdateWidget(_Highlight old) {
    super.didUpdateWidget(old);
    _last = widget.rect ?? _last;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedPositioned.fromRect(
      rect: _last ?? Rect.zero,
      duration: still ? Duration.zero : DeckMotion.highlight,
      curve: DeckMotion.spring,
      child: AnimatedOpacity(
        opacity: widget.rect == null ? 0 : 1,
        duration: DeckMotion.fade,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: DeckColors.of(context).raised,
            borderRadius: BorderRadius.circular(DeckGrid.radius - DeckGrid.inset),
          ),
        ),
      ),
    );
  }
}

/// Behind the spot being edited: a tone that comes and goes, over the
/// highlight if that is there too. At rest, and at its strongest, while another
/// app is in front or without animations.
class _Selection extends StatefulWidget {
  const _Selection({super.key, required this.focused});

  /// Whether the arrow keys move it. Fainter otherwise, as while typing in the
  /// inspector.
  final bool focused;

  @override
  State<_Selection> createState() => _SelectionState();
}

class _SelectionState extends State<_Selection> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: DeckMotion.selection, value: 1);
  late final _opacity =
      _pulse.drive(CurveTween(curve: Curves.easeInOut)).drive(Tween(begin: DeckMotion.selectionLow, end: 1.0));
  late final AppLifecycleListener _app;

  @override
  void initState() {
    super.initState();
    _app = AppLifecycleListener(onStateChange: (_) => _update());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void dispose() {
    _app.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _update() {
    final state = WidgetsBinding.instance.lifecycleState;
    final inFront = state == null || state == AppLifecycleState.resumed;
    if (!inFront || MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: FadeTransition(
          opacity: _opacity,
          child: AnimatedContainer(
            duration: DeckMotion.fade,
            decoration: BoxDecoration(
              color: DeckColors.of(context).ink.withValues(alpha: widget.focused ? .16 : .11),
              borderRadius: BorderRadius.circular(DeckGrid.radius - DeckGrid.inset),
            ),
          ),
        ),
      );
}

class _FadeIn extends StatelessWidget {
  const _FadeIn({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: DeckMotion.fade,
        builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
        child: child,
      );
}
