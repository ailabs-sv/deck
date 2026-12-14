import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Darkens the screen after a while without a touch, to protect the OLED. The
/// touch that wakes it also reaches what is under it.
class IdleVeil extends StatefulWidget {
  const IdleVeil({super.key, required this.status, required this.child});

  final ValueListenable<LinkStatus> status;
  final Widget child;

  @override
  State<IdleVeil> createState() => _IdleVeilState();
}

class _IdleVeilState extends State<IdleVeil> with SingleTickerProviderStateMixin {
  late final _veil = AnimationController(
    vsync: this,
    duration: DeckMotion.idleFade,
    reverseDuration: DeckMotion.wake,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _opacity = _veil.drive(Tween(begin: 0.0, end: DeckMotion.idleVeil));
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.status.addListener(_wait);
    _wait();
  }

  @override
  void dispose() {
    widget.status.removeListener(_wait);
    _timer?.cancel();
    _veil.dispose();
    super.dispose();
  }

  void _wait() {
    _timer?.cancel();
    if (widget.status.value == LinkStatus.connected) _timer = Timer(DeckMotion.idleAfter, _veil.forward);
  }

  void _touched(PointerDownEvent _) {
    unawaited(_veil.reverse());
    _wait();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _touched,
        child: Stack(fit: StackFit.expand, children: [
          widget.child,
          IgnorePointer(child: FadeTransition(opacity: _opacity, child: const ColoredBox(color: Color(0xFF000000)))),
        ]),
      );
}
