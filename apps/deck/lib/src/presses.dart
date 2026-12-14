import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What one button shows of its presses. The counters go up by one each time
/// something happens that the button answers with a short animation.
typedef KeyState = ({bool waiting, PressStatus? failure, int used, int done, int failed});

/// Sends presses and follows each one to its end. Presses never wait for each
/// other. It outlives the buttons, which go away when swiped off.
class Presses {
  Presses(this._controller, this._activity, {required this.onOffline}) {
    _activity.addListener(_finishOpened);
  }

  static const doubleTap = Duration(milliseconds: 300);
  static const messageTime = Duration(seconds: 4);
  static const giveUpOpening = Duration(seconds: 10);

  /// Later than the controller, which gives up by itself.
  static const giveUpMoving = Duration(seconds: 6);

  final DeckController _controller;
  final ValueListenable<DeckActivity> _activity;

  /// A press found no Mac. True if that is already shown elsewhere.
  final bool Function() onOffline;

  final _keys = <int, _Key>{};
  final _failure = ValueNotifier<PressStatus?>(null);
  int? _failedKey;

  /// The last tap on an app, while another one would make it a double tap.
  ({int id, bool inFront})? _tapped;
  Timer? _tapTimer;
  Timer? _failureTimer;
  var _seq = 0, _newestApp = 0;
  var _disposed = false;

  /// The newest failure, while it is worth explaining.
  ValueListenable<PressStatus?> get failure => _failure;

  ValueListenable<KeyState> state(int keyId) => _key(keyId).state;

  _Key _key(int keyId) => _keys.putIfAbsent(keyId, _Key.new);

  /// A tap with a finger. The first one is sent at once, without waiting to see
  /// if it becomes a double tap. The second one brings an app to the other
  /// monitor, if it was in front before the first.
  Future<void> tap(DeckKey deckKey) {
    final first = _tapped;
    _tapTimer?.cancel();
    _tapped = null;
    if (!deckKey.isApp) return press(deckKey);
    if (first?.id == deckKey.id) {
      final moves = first!.inFront && _controller.displays.length > 1;
      return press(deckKey, display: moves ? DeckDisplay.other : null);
    }
    _tapped = (id: deckKey.id, inFront: _activity.value.active.contains(deckKey.id));
    _tapTimer = Timer(doubleTap, () => _tapped = null);
    return press(deckKey);
  }

  /// With [display], an app also comes to that monitor.
  Future<void> press(DeckKey deckKey, {int? display}) async {
    final id = deckKey.id, key = _key(id), activity = _activity.value;
    final inFront = activity.active.contains(id);
    // A switch answers with its new state, an app by coming to the front.
    final quiet = deckKey.isApp || deckKey.widget == DeckWidget.toggle;
    final press = _Press(
      ++_seq,
      opens: deckKey.isApp && !inFront && !activity.running.contains(id),
      // Being in front says nothing about the monitor, only the answer does.
      arrives: deckKey.isApp && !inFront && display == null,
    );
    key.pending.add(press);
    if (!quiet) key.set(used: key.state.value.used + 1);
    if (!inFront || display != null) {
      press.timers.add(Timer(DeckMotion.waitingAfter, () {
        press.slow = true;
        key.set();
      }));
    }
    if (press.opens) press.timers.add(Timer(giveUpOpening, () => key.finish(press)));
    if (deckKey.isApp) {
      _newestApp = press.seq;
      _finishOpened();
    }

    final status = await _controller.press(id, display: display);
    // Gone if a newer press of this button was answered first, or the app is
    // already in front: then this answer has nothing to add.
    if (_disposed || !key.pending.contains(press)) return;

    if (status == PressStatus.ok) {
      if (_failedKey == id) _endFailure();
      key.failureTimer?.cancel();
      if (press.opens) {
        // The Mac has only started it. It is done once it is in front.
        press.answered = true;
        key.pending.removeWhere((p) => p.seq < press.seq);
        key.set(failure: null);
        _finishOpened();
      } else {
        key.finish(press);
        key.set(failure: null, done: key.state.value.done + (quiet ? 0 : 1));
      }
      return;
    }

    key.finish(press);
    await fail(id, status);
  }

  /// Swaps a button with what is in another spot. The caller shows how it goes
  /// and calls [fail] when it is ready for that.
  Future<PressStatus> move(int keyId, {required int block, required int index}) => _controller
      .move(keyId, block: block, index: index)
      .timeout(giveUpMoving, onTimeout: () => PressStatus.timeout);

  /// Says on the button and in the strip why something did not work.
  Future<void> fail(int id, PressStatus status) async {
    if (_disposed || status == PressStatus.offline && onOffline()) return;
    final key = _key(id);
    key.set(failure: status, failed: key.state.value.failed + 1);
    key.failureTimer?.cancel();
    key.failureTimer = Timer(DeckMotion.failureLabel, () => key.set(failure: null));
    _failedKey = id;
    _failure.value = status;
    _failureTimer?.cancel();
    _failureTimer = Timer(messageTime, _endFailure);
    unawaited(HapticFeedback.mediumImpact());
    await Future<void>.delayed(const Duration(milliseconds: 90));
    unawaited(HapticFeedback.mediumImpact());
  }

  /// After losing the Mac nothing will arrive any more.
  void forgetAll() {
    for (final key in _keys.values) {
      [...key.pending].forEach(key.finish);
    }
  }

  void _finishOpened() {
    final activity = _activity.value;
    for (final MapEntry(key: id, value: key) in _keys.entries) {
      for (final press in [...key.pending]) {
        final arrived = (press.arrives || press.answered) && activity.active.contains(id);
        // Another app was asked for since, so this one may never come to the
        // front. Being open has to be enough.
        final overtaken = press.answered && press.seq < _newestApp && activity.running.contains(id);
        if (arrived || overtaken) key.finish(press);
      }
    }
  }

  void _endFailure() {
    _failureTimer?.cancel();
    _failedKey = null;
    _failure.value = null;
  }

  void dispose() {
    _disposed = true;
    _activity.removeListener(_finishOpened);
    forgetAll();
    for (final key in _keys.values) {
      key.failureTimer?.cancel();
      key.state.dispose();
    }
    _tapTimer?.cancel();
    _failureTimer?.cancel();
    _failure.dispose();
  }
}

class _Press {
  _Press(this.seq, {required this.opens, required this.arrives});

  final int seq;

  /// Starts an app that is not open yet, so the answer is not the end of it.
  final bool opens;

  /// Ends at the latest when its app comes to the front.
  final bool arrives;
  final timers = <Timer>[];
  var slow = false, answered = false;

  void stop() {
    for (final timer in timers) {
      timer.cancel();
    }
  }
}

class _Key {
  final state = ValueNotifier<KeyState>((waiting: false, failure: null, used: 0, done: 0, failed: 0));
  final pending = <_Press>[];
  Timer? failureTimer;

  static const _keep = Object();

  void set({Object? failure = _keep, int? used, int? done, int? failed}) {
    final s = state.value;
    state.value = (
      waiting: pending.any((p) => p.slow),
      failure: identical(failure, _keep) ? s.failure : failure as PressStatus?,
      used: used ?? s.used,
      done: done ?? s.done,
      failed: failed ?? s.failed,
    );
  }

  /// Ends [press] and every older one, which has nothing left to say.
  void finish(_Press press) {
    pending.removeWhere((p) {
      final over = p.seq <= press.seq;
      if (over) p.stop();
      return over;
    });
    set();
  }
}
