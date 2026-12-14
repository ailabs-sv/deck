import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:mac_actions/mac_actions.dart';

import 'agent_usage.dart';
import 'deck_config.dart';

class NoAgents implements AgentUsage {
  const NoAgents();
  @override
  Future<List<Agent>> find() async => const [];
  @override
  Future<DeckReading?> read(String agentId) async => null;
}

/// What the widgets in the deck show, by button id. Works only while somebody
/// can see it, with one exception: a focus timer that runs still has to ring.
///
/// Everything is worked out from the time of day, never by counting ticks, so
/// it is right again soon after the Mac wakes up.
class Readings {
  Readings(
    this.mac, {
    this.agents = const NoAgents(),
    this.ring = _silence,
    this.now = DateTime.now,
    this.use24Hours = _systemUses24Hours,
  });

  final MacActions mac;
  final AgentUsage agents;

  /// Says that the focus timer is over.
  final void Function() ring;
  final DateTime Function() now;
  final bool Function() use24Hours;

  static void _silence() {}
  static bool _systemUses24Hours() => PlatformDispatcher.instance.alwaysUse24HourFormat;

  static const samplePause = Duration(seconds: 2);
  static const focusTime = Duration(minutes: 25);
  static const agentPause = Duration(minutes: 5), agentTapPause = Duration(seconds: 20);

  /// Timers may stand still while the Mac sleeps, so none is longer than this.
  static const _longestWait = Duration(seconds: 10);

  ValueListenable<Map<int, DeckReading>> get values => _values;
  final _values = ValueNotifier<Map<int, DeckReading>>(const {});

  var _widgets = const <int, ShowWidget>{};
  Iterable<WidgetKind> get _kinds => _widgets.values.map((w) => w.kind);

  bool get phoneConnected => _phoneConnected;
  var _phoneConnected = false;
  set phoneConnected(bool value) {
    _phoneConnected = value;
    _update();
  }

  bool get windowVisible => _windowVisible;
  var _windowVisible = true;
  set windowVisible(bool value) {
    _windowVisible = value;
    _update();
  }

  bool get _visible => (_phoneConnected || _windowVisible) && _widgets.isNotEmpty;

  Timer? _wake;
  var _disposed = false;

  /// Toggles wait for each other, so that two quick taps are on and off again.
  Future<void> _lastToggle = Future.value();

  /// The widgets of the deck that the phone has now.
  void show(DeckConfig config) {
    _widgets = {
      for (final b in config.buttons)
        if (b.action case final ShowWidget w) b.id: w,
    };
    // Without its button there would be no way to switch these off.
    if (!_kinds.contains(WidgetKind.caffeine)) unawaited(release());
    if (!_kinds.contains(WidgetKind.timer)) _resetFocus();
    _update();
  }

  /// Runs what a tap on a widget does here. [values] has changed when it
  /// completes, except for an agent, which takes its time.
  Future<MacActionResult> tap(ShowWidget widget) async {
    switch (widget.kind) {
      case WidgetKind.caffeine:
        return _toggle(() async {
          await _keepAwake(_awakeSince == null);
          return MacActionResult.ok;
        });
      case WidgetKind.microphone:
        return _toggle(_toggleMicrophone);
      case WidgetKind.timer:
        _tapFocus();
        _update();
        return MacActionResult.ok;
      case WidgetKind.agent:
        _ask(widget.agent!, tapped: true);
        return MacActionResult.ok;
      case _:
        return MacActionResult.failed;
    }
  }

  Future<T> _toggle<T>(Future<T> Function() change) {
    final done = _lastToggle.then((_) => change()).whenComplete(_update);
    _lastToggle = done.then((_) {}, onError: (_) {});
    return done;
  }

  void _update() {
    if (_disposed) return;
    _endFocusIfOver();
    if (_visible) {
      if (_needsStats && _isOver(_sampledAt, samplePause)) unawaited(_sample());
      for (final id in _agentIds) {
        if (_agent(id).isDue(now())) _ask(id);
      }
    }
    final next = {for (final MapEntry(key: id, value: w) in _widgets.entries) id: ?_read(w)};
    if (!mapEquals(next, _values.value)) _values.value = next;
    _schedule();
  }

  void _schedule() {
    _wake?.cancel();
    _wake = null;
    final t = now();
    final waits = <Duration>[
      if (_focusEnd case final end?)
        if (_visible && _kinds.contains(WidgetKind.timer))
          // To the moment that the next second is shown.
          Duration(microseconds: (end.difference(t).inMicroseconds - 1) % Duration.microsecondsPerSecond + 1)
        else
          end.difference(t),
      if (_visible) ...[
        if (_needsStats && !_sampling) samplePause - t.difference(_sampledAt ?? t),
        if (_kinds.contains(WidgetKind.clock))
          Duration(minutes: 1) - Duration(seconds: t.second, milliseconds: t.millisecond, microseconds: t.microsecond),
        if (_awakeSince case final since? when _kinds.contains(WidgetKind.caffeine))
          Duration(microseconds: Duration.microsecondsPerMinute - t.difference(since).inMicroseconds % Duration.microsecondsPerMinute),
        for (final id in _agentIds)
          if (!_agent(id).waiting) _agent(id).due.difference(t),
      ],
    ];
    if (waits.isEmpty) return;
    var wait = waits.reduce((a, b) => a < b ? a : b);
    if (wait > _longestWait) wait = _longestWait;
    const shortest = Duration(milliseconds: 5);
    _wake = Timer(wait < shortest ? shortest : wait, _update);
  }

  /// Also true when the clock was set back.
  bool _isOver(DateTime? since, Duration pause) {
    if (since == null) return true;
    final passed = now().difference(since);
    return passed.isNegative || passed >= pause;
  }

  DeckReading? _read(ShowWidget w) => switch (w.kind) {
        WidgetKind.clock => _clock(),
        WidgetKind.caffeine => _caffeine(),
        WidgetKind.timer => _focus(),
        WidgetKind.agent => _agent(w.agent!).reading,
        _ => _measured[w.kind],
      };

  // Measurements.

  static const _measurable = {
    WidgetKind.cpu, WidgetKind.memory, WidgetKind.disk, WidgetKind.battery, WidgetKind.network, WidgetKind.microphone,
  };
  bool get _needsStats => _kinds.any(_measurable.contains);

  final _measured = <WidgetKind, DeckReading>{};
  final _trends = <WidgetKind, List<double>>{};
  DateTime? _sampledAt;
  var _sampling = false;
  ({DateTime at, int down, int up})? _traffic;

  Future<void> _sample() async {
    if (_sampling) return;
    _sampling = true;
    final microphoneChanges = _microphoneChanges;
    try {
      final s = await mac.systemStats();
      if (_disposed) return;
      _measured[WidgetKind.cpu] = _meter(WidgetKind.cpu, s.cpu, (l) => '${_percent(l)}%', '${s.cores} cores');
      _measured[WidgetKind.memory] = _meter(
        WidgetKind.memory,
        s.memoryTotal == 0 ? 0 : s.memoryUsed / s.memoryTotal,
        (_) => '${(s.memoryUsed / _gib).toStringAsFixed(1)} GB',
        'of ${(s.memoryTotal / _gib).round()} GB',
      );
      _measured[WidgetKind.disk] = DeckReading(
        text: _diskSize(s.diskFree),
        detail: 'free of ${_diskSize(s.diskTotal)}',
        level: s.diskTotal == 0 ? 0 : _round(1 - s.diskFree / s.diskTotal),
      );
      _measured[WidgetKind.battery] = switch (s.battery) {
        null => const DeckReading(text: 'Power'),
        final left => DeckReading(
            text: '${_percent(left)}%',
            detail: switch (s.minutesLeft) {
              _ when s.charging => 'Charging',
              null => null,
              final minutes => '${shortDuration(Duration(minutes: minutes))} left',
            },
            level: _round(left),
          ),
      };
      _takeTraffic(s);
      // Asked before the last tap: it would show the old state again.
      if (microphoneChanges == _microphoneChanges) _takeMicrophone(s.micMuted);
    } catch (e) {
      debugPrint('no system stats: $e');
    } finally {
      _sampling = false;
      _sampledAt = now();
    }
    _update();
  }

  DeckReading _meter(WidgetKind kind, double value, String Function(double level) text, String detail) {
    final level = _round(value);
    final trend = [...?_trends[kind], level];
    _trends[kind] = trend.length > DeckReading.maxTrend ? trend.sublist(trend.length - DeckReading.maxTrend) : trend;
    return DeckReading(text: text(level), detail: detail, level: level, trend: _trends[kind]!);
  }

  void _takeTraffic(SystemStats s) {
    final before = _traffic, at = now();
    _traffic = (at: at, down: s.networkIn, up: s.networkOut);
    if (before == null) return;
    final seconds = at.difference(before.at).inMilliseconds / 1000;
    final down = s.networkIn - before.down, up = s.networkOut - before.up;
    // An average over a nap, or over an interface that went away, says nothing.
    if (seconds <= 0 || seconds > 10 || down < 0 || up < 0) return;
    _measured[WidgetKind.network] =
        DeckReading(text: networkRate(down / seconds), detail: '↑ ${networkRate(up / seconds)}');
  }

  static const _gib = 1 << 30;

  /// Whole percents, so that what looks the same is the same.
  static double _round(double level) => (level.clamp(0, 1) * 100).round() / 100;
  static int _percent(double level) => (level.clamp(0, 1) * 100).round();

  /// As the Finder counts: in thousands.
  static String _diskSize(int bytes) {
    final gb = (bytes / 1e9).round();
    return gb < 1000 ? '$gb GB' : '${(bytes / 1e12).toStringAsFixed(1).replaceFirst('.0', '')} TB';
  }

  // Microphone.

  bool? _micMuted;
  var _microphoneChanges = 0;

  void _takeMicrophone(bool? muted) {
    _micMuted = muted;
    _measured[WidgetKind.microphone] = switch (muted) {
      null => const DeckReading(text: 'None'),
      true => const DeckReading(text: 'Muted', on: true),
      false => const DeckReading(text: 'On', on: false),
    };
  }

  Future<MacActionResult> _toggleMicrophone() async {
    // The opposite of what is on the button, or else of what is true.
    final before = _measured.containsKey(WidgetKind.microphone) ? _micMuted : (await mac.systemStats()).micMuted;
    if (before == null) return MacActionResult.failed;
    final result = await mac.setMicMuted(!before);
    if (result == MacActionResult.ok) {
      _microphoneChanges++;
      _takeMicrophone(!before);
    }
    return result;
  }

  // Clock.

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  DeckReading _clock() {
    final t = now(), minute = t.minute.toString().padLeft(2, '0');
    return DeckReading(
      text: use24Hours()
          ? '${t.hour.toString().padLeft(2, '0')}:$minute'
          : '${(t.hour + 11) % 12 + 1}:$minute ${t.hour < 12 ? 'AM' : 'PM'}',
      detail: '${_days[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}',
    );
  }

  // Keep awake.

  DateTime? _awakeSince;

  DeckReading _caffeine() {
    final since = _awakeSince;
    if (since == null) return const DeckReading(text: 'Off', on: false);
    final time = now().difference(since);
    return DeckReading(text: 'On', detail: time.inMinutes < 1 ? 'Just now' : 'For ${shortDuration(time)}', on: true);
  }

  Future<void> _keepAwake(bool on) async {
    await mac.keepAwake(on);
    _awakeSince = on ? now() : null;
  }

  /// Lets the Mac sleep again. Also for when the app quits.
  Future<void> release() => _toggle(() async {
        if (_awakeSince != null) await _keepAwake(false);
      }).catchError((Object e) => debugPrint('still awake: $e'));

  // Focus timer. Either running, with an end, or paused, with time left.

  DateTime? _focusEnd;
  var _focusLeft = focusTime;

  void _resetFocus() {
    _focusEnd = null;
    _focusLeft = focusTime;
  }

  void _tapFocus() {
    if (_focusEnd case final end?) {
      _focusLeft = end.difference(now());
      _focusEnd = null;
    } else if (_focusLeft <= Duration.zero) {
      _resetFocus();
    } else {
      _focusEnd = now().add(_focusLeft);
    }
  }

  void _endFocusIfOver() {
    if (_focusEnd case final end? when !end.isAfter(now())) {
      _focusEnd = null;
      _focusLeft = Duration.zero;
      ring();
    }
  }

  DeckReading _focus() {
    final left = _focusEnd?.difference(now()) ?? _focusLeft;
    if (left <= Duration.zero) return const DeckReading(text: 'Done', detail: 'Tap to reset', level: 0);
    final seconds = (left.inMilliseconds / 1000).ceil();
    return DeckReading(
      text: '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}',
      detail: _focusEnd == null ? 'Tap to start' : 'Tap to pause',
      level: _round(seconds / focusTime.inSeconds),
    );
  }

  // Coding agents.

  final _agentStates = <String, _AgentState>{};
  _AgentState _agent(String id) => _agentStates.putIfAbsent(id, _AgentState.new);
  Set<String> get _agentIds => {for (final w in _widgets.values) ?w.agent};
  Future<void> _asking = Future.value();

  /// One at a time: each is a command line tool that has to start up.
  void _ask(String id, {bool tapped = false}) {
    final agent = _agent(id);
    if (agent.waiting || !_isOver(agent.askedAt, agentTapPause)) return;
    agent.waiting = true;
    _asking = _asking.then((_) async {
      if (_disposed || (!tapped && !(_visible && _agentIds.contains(id)))) {
        agent.waiting = false;
        return;
      }
      final asked = agent.askedAt = now();
      agent.due = asked.add(agentPause);
      try {
        agent.reading = await agents.read(id) ?? const DeckReading(text: 'No limits');
        // With something to spare: the times come in whole minutes.
        final resets = [for (final r in agent.reading!.rows) ?parseDuration(r.detail)]..sort();
        if (resets.firstOrNull case final first?) {
          final reset = now().add(first + const Duration(minutes: 1));
          if (reset.isBefore(agent.due)) agent.due = reset;
        }
      } catch (e) {
        debugPrint('no usage for $id: $e');
        agent.reading ??= const DeckReading(text: '–', detail: 'No answer');
      }
      agent.waiting = false;
      _update();
    });
  }

  void dispose() {
    unawaited(release());
    _disposed = true;
    _wake?.cancel();
    _values.dispose();
  }
}

class _AgentState {
  DeckReading? reading;
  DateTime? askedAt;

  /// When to ask again by itself.
  DateTime due = DateTime(0);

  /// In line, or being asked.
  bool waiting = false;

  bool isDue(DateTime now) => !now.isBefore(due) || (askedAt?.isAfter(now) ?? false);
}

/// "1.2 MB/s", "80 KB/s".
String networkRate(double bytesPerSecond) => switch (bytesPerSecond) {
      < 999.5e3 => '${(bytesPerSecond / 1e3).round()} KB/s',
      < 9.95e6 => '${(bytesPerSecond / 1e6).toStringAsFixed(1)} MB/s',
      < 999.5e6 => '${(bytesPerSecond / 1e6).round()} MB/s',
      _ => '${(bytesPerSecond / 1e9).toStringAsFixed(1)} GB/s',
    };

/// "5d 14h", "1h 39m", "12m".
String shortDuration(Duration d) {
  final days = d.inDays, hours = d.inHours % 24, minutes = d.inMinutes % 60;
  if (days > 0) return '${days}d ${hours}h';
  return hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m';
}

/// Back from such a text, which is how an agent says when its limits reset: "5d 14h", "1h 39m", "12m".
Duration? parseDuration(String? text) {
  final m = RegExp(r'^(?:(\d+)d)? ?(?:(\d+)h)? ?(?:(\d+)m)?$').firstMatch(text ?? '');
  if (m == null || (m[1] ?? m[2] ?? m[3]) == null) return null;
  int part(int i) => int.parse(m[i] ?? '0');
  return Duration(days: part(1), hours: part(2), minutes: part(3));
}
