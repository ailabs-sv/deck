import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

enum KeyModifier { command, shift, option, control }

/// A keyboard shortcut. [keyCode] is a macOS virtual key code (kVK_*), which
/// names a physical key position; [keyLabel] is what to show the user.
@immutable
class KeyCombo {
  const KeyCombo({required this.keyCode, required this.keyLabel, this.modifiers = const {}});

  final int keyCode;
  final String keyLabel;
  final Set<KeyModifier> modifiers;

  static const copy = KeyCombo(keyCode: 0x08, keyLabel: 'C', modifiers: {KeyModifier.command});
  static const paste = KeyCombo(keyCode: 0x09, keyLabel: 'V', modifiers: {KeyModifier.command});

  /// Cmd+Shift+4, the area screenshot.
  static const screenshot =
      KeyCombo(keyCode: 0x15, keyLabel: '4', modifiers: {KeyModifier.command, KeyModifier.shift});

  /// For example "⇧⌘4", in the order macOS menus use.
  String get display => [
        if (modifiers.contains(KeyModifier.control)) '⌃',
        if (modifiers.contains(KeyModifier.option)) '⌥',
        if (modifiers.contains(KeyModifier.shift)) '⇧',
        if (modifiers.contains(KeyModifier.command)) '⌘',
        keyLabel,
      ].join();

  Map<String, Object?> toJson() =>
      {'keyCode': keyCode, 'keyLabel': keyLabel, 'modifiers': [for (final m in modifiers) m.name]};
  factory KeyCombo.fromJson(Map<String, Object?> j) => KeyCombo(
        keyCode: j['keyCode']! as int,
        keyLabel: j['keyLabel']! as String,
        modifiers: {for (final m in j['modifiers']! as List) KeyModifier.values.byName(m as String)},
      );

  @override
  bool operator ==(Object other) =>
      other is KeyCombo &&
      other.keyCode == keyCode &&
      other.keyLabel == keyLabel &&
      setEquals(other.modifiers, modifiers);
  @override
  int get hashCode => Object.hash(keyCode, keyLabel, Object.hashAllUnordered(modifiers));
}

@immutable
class MacApp {
  const MacApp({required this.bundleId, required this.name, required this.path});
  final String bundleId;
  final String name;
  final String path;
}

/// Which apps are open right now, by bundle id.
@immutable
class OpenApps {
  const OpenApps({this.running = const {}, this.active});

  static const none = OpenApps();

  /// Apps with a Dock icon only, not background helpers.
  final Set<String> running;

  /// The app in front. Not always in [running]: it can be a helper.
  final String? active;

  @override
  bool operator ==(Object other) =>
      other is OpenApps && other.active == active && setEquals(other.running, running);
  @override
  int get hashCode => Object.hash(active, Object.hashAllUnordered(running));
}

/// [cannotMove]: the app opened, but its window stayed where it was, because
/// it is full screen or the app does not let others move it.
enum MacActionResult { ok, appNotFound, needsPermission, failed, cannotMove }

/// A monitor. [frame] is in points, y down, as in System Settings.
@immutable
class MacDisplay {
  const MacDisplay({required this.id, required this.name, required this.frame});

  /// Instead of an id: the one after the monitor that the window is on.
  static const other = -1;
  final int id;
  final String name;
  final Rect frame;

  @override
  bool operator ==(Object other) => other is MacDisplay && other.id == id && other.name == name && other.frame == frame;
  @override
  int get hashCode => Object.hash(id, name, frame);
}

/// An app that makes sound or listens to the microphone right now.
@immutable
class AudioApp {
  const AudioApp({
    required this.bundleId,
    required this.name,
    this.playing = false,
    this.recording = false,
    this.windowTitles = const [],
  });

  final String bundleId, name;
  final bool playing, recording;

  /// Only while [recording], and only with the Accessibility permission. These
  /// can be private, so they must not leave the Mac.
  final List<String> windowTitles;
}

/// How the Mac is doing at one moment. Null is "this Mac has none".
@immutable
class SystemStats {
  const SystemStats({
    required this.cpu,
    required this.cores,
    required this.memoryUsed,
    required this.memoryTotal,
    required this.diskFree,
    required this.diskTotal,
    required this.networkIn,
    required this.networkOut,
    this.battery,
    this.charging = false,
    this.minutesLeft,
    this.volume,
    this.muted = false,
    this.micMuted,
  });

  /// 0 to 1 over all cores, since the last time it was asked.
  final double cpu;
  final int cores;

  /// Bytes. Used is what Activity Monitor calls "Memory Used".
  final int memoryUsed, memoryTotal;

  /// Bytes on the startup disk. Free is what Finder says, so it counts space
  /// that macOS can clear by itself.
  final int diskFree, diskTotal;

  /// Bytes since the Mac started, over all real network interfaces.
  final int networkIn, networkOut;

  /// 0 to 1.
  final double? battery;
  final bool charging;

  /// Until empty, or until full while [charging]. Null while macOS is guessing.
  final int? minutesLeft;

  /// Of the current output, 0 to 1. Null if it has no volume of its own.
  final double? volume;
  final bool muted;

  /// Null without a microphone.
  final bool? micMuted;
}

/// Things the keyboard's top row does, and the like.
enum SystemCommand { playPause, next, previous, volumeUp, volumeDown, mute, displayOff }

abstract interface class MacActions {
  /// Apps a person would recognise, sorted by name, one entry per bundle id.
  Future<List<MacApp>> listApps();

  /// The app's real icon as a square PNG, or null if the app is gone.
  Future<Uint8List?> appIcon(String bundleId, {int size = 128});

  /// The icon of a website, in any format macOS can read, drawn as a square PNG
  /// in the shape of an app icon. Null if it is no picture.
  Future<Uint8List?> siteTile(Uint8List image, {int size = 128});

  /// The open apps now, then again on every change. Needs no permission.
  Stream<OpenApps> watchOpenApps();

  /// Launches the app, or brings it to the front with its windows if running.
  /// With [display], which can be [MacDisplay.other], its front window then
  /// moves there, which needs the
  /// Accessibility permission. Answers within 4 seconds.
  Future<MacActionResult> openApp(String bundleId, {int? display});

  /// The monitors now, then again on every change. The main one first.
  Stream<List<MacDisplay>> watchDisplays();

  Future<SystemStats> systemStats();

  /// Keeps the Mac and its screens awake until switched off, or until this app
  /// quits or crashes.
  Future<void> keepAwake(bool on);

  Future<MacActionResult> runCommand(SystemCommand command);

  /// [MacActionResult.failed] without a microphone.
  Future<MacActionResult> setMicMuted(bool muted);

  /// Whether macOS starts this app when the user logs in.
  Future<bool> opensAtLogin();

  /// Returns what it is afterwards: the user can forbid it in System Settings.
  Future<bool> setOpensAtLogin(bool on);

  /// http and https only; anything else is [MacActionResult.failed].
  Future<MacActionResult> openUrl(String url);

  /// Types the shortcut into whatever app is in front.
  /// [MacActionResult.needsPermission] without the Accessibility permission.
  Future<MacActionResult> sendKeys(KeyCombo combo);

  /// Brings a running app to the front, types the shortcut into it, and then
  /// brings back the app that was there. With [windowTitle], a regular
  /// expression, it goes to the window with such a title, and nothing is typed
  /// ([MacActionResult.failed]) when there is none.
  Future<MacActionResult> sendKeysTo(String bundleId, KeyCombo combo, {String? windowTitle});

  /// Apps with a Dock icon that use sound right now. Needs no permission.
  /// Empty before macOS 14.2.
  Future<List<AudioApp>> audioApps();

  Future<bool> hasAccessibility();

  /// Shows the macOS prompt and opens the right page of System Settings.
  Future<void> requestAccessibility();

  /// Captures the next shortcut pressed in our own window and swallows it, so
  /// recording Cmd+Q does not quit. Null if cancelled with Escape.
  Future<KeyCombo?> recordCombo();
  Future<void> cancelRecording();

  /// Stops macOS slowing this app down while it is in the background.
  Future<void> preventAppNap();
}
