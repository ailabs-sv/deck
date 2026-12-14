import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';

/// The link status as the user should see it. Drops that recover within
/// [grace] are never shown.
class SteadyStatus extends ValueNotifier<LinkStatus> {
  SteadyStatus(this._controller, {this.grace = const Duration(milliseconds: 1200)}) : super(_controller.status) {
    _controller.addListener(_changed);
  }

  final DeckController _controller;
  final Duration grace;
  Timer? _timer;

  void _changed() {
    final next = _controller.status;
    final mayRecover = next == LinkStatus.searching || next == LinkStatus.connecting;
    if (mayRecover && next != value) {
      // Not restarted by later changes: searching and connecting can alternate.
      _timer ??= Timer(grace, settle);
    } else {
      settle();
    }
  }

  /// Shows the real status now, for example because a press just got lost.
  void settle() {
    _timer?.cancel();
    _timer = null;
    value = _controller.status;
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _timer?.cancel();
    super.dispose();
  }
}

/// Which apps are open and in front, without the gap that a short drop leaves:
/// the controller knows nothing until the Mac tells it again.
class SteadyActivity extends ValueNotifier<DeckActivity> {
  SteadyActivity(this._controller, this._status)
      : super(_status.value == LinkStatus.connected ? _controller.activity : DeckActivity.none) {
    _controller.addListener(_changed);
    _status.addListener(_changed);
  }

  static const _patience = Duration(seconds: 1);

  final DeckController _controller;
  final SteadyStatus _status;
  var _dropped = false;
  Timer? _timer;

  void _changed() {
    if (_status.value != LinkStatus.connected) return _take(DeckActivity.none);
    if (_controller.status != LinkStatus.connected) {
      _dropped = true;
    } else if (_dropped && _controller.activity == DeckActivity.none) {
      _timer ??= Timer(_patience, () => _take(_controller.activity));
    } else {
      _take(_controller.activity);
    }
  }

  void _take(DeckActivity activity) {
    _timer?.cancel();
    _timer = null;
    _dropped = false;
    value = activity;
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _status.removeListener(_changed);
    _timer?.cancel();
    super.dispose();
  }
}
