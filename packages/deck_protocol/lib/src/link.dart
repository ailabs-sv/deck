import 'package:flutter/foundation.dart';

import 'messages.dart';

enum LinkStatus {
  /// Permission missing. The user has to act.
  unauthorized,

  /// Bluetooth is switched off. The user has to act.
  bluetoothOff,

  /// This hardware or OS cannot do it.
  unsupported,

  /// Phone: scanning. Mac: advertising, nobody connected.
  searching,
  connecting,

  /// Messages can flow in both directions.
  connected,
}

/// One end of the Bluetooth link. Delivers whole messages, in order, and
/// recovers from drops by itself: after [start], status goes back to
/// [LinkStatus.searching] and then [LinkStatus.connected] without a new call.
abstract interface class DeckLink {
  ValueListenable<LinkStatus> get status;

  /// Broadcast. Malformed input is dropped inside the link, never thrown here.
  Stream<DeckMessage> get messages;

  Future<void> start();

  /// Completes when the platform accepted the last frame. Throws [StateError]
  /// when not connected, or if the link drops before that. A bulk message in
  /// flight must not hold up a non-bulk one.
  Future<void> send(DeckMessage message);

  Future<void> dispose();
}
