import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:mac_actions/mac_actions.dart';
import 'package:material_ui/material_ui.dart';

import '../shortcuts.dart';
import 'theme.dart';

/// Three ways to choose a shortcut: a preset, recording it, or building it by
/// hand for the ones macOS keeps for itself.
class ShortcutForm extends StatefulWidget {
  const ShortcutForm({super.key, required this.mac, this.current, required this.onPicked});

  final MacActions mac;
  final KeyCombo? current;
  final ValueChanged<KeyCombo> onPicked;

  @override
  State<ShortcutForm> createState() => _ShortcutFormState();
}

class _ShortcutFormState extends State<ShortcutForm> {
  late var _modifiers = widget.current?.modifiers ?? const {KeyModifier.command};
  late String? _key =
      macKeys.entries.where((e) => e.value == widget.current?.keyCode).firstOrNull?.key;
  var _recording = false;
  String? _error;

  @override
  void dispose() {
    if (_recording) unawaited(widget.mac.cancelRecording());
    super.dispose();
  }

  Future<void> _record() async {
    setState(() {
      _recording = true;
      _error = null;
    });
    KeyCombo? combo;
    try {
      combo = await widget.mac.recordCombo();
    } catch (e) {
      debugPrint('recording failed: $e');
      _error = 'Recording did not work. Build the shortcut by hand instead.';
    }
    if (!mounted) return;
    setState(() => _recording = false);
    if (combo != null) widget.onPicked(combo);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final built = _key == null ? null : KeyCombo(keyCode: macKeys[_key]!, keyLabel: _key!, modifiers: _modifiers);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final p in shortcutPresets)
          FilledButton.icon(
            onPressed: p.combo == widget.current ? null : () => widget.onPicked(p.combo),
            style: const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10))),
            icon: Icon(glyphIcon(p.glyph), size: 15),
            label: Text(p.label),
          ),
      ]),
      const SizedBox(height: 20),
      Text('Record', style: theme.textTheme.titleSmall),
      const SizedBox(height: 6),
      if (_recording)
        Semantics(
          liveRegion: true,
          child: Row(children: [
            const Expanded(child: Text('Press the shortcut now, or Escape to cancel.')),
            const SizedBox(width: 8),
            TextButton(onPressed: widget.mac.cancelRecording, child: const Text('Cancel')),
          ]),
        )
      else
        FilledButton.icon(
          onPressed: _record,
          icon: const Icon(LucideIcons300.circleDot),
          label: const Text('Record a shortcut'),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_error!, style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurface)),
        ),
      const SizedBox(height: 20),
      Text('Build by hand', style: theme.textTheme.titleSmall),
      const SizedBox(height: 2),
      Text('For shortcuts macOS keeps for itself, such as ⌘Space.', style: theme.textTheme.bodySmall),
      const SizedBox(height: 8),
      Row(spacing: 6, children: [
        for (final (modifier, symbol, name) in const [
          (KeyModifier.control, '⌃', 'Control'),
          (KeyModifier.option, '⌥', 'Option'),
          (KeyModifier.shift, '⇧', 'Shift'),
          (KeyModifier.command, '⌘', 'Command'),
        ])
          Expanded(
            child: Choice(
              on: _modifiers.contains(modifier),
              tooltip: name,
              padding: 0,
              onPressed: () => setState(() => _modifiers =
                  _modifiers.contains(modifier) ? ({..._modifiers}..remove(modifier)) : {..._modifiers, modifier}),
              child: ComboText(symbol, size: 16),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: DropdownMenu<String>(
            initialSelection: _key,
            hintText: 'Key',
            expandedInsets: EdgeInsets.zero,
            menuHeight: 280,
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                  constraints: const BoxConstraints(maxHeight: 32),
                  suffixIconConstraints: const BoxConstraints(maxHeight: 32),
                ),
            enableFilter: true,
            trailingIcon: const Icon(LucideIcons300.chevronDown, size: 16),
            selectedTrailingIcon: const Icon(LucideIcons300.chevronDown, size: 16),
            textStyle: theme.textTheme.bodyMedium,
            requestFocusOnTap: true,
            onSelected: (key) => setState(() => _key = key),
            dropdownMenuEntries: [for (final k in macKeys.keys) DropdownMenuEntry(value: k, label: k)],
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: built == null || _sameKeys(built, widget.current) ? null : () => widget.onPicked(built),
          child: built == null
              ? const Text('Use')
              : Row(children: [
                  const Text('Use '),
                  // Builder: the button's own colour, which is dimmed when it is disabled.
                  Builder(
                    builder: (context) =>
                        ComboText(built.display, size: 13, color: DefaultTextStyle.of(context).style.color),
                  ),
                ]),
        ),
      ]),
    ]);
  }

  /// A recorded combo can carry another label for the same key.
  static bool _sameKeys(KeyCombo a, KeyCombo? b) =>
      b != null && a.keyCode == b.keyCode && setEquals(a.modifiers, b.modifiers);
}
