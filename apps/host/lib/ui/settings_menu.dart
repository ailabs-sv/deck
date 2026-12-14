import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../deck_editor.dart';
import '../settings.dart';

/// The few things that are about Deck as a whole.
class SettingsMenu extends StatefulWidget {
  const SettingsMenu({super.key, required this.editor, required this.settings});

  final DeckEditor editor;
  final Settings settings;

  @override
  State<SettingsMenu> createState() => _SettingsMenuState();
}

class _SettingsMenuState extends State<SettingsMenu> {
  /// Null while unknown. It can change in System Settings at any time, so it
  /// is asked each time the menu opens.
  bool? _atLogin;
  var _refused = false;

  Future<void> _loginItem(Future<bool> Function() ask, {bool? wanted}) async {
    bool? now;
    try {
      now = await ask();
    } catch (e) {
      debugPrint('login item unknown: $e');
      if (wanted != null) now = _atLogin;
    }
    if (!mounted) return;
    setState(() {
      _atLogin = now;
      _refused = wanted != null && now != wanted;
    });
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor, text = Theme.of(context).textTheme;
    final atLogin = _atLogin;
    return MenuAnchor(
      onOpen: () => _loginItem(editor.mac.opensAtLogin),
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text('Accent', style: text.titleSmall),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Row(children: [
            for (final accent in DeckAccent.values)
              _AccentDot(
                accent: accent,
                // Not from the theme, which is still fading to it.
                current: editor.config.accent == accent,
                onPressed: () => editor.setAccent(accent),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        MergeSemantics(
          child: Semantics(
            checked: atLogin ?? false,
            child: MenuItemButton(
              closeOnActivate: false,
              onPressed: atLogin == null
                  ? null
                  : () => _loginItem(() => editor.mac.setOpensAtLogin(!atLogin), wanted: !atLogin),
              leadingIcon: Icon(atLogin == true ? LucideIcons300.squareCheck : LucideIcons300.square, size: 17),
              child: const Text('Open at login'),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: widget.settings.live,
          builder: (context, on, _) => MergeSemantics(
            child: Semantics(
              checked: on,
              child: MenuItemButton(
                closeOnActivate: false,
                onPressed: () => widget.settings.setLive(!on),
                leadingIcon: Icon(on ? LucideIcons300.squareCheck : LucideIcons300.square, size: 17),
                child: const Text('Meeting and media page'),
              ),
            ),
          ),
        ),
        if (_refused)
          Container(
            width: 250,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: Semantics(
              liveRegion: true,
              child: Text('macOS did not allow it. Look under Login Items in System Settings.', style: text.bodySmall),
            ),
          ),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: 'Settings',
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(LucideIcons300.settings),
      ),
    );
  }
}

class _AccentDot extends StatelessWidget {
  const _AccentDot({required this.accent, required this.current, required this.onPressed});

  final DeckAccent accent;
  final bool current;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context);
    final name = accent.name[0].toUpperCase() + accent.name.substring(1);
    return MergeSemantics(
      child: Semantics(
        selected: current,
        inMutuallyExclusiveGroup: true,
        child: IconButton(
          tooltip: name,
          onPressed: onPressed,
          icon: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DeckColors.shade(accent, Theme.of(context).brightness),
            ),
            child: current ? Icon(LucideIcons300.check, size: 13, color: c.surface) : null,
          ),
        ),
      ),
    );
  }
}
