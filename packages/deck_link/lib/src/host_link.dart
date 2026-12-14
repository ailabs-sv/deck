import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';

import 'base_link.dart';
import 'channel.dart';
import 'framing.dart';
import 'radio.dart';

/// The first phone to subscribe keeps the link. Any other is told it is busy,
/// disconnects and retries, so it takes over once the first one is gone.
class HostLink extends BaseLink {
  HostLink(this._radio);

  final HostRadio _radio;
  final _subs = <StreamSubscription<void>>[];
  Timer? _poll;
  String? _phone;
  var _checking = false;

  @override
  Future<void> start() async {
    if (_poll != null || disposed) return;
    _subs.addAll([
      _radio.subscriptions.listen((e) => e.subscribed ? _join(e.phone) : _leave(e.phone)),
      _radio.frames.listen((e) => _receive(e.phone, e.frame)),
    ]);
    // The Mac reports no changes of permission or power.
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
    await _check();
  }

  @override
  Future<void> dispose() async {
    final started = _poll != null;
    _poll?.cancel();
    await super.dispose();
    for (final s in _subs) {
      await s.cancel();
    }
    if (started) await _radio.stop();
  }

  Future<void> _check() async {
    if (_checking || disposed) return;
    _checking = true;
    try {
      final state = await _radio.state();
      final problem = BaseLink.problem(state);
      if (problem != null) {
        channel?.close();
        report(problem);
      } else if (state == RadioState.on) {
        if (channel == null) report(LinkStatus.searching);
        await _radio.serve();
      } else {
        // Only for a moment after launch. Be on air as soon as it is over.
        Timer(const Duration(milliseconds: 100), _check);
      }
    } catch (e) {
      debugPrint('advertising failed, trying again: $e');
    } finally {
      _checking = false;
    }
  }

  void _join(String phone) {
    if (_phone != null && _phone != phone) return;
    channel?.close(); // The same phone again is a new session.
    _phone = phone;
    final c = channel = LinkChannel(
      write: (frame) => _radio.notify(phone, frame),
      onMessage: deliver,
      onClosed: () {
        channel = null;
        _phone = null;
        report(LinkStatus.searching);
      },
    );
    unawaited(_radio.frameSize(phone).then((n) => c.frameSize = n, onError: (Object e) => debugPrint('$e')));
    report(LinkStatus.connected);
  }

  void _leave(String phone) {
    if (phone == _phone) channel?.close();
  }

  void _receive(String phone, Uint8List frame) {
    if (phone == _phone) {
      channel?.receive(frame);
    } else if (Control.of(frame) == Control.ping) {
      unawaited(_radio.notify(phone, Control.busy.frame).catchError((Object e) => debugPrint('$e')));
    }
  }
}
