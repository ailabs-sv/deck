import 'dart:async';
import 'dart:ui' as ui;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'deck_screen.dart';
import 'theme_choice.dart';

class DeckApp extends StatefulWidget {
  const DeckApp({super.key, required this.controller, required this.theme, this.onStripLongPress});

  final DeckController controller;
  final ThemeChoice theme;
  final void Function(BuildContext context)? onStripLongPress;

  @override
  State<DeckApp> createState() => _DeckAppState();
}

class _DeckAppState extends State<DeckApp> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _screen = GlobalKey();
  late final _fade = AnimationController(
    vsync: this,
    duration: DeckMotion.fade,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener((status) {
      if (status.isCompleted) _dropOld();
    });

  late final _fadeOut = _fade.drive(Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.ease)));

  /// The screen in the old colours. Fading a picture out costs far less than
  /// building the whole page again for every step between two themes.
  ui.Image? _old;
  late Brightness _brightness = _current;
  late DeckAccent _accent = widget.controller.layout.accent;

  Brightness get _current => switch (widget.theme.value) {
        ThemeMode.light => Brightness.light,
        ThemeMode.dark => Brightness.dark,
        ThemeMode.system => WidgetsBinding.instance.platformDispatcher.platformBrightness,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.theme.addListener(_changed);
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.theme.removeListener(_changed);
    widget.controller.removeListener(_changed);
    _fade.dispose();
    _old?.dispose();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _changed();

  void _changed() {
    final accent = widget.controller.layout.accent;
    if (_current == _brightness && accent == _accent) return;
    final screen = _screen.currentContext?.findRenderObject();
    ui.Image? old;
    if (screen is RenderRepaintBoundary) {
      try {
        old = screen.toImageSync(pixelRatio: View.of(context).devicePixelRatio);
      } catch (e) {
        debugPrint('no cross-fade: $e');
      }
    }
    setState(() {
      _old?.dispose();
      _old = old;
      _brightness = _current;
      _accent = accent;
    });
    if (old != null) unawaited(_fade.forward(from: 0));
  }

  void _dropOld() => setState(() {
        _old?.dispose();
        _old = null;
      });

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Deck',
        debugShowCheckedModeBanner: false,
        theme: DeckColors.theme(_brightness, _accent),
        themeAnimationStyle: AnimationStyle.noAnimation,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(key: _screen, child: child),
            if (_old case final old?)
              IgnorePointer(
                child: RawImage(
                  image: old,
                  fit: BoxFit.fill,
                  opacity: _fadeOut,
                ),
              ),
          ],
        ),
        home: KeepAwake(
          controller: widget.controller,
          child: DeckScreen(
            controller: widget.controller,
            onTheme: widget.theme.choose,
            onStripLongPress: widget.onStripLongPress,
          ),
        ),
      );
}

/// Keeps the screen on while connected and in the foreground.
class KeepAwake extends StatefulWidget {
  const KeepAwake({super.key, required this.controller, required this.child});

  final DeckController controller;
  final Widget child;

  @override
  State<KeepAwake> createState() => _KeepAwakeState();
}

class _KeepAwakeState extends State<KeepAwake> {
  late final AppLifecycleListener _lifecycle;
  var _foreground = true;
  var _awake = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: () => _setForeground(true), onHide: () => _setForeground(false));
    widget.controller.addListener(_update);
    _update();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    _lifecycle.dispose();
    super.dispose();
  }

  void _setForeground(bool value) {
    _foreground = value;
    _update();
  }

  Future<void> _update() async {
    final awake = _foreground && widget.controller.status == LinkStatus.connected;
    if (awake == _awake) return;
    _awake = awake;
    try {
      await WakelockPlus.toggle(enable: awake);
    } catch (e) {
      debugPrint('wakelock failed: $e'); // The deck still works without it.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
