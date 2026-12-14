import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'copy.dart';
import 'pop_panel.dart';

/// The colours for the dot on the app in use, next to the Mac's status. It
/// stays open after a choice, to see it and perhaps try another.
class AccentPanel extends StatefulWidget {
  const AccentPanel({super.key, required this.anchor, required this.live, required this.controller, required this.area});

  /// Where it was asked for, null while it is closed.
  final ValueNotifier<Rect?> anchor;
  final ValueListenable<bool> live;
  final DeckController controller;
  final Rect area;

  @override
  State<AccentPanel> createState() => _AccentPanelState();
}

class _AccentPanelState extends State<AccentPanel> {
  static const _columns = 4, _cell = 48.0;

  @override
  void initState() {
    super.initState();
    widget.live.addListener(_liveChanged);
  }

  @override
  void didUpdateWidget(AccentPanel old) {
    super.didUpdateWidget(old);
    if (widget.area == old.area) return;
    // The phone was turned: what it pointed at is somewhere else now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _close();
    });
  }

  @override
  void dispose() {
    widget.live.removeListener(_liveChanged);
    super.dispose();
  }

  void _liveChanged() {
    if (!widget.live.value) _close();
  }

  void _close() => widget.anchor.value = null;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.anchor, widget.controller]),
        builder: (context, _) {
          final anchor = widget.anchor.value, current = widget.controller.layout.accent;
          return PopPanel(
            open: anchor != null,
            anchor: anchor ?? Rect.zero,
            area: widget.area,
            size: Size(_columns * _cell, DeckAccent.values.length / _columns * _cell) +
                const Offset(2 * PopPanel.padding, 2 * PopPanel.padding),
            label: Copy.accent,
            onClose: _close,
            child: Wrap(children: [
              for (final a in DeckAccent.values)
                _Choice(a, selected: a == current, onTap: () => widget.controller.setAccent(a)),
            ]),
          );
        },
      );
}

class _Choice extends StatelessWidget {
  const _Choice(this.accent, {required this.selected, required this.onTap});

  final DeckAccent accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = DeckColors.of(context).ink;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      label: '${accent.name[0].toUpperCase()}${accent.name.substring(1)}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: _AccentPanelState._cell,
          child: Center(
            child: AnimatedContainer(
              duration: DeckMotion.fade,
              width: 34,
              height: 34,
              padding: const EdgeInsets.all(4), // And 2 of border.
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ink.withValues(alpha: selected ? 1 : 0), width: 2),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DeckColors.shade(accent, Theme.of(context).brightness),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
