import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';

/// Every sentence on the phone.
abstract final class Copy {
  static const connecting = 'Connecting';
  static const reconnecting = 'Reconnecting';
  static const searching = 'Searching';
  static const firstRun = 'Open Deck on your Mac and your buttons will appear here.';
  static const noPages = 'Add your first page in Deck on your Mac.';
  static const emptyPage = 'Add buttons to this page in Deck on your Mac.';

  static const accent = 'Accent colour';
  static const close = 'Close';
  static String openOn(String monitor) => 'Open on $monitor';
  static String openWhere(String app) => 'Open $app on';

  /// What only the user can fix, or null.
  static String? toDo(LinkStatus status) => switch (status) {
        LinkStatus.bluetoothOff => 'Turn on Bluetooth',
        LinkStatus.unauthorized => defaultTargetPlatform == TargetPlatform.android
            ? 'Allow Nearby devices for Deck in Settings'
            : 'Allow Bluetooth for Deck in Settings',
        LinkStatus.unsupported => 'This phone has no Bluetooth Low Energy',
        LinkStatus.searching || LinkStatus.connecting || LinkStatus.connected => null,
      };

  /// [label] stands in for the button's name, [message] goes in the strip.
  static ({String label, String message}) failure(PressStatus status) => switch (status) {
        PressStatus.needsPermission => (
            label: 'Not allowed',
            message: 'Allow Deck in Accessibility',
          ),
        PressStatus.appNotFound => (label: 'Not found', message: 'That app is no longer on your Mac'),
        PressStatus.timeout => (label: 'No answer', message: 'Your Mac did not answer, try again'),
        PressStatus.offline => (label: 'Not sent', message: 'The connection dropped, try again'),
        PressStatus.unknownKey => (label: 'Removed', message: 'That button was removed on your Mac'),
        PressStatus.cannotMove => (label: "Can't move", message: "That window can't move to another monitor"),
        PressStatus.failed || PressStatus.ok => (label: 'Failed', message: 'Your Mac could not do that, try again'),
      };
}
