import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Whether a phone is connected and, if not, what to do about it.
class LinkStatusView extends StatelessWidget {
  const LinkStatusView({super.key, required this.status, required this.openSettings});

  final ValueListenable<LinkStatus> status;

  /// Opens a System Settings page by its URL.
  final ValueChanged<String> openSettings;

  static const _bluetooth = 'x-apple.systempreferences:com.apple.BluetoothSettings';
  static const _privacy = 'x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth';

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: status,
        builder: (context, status, _) {
          final text = Theme.of(context).textTheme;
          final c = DeckColors.of(context);
          final (title, hint, settings) = switch (status) {
            LinkStatus.connected => ('Phone connected', null, null),
            LinkStatus.connecting => ('Connecting to phone', null, null),
            LinkStatus.searching => ('Waiting for a phone', 'Open Deck on your phone, near this Mac.', null),
            LinkStatus.bluetoothOff => ('Bluetooth is off', 'Turn it on to connect your phone.', _bluetooth),
            LinkStatus.unauthorized => ('Bluetooth is not allowed', 'Allow Deck to use it in System Settings.', _privacy),
            LinkStatus.unsupported => ('This Mac can’t connect', 'It has no Bluetooth Low Energy.', null),
          };
          final on = status == LinkStatus.connected;
          return Semantics(
            container: true,
            liveRegion: true,
            child: Row(children: [
              // Solid when connected, a ring when not, as on the phone.
              AnimatedContainer(
                duration: DeckMotion.fade,
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? c.connected : c.connected.withValues(alpha: 0),
                  border: Border.all(color: on ? c.connected : c.muted, width: 1.5),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
                    if (hint != null) Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall),
                  ],
                ),
              ),
              if (settings != null) TextButton(onPressed: () => openSettings(settings), child: const Text('Open settings')),
            ]),
          );
        },
      );
}

/// A message across the top of the editor that needs attention.
class Notice extends StatelessWidget {
  const Notice({super.key, required this.title, required this.text, required this.button, required this.onPressed});

  final String title, text, button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: DeckGrid.gap),
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(DeckGrid.radius),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: theme.textTheme.labelLarge),
              Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
            ]),
          ),
          const SizedBox(width: 16),
          FilledButton(onPressed: onPressed, child: Text(button)),
        ]),
      ),
    );
  }
}
