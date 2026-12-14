import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:mac_actions/mac_actions.dart';

import 'deck_config.dart';
import 'shortcuts.dart';

/// Meetings whose shortcuts we know. Anything else is [other], which still has
/// the Mac's own microphone switch.
enum MeetingKind { meet, teams, zoom, other }

enum MeetingControl { mute, camera, hand, leave }

typedef Meeting = ({String bundleId, String name, MeetingKind kind});
typedef Media = ({String bundleId, String name});

/// The keys for a control, or null if that kind has none.
KeyCombo? meetingKeys(MeetingKind kind, MeetingControl control) {
  KeyCombo combo(String key, Set<KeyModifier> modifiers) =>
      KeyCombo(keyCode: macKeys[key]!, keyLabel: key, modifiers: modifiers);
  const cmd = {KeyModifier.command}, shift = {KeyModifier.shift, KeyModifier.command};
  return switch ((kind, control)) {
    (MeetingKind.meet, MeetingControl.mute) => combo('D', cmd),
    (MeetingKind.meet, MeetingControl.camera) => combo('E', cmd),
    (MeetingKind.meet, MeetingControl.hand) => combo('H', const {KeyModifier.control, KeyModifier.command}),
    // Meet has no shortcut for it, but closing its tab leaves.
    (MeetingKind.meet, MeetingControl.leave) => combo('W', cmd),
    (MeetingKind.teams, MeetingControl.mute) => combo('M', shift),
    (MeetingKind.teams, MeetingControl.camera) => combo('O', shift),
    (MeetingKind.teams, MeetingControl.hand) => combo('K', shift),
    (MeetingKind.teams, MeetingControl.leave) => combo('H', shift),
    (MeetingKind.zoom, MeetingControl.mute) => combo('A', shift),
    (MeetingKind.zoom, MeetingControl.camera) => combo('V', shift),
    (MeetingKind.zoom, MeetingControl.hand) => combo('Y', const {KeyModifier.option}),
    // Its Cmd+W closes whatever window is in front, which may not be the meeting.
    (MeetingKind.zoom, MeetingControl.leave) || (MeetingKind.other, _) => null,
  };
}

/// The window that the keys have to go to. Meet is a tab among others, where
/// the same keys mean something else.
String? meetingWindow(MeetingKind kind) => kind == MeetingKind.meet ? _meetTitle : null;
const _meetTitle = r'^(\(\d+\) )?Meet\s*[-–—:]';

/// Finds out which app is in a meeting and which one plays something, from who
/// uses the microphone and who makes sound.
class LiveControls {
  LiveControls(this.mac, {required this.isOpen, required this.onChanged, this.now = DateTime.now});

  final MacActions mac;
  final bool Function(String bundleId) isOpen;
  final VoidCallback onChanged;
  final DateTime Function() now;

  static const pause = Duration(seconds: 2);

  /// The controls stay this long after the sound stops, or a pause could not
  /// be undone from the phone.
  static const keepMedia = Duration(minutes: 5);

  /// Apps in which using the microphone means being in a call. Not just any
  /// app: dictation and note takers listen too.
  static const _callApps = {
    'com.microsoft.teams2': MeetingKind.teams,
    'com.microsoft.teams': MeetingKind.teams,
    'us.zoom.xos': MeetingKind.zoom,
    'com.tinyspeck.slackmacgap': MeetingKind.other,
    'com.hnc.Discord': MeetingKind.other,
    'com.apple.FaceTime': MeetingKind.other,
    'com.cisco.webexmeetingsapp': MeetingKind.other,
    'Cisco-Systems.Spark': MeetingKind.other,
    'net.whatsapp.WhatsApp': MeetingKind.other,
  };
  static const _browsers = {
    'com.google.Chrome', 'company.thebrowser.dia', 'company.thebrowser.Browser', 'com.apple.Safari',
    'com.microsoft.edgemac', 'com.brave.Browser', 'org.mozilla.firefox', 'com.vivaldi.Vivaldi', 'com.operasoftware.Opera',
  };

  Meeting? get meeting => _meeting;
  Meeting? _meeting;
  Media? get media => _media;
  Media? _media;

  DateTime? _heardAt;
  var _quietRounds = 0;

  /// Who used what the last time. A single short use, such as the sound of a
  /// notification, is nothing to show controls for.
  var _recordedBefore = const <String>{}, _playedBefore = const <String>{};

  Timer? _timer;
  var _asking = false, _disposed = false;

  bool get enabled => _enabled;
  var _enabled = true;
  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    if (!value) _set(null, null);
    _update();
  }

  /// Whether somebody can see the controls.
  bool get watching => _watching;
  var _watching = false;
  set watching(bool value) {
    if (value == _watching) return;
    _watching = value;
    _update();
  }

  bool get _on => _watching && _enabled && !_disposed;

  void _update() {
    _timer?.cancel();
    if (_on) unawaited(_look());
  }

  Future<void> _look() async {
    if (_asking) return;
    _asking = true;
    try {
      final apps = await mac.audioApps();
      if (_on) _take(apps);
    } catch (e) {
      debugPrint('no audio apps: $e');
    } finally {
      _asking = false;
    }
    if (!_on) return;
    _timer?.cancel();
    _timer = Timer(pause, _look);
  }

  void _take(List<AudioApp> apps) {
    final meeting = _findMeeting(apps);
    final media = _findMedia(apps, meeting);
    _recordedBefore = {for (final a in apps) if (a.recording) a.bundleId};
    _playedBefore = {for (final a in apps) if (a.playing) a.bundleId};
    _set(meeting, media);
  }

  void _set(Meeting? meeting, Media? media) {
    if (meeting == _meeting && media == _media) return;
    _meeting = meeting;
    _media = media;
    onChanged();
  }

  Meeting? _findMeeting(List<AudioApp> apps) {
    if (_meeting case final current?) {
      final app = apps.where((a) => a.bundleId == current.bundleId).firstOrNull;
      // Some apps let go of the microphone while muted. A browser can make
      // sound for other reasons, so there only the microphone counts.
      final there = app != null && (app.recording || app.playing && _callApps.containsKey(app.bundleId));
      _quietRounds = there ? 0 : _quietRounds + 1;
      if (_quietRounds < 2) {
        return current.kind == MeetingKind.other && app != null
            ? (bundleId: current.bundleId, name: current.name, kind: _kindOf(app))
            : current;
      }
    }
    _quietRounds = 0;
    for (final a in apps) {
      final calls = _callApps.containsKey(a.bundleId) || _browsers.contains(a.bundleId);
      if (calls && a.recording && _recordedBefore.contains(a.bundleId)) {
        return (bundleId: a.bundleId, name: a.name, kind: _kindOf(a));
      }
    }
    return null;
  }

  static MeetingKind _kindOf(AudioApp app) =>
      _callApps[app.bundleId] ?? (app.windowTitles.any(RegExp(_meetTitle).hasMatch) ? MeetingKind.meet : MeetingKind.other);

  Media? _findMedia(List<AudioApp> apps, Meeting? meeting) {
    bool plays(AudioApp a) =>
        a.playing && !a.recording && a.bundleId != meeting?.bundleId && a.bundleId != ownBundleId;
    final playing = apps.where(plays), current = _media;
    final found = playing.where((a) => a.bundleId == current?.bundleId).firstOrNull ??
        playing.where((a) => _playedBefore.contains(a.bundleId)).firstOrNull;
    if (found != null) {
      _heardAt = now();
      return (bundleId: found.bundleId, name: found.name);
    }
    if (current == null || current.bundleId == meeting?.bundleId || !isOpen(current.bundleId)) return null;
    final quiet = now().difference(_heardAt!);
    return quiet.isNegative || quiet >= keepMedia ? null : current;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}

/// The page that comes after the user's own while there is something to
/// control. At the end, so that no button of theirs ever moves for it. One
/// page for both, or a song that ends would take the meeting from under a
/// finger. Null when there is nothing.
///
/// Its ids are negative: those of the user's deck never are.
ConfigPage? livePage(Meeting? meeting, Media? media) {
  if (meeting == null && media == null) return null;
  DeckButton button(int id, ButtonAction action) {
    final look = defaultLook(action);
    return DeckButton(id: id, label: look.label, glyph: look.glyph, action: action);
  }

  return ConfigPage(id: -1, name: meeting == null ? 'Media' : 'Meeting', blocks: [
    if (meeting != null) ...[
      ConfigBlock(id: -10, size: BlockSize.wide, buttons: [button(-11, OpenApp(meeting.bundleId, name: meeting.name))]),
      ConfigBlock(id: -12, size: BlockSize.wide, buttons: [button(-13, const ShowWidget(WidgetKind.microphone))]),
      if (meeting.kind != MeetingKind.other)
        ConfigBlock(id: -14, size: BlockSize.panel, buttons: [
          for (final c in MeetingControl.values)
            if (meetingKeys(meeting.kind, c) == null)
              null
            else
              button(-15 - c.index, ControlMeeting(meeting.bundleId, meeting.kind, c)),
        ]),
    ],
    if (media != null) ...[
      ConfigBlock(id: -20, size: BlockSize.wide, buttons: [button(-21, OpenApp(media.bundleId, name: media.name))]),
      ConfigBlock(id: -22, size: BlockSize.wide, buttons: [button(-23, const RunCommand(SystemCommand.playPause))]),
      ConfigBlock(id: -24, size: BlockSize.panel, buttons: [
        for (final (i, command) in const [
          SystemCommand.previous,
          SystemCommand.next,
          SystemCommand.volumeDown,
          SystemCommand.volumeUp,
        ].indexed)
          button(-25 - i, RunCommand(command)),
      ]),
    ],
  ]);
}
