import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:mac_actions/mac_actions.dart';

import 'agent_usage.dart';
import 'app_icons.dart';
import 'config_store.dart';
import 'deck_config.dart';
import 'live.dart';
import 'readings.dart';
import 'shortcuts.dart';
import 'site_icons.dart';

/// Opens a page of System Settings by its URL. False when that did not work.
typedef OpenSettings = Future<bool> Function(String url);

/// The deck being edited: applies edits, saves them, publishes them to the
/// phone and runs its buttons.
class DeckEditor extends ChangeNotifier {
  DeckEditor._(this.mac, this._store, this.readings, this.openSettings, this._sites);

  /// Takes over [readings], and disposes of it too.
  static Future<DeckEditor> open(
    MacActions mac,
    ConfigStore store, {
    Readings? readings,
    OpenSettings openSettings = _noSettings,
    SiteIcons? sites,
  }) async {
    final editor = DeckEditor._(mac, store, readings ?? Readings(mac), openSettings, sites);
    editor._watchDisplays();
    final openApps = editor._watchOpenApps();
    DeckConfig? saved;
    try {
      saved = await store.load();
      if (store.setAside case final path?) {
        editor.notice = 'Your saved deck could not be read, so this is a new one. The old file was kept as $path';
      }
    } catch (e) {
      editor.notice = 'Your saved deck could not be read. Changes will not be saved. ($e)';
    }
    if (saved == null) {
      var installed = <MacApp>[];
      try {
        installed = await editor.apps;
        await openApps.timeout(const Duration(seconds: 1));
      } catch (e) {
        debugPrint('first deck with less to go on: $e');
      }
      saved = defaultConfig(installed, editor._openApps);
      editor._config = saved;
      if (store.canSave) editor._save();
    } else {
      editor._config = saved;
    }
    editor.accent.value = saved.accent;
    await editor._publish();
    await editor._checkAccessibility();
    return editor;
  }

  static Future<bool> _noSettings(String url) async => false;

  /// How long typing has to pause before it counts as finished.
  static const typingPause = Duration(milliseconds: 700);

  final MacActions mac;
  final ConfigStore _store;

  /// What widgets show, by key id of [layout].
  final Readings readings;
  final OpenSettings openSettings;
  final SiteIcons? _sites;
  late final icons = AppIcons(mac, sites: _sites, onSite: _publishAgain);

  /// Meetings and media, which get a page of their own on the phone.
  late final live = LiveControls(
    mac,
    isOpen: (id) => _openApps.running.contains(id),
    onChanged: _publishAgain,
    now: readings.now,
  );

  /// Something about saving that the user should know, or null.
  String? notice;

  DeckConfig get config => _config;
  late DeckConfig _config;

  /// What the phone sees. Changes once per finished edit.
  final layout = ValueNotifier(DeckLayout.empty);

  /// Open apps as key ids of [layout].
  final activity = ValueNotifier(DeckActivity.none);

  /// The monitors of the Mac, the main one first.
  final displays = ValueNotifier(const <DeckDisplay>[]);
  StreamSubscription<List<MacDisplay>>? _displaysSub;

  /// The accent of [config], for what only cares about that.
  final accent = ValueNotifier(DeckAccent.indigo);

  /// The deck as it looks and is right now, unfinished edits included.
  DeckLayout get preview => layoutOf(_config, icons.anyHash);
  DeckActivity get previewActivity => activityOf(_config, _openApps);

  /// True while macOS keeps us from doing something a button is for: a
  /// shortcut exists, or another button has just failed for this.
  bool get needsAccessibility => !_accessibility && (_config.hasShortcuts || _accessWanted);
  bool _accessibility = true;
  var _accessWanted = false;

  /// Installed apps, read once until the next [refresh].
  Future<List<MacApp>> get apps => _apps ??= mac.listApps();
  Future<List<MacApp>>? _apps;

  /// Coding agents on this Mac, read once until the next [refresh].
  Future<List<Agent>> get agents => _agents ??= readings.agents.find();
  Future<List<Agent>>? _agents;

  OpenApps _openApps = OpenApps.none;
  StreamSubscription<OpenApps>? _openAppsSub;

  /// What [layout] was made from.
  DeckConfig? _published;

  /// The page about meetings and media, while there is one.
  ConfigPage? get _live => livePage(live.meeting, live.media);

  static const _maxUndo = 100;
  final _undo = <DeckConfig>[], _redo = <DeckConfig>[];
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  Timer? _typing;
  Timer? _accessibilityPoll;
  Future<void> _saving = Future.value();
  var _publishRun = 0;
  Future<void> _publishing = Future.value();
  var _disposed = false;

  /// Applies an edit. While [typing], saving and publishing wait for a pause
  /// or for [flush].
  void edit(DeckConfig next, {bool typing = false}) {
    if (identical(next, _config)) return;
    // A run of typing is undone as one.
    if (!(typing && (_typing?.isActive ?? false))) {
      _undo.add(_config);
      if (_undo.length > _maxUndo) _undo.removeAt(0);
    }
    _redo.clear();
    _apply(next, typing: typing);
  }

  void undo() => _travel(_undo, _redo);
  void redo() => _travel(_redo, _undo);

  void _travel(List<DeckConfig> from, List<DeckConfig> to) {
    if (from.isEmpty) return;
    to.add(_config);
    _apply(from.removeLast().withIdsFrom(_config));
  }

  void _apply(DeckConfig next, {bool typing = false}) {
    final checkAccess = next.hasShortcuts && !_config.hasShortcuts;
    _config = next;
    accent.value = next.accent;
    _typing?.cancel();
    if (typing) {
      _typing = Timer(typingPause, _finishEdit);
    } else {
      _finishEdit();
    }
    if (checkAccess) unawaited(_checkAccessibility());
    notifyListeners();
  }

  /// Puts a new button in an empty spot, or gives the button there a new
  /// action. A label or icon the user has not touched follows the action.
  void setAction(Spot spot, ButtonAction action) {
    final look = defaultLook(action);
    final current = _config.buttonAt(spot);
    if (current == null) return edit(_config.addButton(spot, label: look.label, glyph: look.glyph, action: action));
    final old = defaultLook(current.action);
    edit(_config.updateButton(
      current.id,
      (b) => b.copyWith(
        action: action,
        label: b.label == old.label ? look.label : null,
        glyph: b.glyph == old.glyph ? look.glyph : null,
      ),
    ));
  }

  /// Saves and publishes typing that is still waiting. Completes when on disk.
  Future<void> flush() {
    if (_typing?.isActive ?? false) {
      _typing!.cancel();
      _finishEdit();
    }
    return _saving;
  }

  /// A press from the phone. With [display], an app also comes to that monitor.
  Future<PressStatus> press(int id, [int? display]) async =>
      switch (_config.button(id) ?? _live?.buttons.where((b) => b.id == id).firstOrNull) {
        null => PressStatus.unknownKey,
        final button => await run(button.action, display: display),
      };

  Future<PressStatus> run(ButtonAction action, {int? display}) async {
    final MacActionResult result;
    try {
      result = await switch (action) {
        OpenApp(:final bundleId) => mac.openApp(bundleId, display: display),
        SendShortcut(:final combo) => mac.sendKeys(combo),
        OpenUrl(:final url) => mac.openUrl(url),
        RunCommand(:final command) => mac.runCommand(command),
        ShowWidget() => _tapWidget(action),
        ControlMeeting(:final bundleId, :final kind, :final control) => mac.sendKeysTo(
            bundleId,
            meetingKeys(kind, control)!,
            windowTitle: meetingWindow(kind),
          ),
      };
    } catch (e) {
      debugPrint('action failed: $e');
      return PressStatus.failed;
    }
    if (result == MacActionResult.needsPermission) {
      _accessWanted = true;
      unawaited(_checkAccessibility());
    }
    return switch (result) {
      MacActionResult.ok => PressStatus.ok,
      MacActionResult.appNotFound => PressStatus.appNotFound,
      MacActionResult.needsPermission => PressStatus.needsPermission,
      MacActionResult.cannotMove => PressStatus.cannotMove,
      MacActionResult.failed => PressStatus.failed,
    };
  }

  static const _settings = 'x-apple.systempreferences:';

  Future<MacActionResult> _tapWidget(ShowWidget widget) async => switch (widget.kind) {
        WidgetKind.cpu || WidgetKind.memory || WidgetKind.network => await mac.openApp('com.apple.ActivityMonitor'),
        WidgetKind.clock => await mac.openApp('com.apple.iCal'),
        WidgetKind.disk => await _openSettings('${_settings}com.apple.settings.Storage'),
        WidgetKind.battery => await _openSettings('${_settings}com.apple.Battery-Settings.extension'),
        WidgetKind.caffeine || WidgetKind.microphone || WidgetKind.timer || WidgetKind.agent => await readings.tap(widget),
      };

  Future<MacActionResult> _openSettings(String url) async =>
      await openSettings(url) ? MacActionResult.ok : MacActionResult.failed;

  /// A button dragged on the phone, whose layout may be out of date. Completes
  /// when [layout] has changed. Typing that is still waiting goes with it.
  Future<PressStatus> moveFromPhone(int id, int block, int index) async {
    if (_live?.buttons.any((b) => b.id == id) ?? false) return PressStatus.failed; // Not the user's to arrange.
    if (_config.button(id) == null) return PressStatus.unknownKey;
    final target = _config.block(block);
    if (target == null || index < 0 || index >= target.buttons.length) return PressStatus.failed;
    edit(_config.moveButton(id, (block: block, index: index)));
    await _allPublished();
    return PressStatus.ok;
  }

  void setAccent(DeckAccent accent) => edit(_config.withAccent(accent));

  /// Picks up what may have changed while the user was in other apps.
  Future<void> refresh() async {
    _apps = null;
    _agents = null;
    await Future.wait([icons.refresh(_config.pictures), _checkAccessibility()]);
    if (_disposed) return;
    if (!(_typing?.isActive ?? false)) await _publish();
    _notify();
  }

  /// Something other than an edit has changed what the phone should show.
  /// Typing that is still waiting will take it along.
  void _publishAgain() {
    if (!_disposed && !(_typing?.isActive ?? false)) unawaited(_publish());
  }

  void dismissNotice() {
    notice = null;
    notifyListeners();
  }

  void _finishEdit() {
    _save();
    unawaited(_publish());
  }

  void _save() {
    final snapshot = _config;
    _saving = _saving.then((_) => _store.save(snapshot)).then((_) {}, onError: (Object e) {
      notice = 'Your changes could not be saved. ($e)';
      _notify();
    });
  }

  /// Waits for icons first, so the phone gets one layout and not a second one
  /// when the icon of a new app turns up.
  Future<void> _publish() => _publishing = _publishNow();

  /// A later edit takes over from an earlier one, so wait for the last.
  Future<void> _allPublished() async {
    Future<void> last;
    do {
      await (last = _publishing);
    } while (last != _publishing);
  }

  Future<void> _publishNow() async {
    final run = ++_publishRun;
    final snapshot = _config.withLivePage(_live);
    await icons.load(snapshot.pictures);
    if (run != _publishRun || _disposed) return;
    _published = snapshot;
    layout.value = layoutOf(snapshot, icons.hash);
    activity.value = activityOf(snapshot, _openApps);
    readings.show(snapshot); // After the layout: the phone ignores readings for buttons it does not know.
    _notify(); // The editor shows the new icons too.
  }

  /// Completes with the first answer.
  Future<void> _watchOpenApps() {
    final first = Completer<void>();
    _openAppsSub = mac.watchOpenApps().listen((open) {
      _openApps = open;
      if (_published case final config?) {
        activity.value = activityOf(config, open);
        _notify();
      }
      if (!first.isCompleted) first.complete();
    }, onError: (Object e) => debugPrint('open apps unknown: $e'));
    return first.future;
  }

  void _watchDisplays() {
    _displaysSub = mac.watchDisplays().listen((all) {
      final next = [
        for (final d in all.take(DeckDisplay.maxDisplays)) DeckDisplay(id: d.id, name: d.name, frame: d.frame),
      ];
      if (!listEquals(next, displays.value)) displays.value = next;
    }, onError: (Object e) => debugPrint('displays unknown: $e'));
  }

  var _toldNeedsAccess = false;

  /// macOS does not announce the permission, so ask until it is granted.
  Future<void> _checkAccessibility() async {
    try {
      _accessibility = await mac.hasAccessibility();
    } catch (e) {
      debugPrint('accessibility unknown: $e');
    }
    if (_disposed) return;
    if (_accessibility) _accessWanted = false;
    _accessibilityPoll?.cancel();
    final needed = needsAccessibility;
    if (needed) _accessibilityPoll = Timer(const Duration(seconds: 1), _checkAccessibility);
    if (needed == _toldNeedsAccess) return;
    _toldNeedsAccess = needed;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _typing?.cancel();
    _accessibilityPoll?.cancel();
    unawaited(_openAppsSub?.cancel());
    unawaited(_displaysSub?.cancel());
    live.dispose();
    readings.dispose();
    displays.dispose();
    accent.dispose();
    activity.dispose();
    layout.dispose();
    super.dispose();
  }
}
