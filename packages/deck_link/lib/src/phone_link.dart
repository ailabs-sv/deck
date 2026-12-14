import 'dart:async';
import 'dart:math';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';

import 'base_link.dart';
import 'channel.dart';
import 'radio.dart';

class PhoneLink extends BaseLink {
  PhoneLink(this._radio);

  final PhoneRadio _radio;
  StreamSubscription<void>? _changes;

  /// Ends the current wait or scan early. Renewed before each look at the
  /// radio, so a change that comes right after that look is not missed.
  var _wake = Completer<void>();
  var _started = false;

  @override
  Future<void> start() async {
    if (_started || disposed) return;
    _started = true;
    _changes = _radio.stateChanges.listen((_) => _interrupt());
    unawaited(_run());
  }

  @override
  Future<void> dispose() async {
    await super.dispose();
    _interrupt();
    await _changes?.cancel();
  }

  Future<void> _run() async {
    try {
      await _radio.requestPermission();
    } catch (e) {
      debugPrint('no Bluetooth permission: $e'); // state() reports it.
    }
    var failures = 0;
    var fastScan = true;
    while (!disposed) {
      _wake = Completer();
      try {
        final state = await _radio.state();
        if (state != RadioState.on) {
          final problem = BaseLink.problem(state);
          if (problem != null) report(problem);
          await _wait(const Duration(seconds: 2));
          continue;
        }
        report(LinkStatus.searching);
        final mac = await _find(fast: fastScan);
        if (mac == null) {
          fastScan = _wake.isCompleted;
          continue;
        }
        report(LinkStatus.connecting);
        if (await _serve(mac)) {
          failures = 0;
          fastScan = true;
          continue;
        }
      } catch (e) {
        debugPrint('connecting failed: $e');
      }
      report(LinkStatus.searching);
      await _wait(Duration(seconds: 1 << min(failures++, 3)));
    }
  }

  /// Scans fast for half a minute, then slowly. Slow scans are restarted every
  /// minute because Android silently weakens long ones (Xiaomi after three).
  Future<String?> _find({required bool fast}) async {
    final found = Completer<String?>();
    final scan = _radio
        .scan(fast: fast)
        .listen(
          (id) {
            if (!found.isCompleted) found.complete(id);
          },
          onError: (Object e) {
            if (!found.isCompleted) found.completeError(e);
          },
        );
    try {
      return await Future.any([found.future, _wait(fast ? const Duration(seconds: 30) : const Duration(minutes: 1))]);
    } finally {
      await scan.cancel();
    }
  }

  /// Runs one connection to its end. False if the Mac never accepted us.
  Future<bool> _serve(String mac) async {
    final pipe = await _radio.connect(mac);
    var accepted = false;
    final closed = Completer<void>();
    late final LinkChannel c;
    c = channel = LinkChannel(
      write: pipe.write,
      onMessage: deliver,
      onAccepted: () {
        accepted = true;
        report(LinkStatus.connected);
      },
      onClosed: closed.complete,
    )..frameSize = pipe.frameSize;
    final frames = pipe.frames.listen(c.receive, onDone: c.close);
    if (disposed) c.close();
    await closed.future;
    channel = null;
    report(LinkStatus.searching);
    unawaited(frames.cancel());
    await pipe.close();
    return accepted;
  }

  void _interrupt() {
    if (!_wake.isCompleted) _wake.complete();
  }

  Future<Null> _wait(Duration d) async {
    if (!disposed) await _wake.future.timeout(d, onTimeout: () {});
  }
}
