import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'api.dart';

/// In-memory stand-in for tests and UI work. Records every call in [calls].
class FakeMacActions implements MacActions {
  final calls = <String>[];
  bool accessibility = true;
  KeyCombo? nextRecording = const KeyCombo(keyCode: 0x01, keyLabel: 'S', modifiers: {KeyModifier.command});

  /// A 1x1 PNG.
  static final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

  List<MacApp> apps = const [
    MacApp(bundleId: 'com.apple.finder', name: 'Finder', path: '/System/Library/CoreServices/Finder.app'),
    MacApp(bundleId: 'com.apple.Notes', name: 'Notes', path: '/System/Applications/Notes.app'),
    MacApp(bundleId: 'com.apple.Safari', name: 'Safari', path: '/Applications/Safari.app'),
  ];

  final _openApps = StreamController<OpenApps>.broadcast();
  OpenApps _lastOpen = OpenApps.none;
  OpenApps get openApps => _lastOpen;
  set openApps(OpenApps value) {
    _lastOpen = value;
    _openApps.add(value);
  }

  @override
  Stream<OpenApps> watchOpenApps() async* {
    yield _lastOpen;
    yield* _openApps.stream;
  }

  final _displays = StreamController<List<MacDisplay>>.broadcast();
  List<MacDisplay> _lastDisplays = const [
    MacDisplay(id: 1, name: 'Studio Display', frame: Rect.fromLTWH(0, 0, 2048, 1152)),
    MacDisplay(id: 2, name: 'Built-in Display', frame: Rect.fromLTWH(2048, 300, 1512, 982)),
  ];
  List<MacDisplay> get displays => _lastDisplays;
  set displays(List<MacDisplay> value) {
    _lastDisplays = value;
    _displays.add(value);
  }

  @override
  Stream<List<MacDisplay>> watchDisplays() async* {
    yield _lastDisplays;
    yield* _displays.stream;
  }

  static const _gb = 1 << 30;
  bool? micMuted = false;
  SystemStats? nextStats;

  @override
  Future<SystemStats> systemStats() async =>
      nextStats ??
      SystemStats(
        cpu: .42,
        cores: 12,
        memoryUsed: 15 * _gb,
        memoryTotal: 24 * _gb,
        diskFree: 212 * _gb,
        diskTotal: 494 * _gb,
        networkIn: 0,
        networkOut: 0,
        battery: .8,
        charging: true,
        volume: .5,
        micMuted: micMuted,
      );

  bool awake = false, atLogin = false;

  @override
  Future<void> keepAwake(bool on) async {
    calls.add('keepAwake $on');
    awake = on;
  }

  @override
  Future<MacActionResult> runCommand(SystemCommand command) async {
    calls.add('runCommand ${command.name}');
    return MacActionResult.ok;
  }

  @override
  Future<MacActionResult> setMicMuted(bool muted) async {
    calls.add('setMicMuted $muted');
    if (micMuted == null) return MacActionResult.failed;
    micMuted = muted;
    return MacActionResult.ok;
  }

  @override
  Future<bool> opensAtLogin() async => atLogin;
  @override
  Future<bool> setOpensAtLogin(bool on) async => atLogin = on;

  @override
  Future<List<MacApp>> listApps() async => apps;
  @override
  Future<Uint8List?> appIcon(String bundleId, {int size = 128}) async =>
      apps.any((a) => a.bundleId == bundleId) ? pixel : null;
  @override
  Future<Uint8List?> siteTile(Uint8List image, {int size = 128}) async => image.isEmpty ? null : pixel;
  @override
  Future<MacActionResult> openApp(String bundleId, {int? display}) async {
    calls.add('openApp $bundleId${display == null ? '' : ' on $display'}');
    if (!apps.any((a) => a.bundleId == bundleId)) return MacActionResult.appNotFound;
    openApps = OpenApps(running: {..._lastOpen.running, bundleId}, active: bundleId);
    return MacActionResult.ok;
  }

  @override
  Future<MacActionResult> openUrl(String url) async {
    calls.add('openUrl $url');
    return url.startsWith(RegExp('https?://')) ? MacActionResult.ok : MacActionResult.failed;
  }

  @override
  Future<MacActionResult> sendKeys(KeyCombo combo) async {
    calls.add('sendKeys ${combo.display}');
    return accessibility ? MacActionResult.ok : MacActionResult.needsPermission;
  }

  @override
  Future<MacActionResult> sendKeysTo(String bundleId, KeyCombo combo, {String? windowTitle}) async {
    calls.add('sendKeysTo $bundleId ${combo.display}');
    return accessibility ? MacActionResult.ok : MacActionResult.needsPermission;
  }

  List<AudioApp> audio = const [];
  @override
  Future<List<AudioApp>> audioApps() async => audio;

  @override
  Future<bool> hasAccessibility() async => accessibility;
  @override
  Future<void> requestAccessibility() async => calls.add('requestAccessibility');
  @override
  Future<KeyCombo?> recordCombo() async => nextRecording;
  @override
  Future<void> cancelRecording() async => calls.add('cancelRecording');
  @override
  Future<void> preventAppNap() async => calls.add('preventAppNap');
}
