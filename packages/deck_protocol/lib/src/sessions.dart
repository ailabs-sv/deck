import 'dart:async';

import 'package:flutter/foundation.dart';

import 'controller.dart';
import 'layout.dart';
import 'link.dart';
import 'messages.dart';
import 'reading.dart';

/// Mac side: answers one phone over a [DeckLink].
class HostSession {
  HostSession({
    required this.link,
    required this.hostName,
    required this.layout,
    required this.activity,
    required this.readings,
    required this.displays,
    required this.icon,
    required this.onPress,
    required this.onMove,
    required this.onAccent,
  });

  final DeckLink link;
  final String hostName;

  /// Edits are pushed to the phone as they happen.
  final ValueListenable<DeckLayout> layout;

  /// Open apps and the one in front, as key ids of [layout].
  final ValueListenable<DeckActivity> activity;

  /// What widgets show, by key id of [layout].
  final ValueListenable<Map<int, DeckReading>> readings;
  final ValueListenable<List<DeckDisplay>> displays;

  /// PNG for a hash that appears in [layout], or null.
  final Future<Uint8List?> Function(String hash) icon;

  /// [display] is always one of [displays], or [DeckDisplay.other].
  final Future<PressStatus> Function(int keyId, int? display) onPress;

  /// Both ids are from the phone and may be out of date. Completes once
  /// [layout] has changed.
  final Future<PressStatus> Function(int keyId, int block, int index) onMove;
  final void Function(DeckAccent accent) onAccent;

  StreamSubscription<DeckMessage>? _sub;

  /// Hash of the layout the phone has, or null before it said hello.
  String? _phoneHash;
  DeckActivity? _phoneActivity;
  final _phoneReadings = <int, DeckReading>{};
  var _sendingReadings = false;
  bool _greeted = false;

  Future<void> start() {
    _sub = link.messages.listen(_handle);
    layout.addListener(_pushLayout);
    activity.addListener(_pushActivity);
    readings.addListener(_pushReadings);
    displays.addListener(_pushDisplays);
    link.status.addListener(_statusChanged);
    return link.start();
  }

  Future<void> dispose() async {
    layout.removeListener(_pushLayout);
    activity.removeListener(_pushActivity);
    readings.removeListener(_pushReadings);
    displays.removeListener(_pushDisplays);
    link.status.removeListener(_statusChanged);
    await _sub?.cancel();
    await link.dispose();
  }

  void _statusChanged() {
    if (link.status.value != LinkStatus.connected) _greeted = false;
  }

  Future<void> _handle(DeckMessage m) async {
    switch (m) {
      case HelloMessage():
        _greeted = true;
        _phoneHash = m.layoutHash;
        _phoneActivity = null;
        _phoneReadings.clear();
        await _send(WelcomeMessage(hostName: hostName));
        await _pushLayout();
        // Any sent before the layout were for widgets the phone did not know yet.
        _phoneReadings.clear();
        await _pushActivity();
        await _pushDisplays();
        await _pushReadings();
      case IconRequestMessage():
        final wanted = m.hashes.toSet().intersection(layout.value.iconHashes);
        for (final h in wanted) {
          final png = await icon(h);
          if (png != null && !await _send(IconMessage(h, png))) return;
        }
      case PressMessage():
        final known =
            m.display == null || m.display == DeckDisplay.other || displays.value.any((d) => d.id == m.display);
        await _answer(m.seq, m.keyId, () async => known ? await onPress(m.keyId, m.display) : PressStatus.cannotMove);
      case MoveMessage():
        await _answer(m.seq, m.keyId, () => onMove(m.keyId, m.block, m.index));
      case AccentMessage():
        onAccent(m.accent);
      case WelcomeMessage() ||
            LayoutMessage() ||
            IconMessage() ||
            AckMessage() ||
            ActivityMessage() ||
            ReadingsMessage() ||
            DisplaysMessage():
        break; // Only a Mac sends these.
    }
  }

  Future<void> _answer(int seq, int keyId, Future<PressStatus> Function() run) async {
    PressStatus status;
    try {
      status = layout.value.keys.any((k) => k.id == keyId) ? await run() : PressStatus.unknownKey;
    } catch (e) {
      debugPrint('request failed: $e');
      status = PressStatus.failed;
    }
    await _send(AckMessage(seq: seq, status: status));
  }

  Future<void> _pushDisplays() async {
    if (_greeted) await _send(DisplaysMessage(displays.value));
  }

  /// One message at a time: on a slow link, readings that are already old are
  /// skipped instead of queued.
  Future<void> _pushReadings() async {
    if (_sendingReadings) return;
    _sendingReadings = true;
    try {
      while (_greeted) {
        final changed = {
          for (final e in readings.value.entries)
            if (_phoneReadings[e.key] != e.value) e.key: e.value,
        };
        if (changed.isEmpty) return;
        _phoneReadings.addAll(changed);
        if (!await _send(ReadingsMessage(changed))) return _phoneReadings.clear();
      }
    } finally {
      _sendingReadings = false;
    }
  }

  Future<void> _pushLayout() async {
    final current = layout.value;
    final hash = current.hash;
    if (!_greeted || hash == _phoneHash) return;
    _phoneHash = hash;
    if (!await _send(LayoutMessage(current))) _phoneHash = null;
  }

  Future<void> _pushActivity() async {
    final current = activity.value;
    if (!_greeted || current == _phoneActivity) return;
    _phoneActivity = current;
    if (!await _send(ActivityMessage(current))) _phoneActivity = null;
  }

  Future<bool> _send(DeckMessage m) async {
    try {
      await link.send(m);
      return true;
    } catch (e) {
      debugPrint('send failed: $e'); // The phone says hello again on reconnect.
      return false;
    }
  }
}

/// Phone side: the [DeckController] behind the real UI.
class DeckSession extends ChangeNotifier implements DeckController {
  DeckSession({required this.link, required this.cache, this.pressTimeout = const Duration(seconds: 5)});

  final DeckLink link;
  final DeckCache cache;
  final Duration pressTimeout;

  final _icons = <String, Uint8List>{};
  final _requested = <String>{};
  final _pending = <int, Completer<PressStatus>>{};
  final _readings = <int, ValueNotifier<DeckReading?>>{};
  StreamSubscription<DeckMessage>? _sub;
  var _seq = 0;
  var _disposed = false;

  @override
  DeckLayout layout = DeckLayout.empty;
  @override
  String? hostName;
  @override
  DeckActivity activity = DeckActivity.none;
  @override
  List<DeckDisplay> displays = const [];
  @override
  LinkStatus get status => link.status.value;
  @override
  Uint8List? icon(String hash) => _icons[hash];

  /// Shows the cached deck first, then starts looking for the Mac.
  Future<void> start() async {
    hostName = await cache.loadHostName();
    layout = await cache.loadLayout() ?? DeckLayout.empty;
    await _loadCachedIcons();
    _notify();
    _sub = link.messages.listen(_handle);
    link.status.addListener(_statusChanged);
    _statusChanged();
    await link.start();
  }

  @override
  Future<PressStatus> press(int keyId, {int? display}) =>
      _ask((seq) => PressMessage(seq: seq, keyId: keyId, display: display));

  @override
  Future<PressStatus> move(int keyId, {required int block, required int index}) =>
      _ask((seq) => MoveMessage(seq: seq, keyId: keyId, block: block, index: index));

  @override
  void setAccent(DeckAccent accent) => unawaited(_trySend(AccentMessage(accent)));

  @override
  ValueListenable<DeckReading?> reading(int keyId) => _reading(keyId);

  ValueNotifier<DeckReading?> _reading(int keyId) => _readings.putIfAbsent(keyId, () => ValueNotifier(null));

  Future<PressStatus> _ask(DeckMessage Function(int seq) message) async {
    if (status != LinkStatus.connected) return PressStatus.offline;
    final seq = _seq++;
    final done = _pending[seq] = Completer<PressStatus>();
    try {
      await link.send(message(seq));
      return await done.future.timeout(pressTimeout, onTimeout: () => PressStatus.timeout);
    } catch (_) {
      return PressStatus.offline;
    } finally {
      _pending.remove(seq);
    }
  }

  void _statusChanged() {
    if (status == LinkStatus.connected) {
      _requested.clear();
      unawaited(_trySend(HelloMessage(layoutHash: layout.hash)).then((_) => _requestIcons()));
    } else {
      activity = DeckActivity.none;
      displays = const [];
      for (final c in _pending.values.toList()) {
        if (!c.isCompleted) c.complete(PressStatus.offline);
      }
    }
    _notify();
  }

  Future<void> _handle(DeckMessage m) async {
    switch (m) {
      case WelcomeMessage():
        hostName = m.hostName;
        _notify();
        await cache.saveHostName(m.hostName);
      case LayoutMessage():
        layout = m.layout;
        _notify();
        await cache.saveLayout(m.layout);
        await _loadCachedIcons();
        _notify();
        await _requestIcons();
        await cache.keepOnlyIcons(layout.iconHashes);
      case IconMessage():
        if (contentHash(m.png) != m.hash) return;
        _icons[m.hash] = m.png;
        _notify();
        await cache.saveIcon(m.hash, m.png);
      case ActivityMessage():
        activity = m.activity;
        _notify();
      case ReadingsMessage():
        // Only for widgets on the page, so that nothing piles up.
        final ids = {for (final k in layout.keys) if (k.widget != null) k.id};
        for (final MapEntry(key: id, :value) in m.readings.entries) {
          if (ids.contains(id)) _reading(id).value = value;
        }
      case DisplaysMessage():
        displays = m.displays;
        _notify();
      case AckMessage():
        final c = _pending[m.seq];
        if (c != null && !c.isCompleted) c.complete(m.status);
      case HelloMessage() || IconRequestMessage() || PressMessage() || MoveMessage() || AccentMessage():
        break; // Only a phone sends these.
    }
  }

  Future<void> _loadCachedIcons() async {
    final wanted = layout.iconHashes;
    _icons.removeWhere((h, _) => !wanted.contains(h));
    for (final h in wanted.where((h) => !_icons.containsKey(h)).toList()) {
      final png = await cache.loadIcon(h);
      if (png != null) _icons[h] = png;
    }
  }

  Future<void> _requestIcons() async {
    final missing = layout.iconHashes.where((h) => !_icons.containsKey(h) && !_requested.contains(h)).toList();
    if (missing.isEmpty) return;
    _requested.addAll(missing);
    await _trySend(IconRequestMessage(missing));
  }

  Future<void> _trySend(DeckMessage m) async {
    try {
      await link.send(m);
    } catch (e) {
      debugPrint('send failed: $e'); // Retried by the hello after reconnecting.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    link.status.removeListener(_statusChanged);
    unawaited(_sub?.cancel());
    unawaited(link.dispose());
    super.dispose();
  }
}
