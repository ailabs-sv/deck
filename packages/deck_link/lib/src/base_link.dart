import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';

import 'channel.dart';
import 'radio.dart';

/// What both ends share: reporting, and sending over the current channel.
abstract class BaseLink implements DeckLink {
  final _status = ValueNotifier(LinkStatus.searching);
  final _messages = StreamController<DeckMessage>.broadcast();

  @protected
  LinkChannel? channel;
  @protected
  bool disposed = false;

  @override
  ValueListenable<LinkStatus> get status => _status;
  @override
  Stream<DeckMessage> get messages => _messages.stream;

  @override
  Future<void> send(DeckMessage message) async {
    final c = channel;
    if (c == null) throw StateError('not connected');
    await c.send(message);
  }

  @override
  @mustCallSuper
  Future<void> dispose() async {
    disposed = true;
    channel?.close();
    _status.dispose();
    await _messages.close();
  }

  @protected
  void report(LinkStatus s) {
    if (!disposed) _status.value = s;
  }

  @protected
  void deliver(DeckMessage m) {
    if (!disposed) _messages.add(m);
  }

  /// The status for a radio that cannot be used, or null.
  @protected
  static LinkStatus? problem(RadioState s) => switch (s) {
    RadioState.off => LinkStatus.bluetoothOff,
    RadioState.unauthorized => LinkStatus.unauthorized,
    RadioState.unsupported => LinkStatus.unsupported,
    RadioState.on || RadioState.unknown => null,
  };
}
