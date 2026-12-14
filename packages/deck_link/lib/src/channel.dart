import 'dart:async';
import 'dart:math';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';

import 'framing.dart';

/// One connection between a phone and a Mac: framing, send queue and
/// heartbeat. Ends once, through [close], and is then thrown away.
class LinkChannel {
  LinkChannel({required this.write, required this.onMessage, required this.onClosed, this.onAccepted})
    : _pings = onAccepted != null {
    if (_pings) _queueControl(Control.ping);
    _beat = Timer.periodic(const Duration(seconds: 1), _onBeat);
  }

  /// A peer that says nothing for this many seconds is gone. Counted in timer
  /// ticks, so time during which this app was suspended does not count.
  static const deadAfter = 5;
  static const _pingEvery = 2;

  /// Bulk frames that may be under way unconfirmed. macOS accepts some twenty
  /// frames ahead of the radio, and a press answer has to wait behind those.
  static const bulkWindow = 6;
  static const _receiptEvery = 2;

  /// Completes when the platform accepted the frame.
  final Future<void> Function(Uint8List frame) write;
  final void Function(DeckMessage) onMessage;
  final void Function() onClosed;

  /// Phone side only: the Mac answered the first ping. Having this makes the
  /// channel the one that pings.
  void Function()? onAccepted;

  /// Largest frame the connection carries right now.
  int frameSize = minFrameBytes;

  final _outbox = Outbox();
  final _inbox = Reassembler();
  final _controls = <Control>{};
  late final Timer _beat;
  final bool _pings;
  var _beats = 0;
  var _silence = 0;
  var _unconfirmed = 0;
  var _bulkReceived = 0;
  var _receiptSeen = false;
  var _sending = false;
  var _closed = false;

  Future<void> send(DeckMessage message) async {
    if (_closed) throw StateError('not connected');
    final done = _outbox.add(message.encode(), bulk: message.isBulk);
    unawaited(_pump());
    await done;
  }

  void receive(Uint8List frame) {
    if (_closed) return;
    _silence = 0;
    final confirmed = receiptIn(frame);
    if (confirmed != null) {
      _receiptSeen = true;
      _unconfirmed = max(0, _unconfirmed - confirmed);
      unawaited(_pump());
      return;
    }
    if (isBulkFrame(frame) && ++_bulkReceived >= _receiptEvery) unawaited(_pump());
    switch (Control.of(frame)) {
      case Control.ping:
        _queueControl(Control.pong);
      case Control.pong:
        final accepted = onAccepted;
        onAccepted = null;
        accepted?.call();
      case Control.busy:
        close();
      case null:
        final bytes = _inbox.add(frame);
        if (bytes == null) return;
        final DeckMessage message;
        try {
          message = DeckMessage.decode(bytes);
        } catch (e) {
          debugPrint('dropped a malformed message: $e');
          return;
        }
        onMessage(message);
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _beat.cancel();
    onClosed();
    _outbox.fail(StateError('link dropped'));
  }

  void _onBeat(Timer _) {
    if (++_silence >= deadAfter) {
      close();
    } else if (_pings && ++_beats % _pingEvery == 0) {
      _queueControl(Control.ping);
    }
    // Should a frame or receipt ever get lost, do not wait for it forever.
    if (!_receiptSeen && _unconfirmed > 0) {
      _unconfirmed = 0;
      unawaited(_pump());
    }
    _receiptSeen = false;
  }

  void _queueControl(Control c) {
    _controls.add(c);
    unawaited(_pump());
  }

  /// One frame at a time: what the platform already holds cannot be overtaken.
  Future<void> _pump() async {
    if (_sending) return;
    _sending = true;
    try {
      while (!_closed) {
        if (_controls.isNotEmpty) {
          final c = _controls.first;
          _controls.remove(c);
          await write(c.frame);
          continue;
        }
        if (_bulkReceived >= _receiptEvery) {
          final count = min(_bulkReceived, 255);
          _bulkReceived -= count;
          await write(receiptFrame(count));
          continue;
        }
        final frame = _outbox.next(frameSize, allowBulk: _unconfirmed < bulkWindow);
        if (frame == null) return;
        if (isBulkFrame(frame.bytes)) _unconfirmed++;
        await write(frame.bytes);
        if (!_closed) frame.sent();
      }
    } catch (e) {
      debugPrint('link write failed: $e');
      close();
    } finally {
      _sending = false;
    }
  }
}
