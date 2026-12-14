import 'package:flutter/services.dart';

import 'api.dart';

/// The real implementation, backed by Swift.
MacActions createMacActions() => _NativeMacActions();

class _NativeMacActions implements MacActions {
  static const _channel = MethodChannel('mac_actions');
  static const _openApps = EventChannel('mac_actions/open_apps');
  static const _displays = EventChannel('mac_actions/displays');

  @override
  Future<List<MacApp>> listApps() async {
    final apps = await _channel.invokeListMethod<Map>('listApps');
    return [
      for (final app in apps!)
        MacApp(bundleId: app['bundleId'], name: app['name'], path: app['path']),
    ];
  }

  @override
  Future<Uint8List?> appIcon(String bundleId, {int size = 128}) =>
      _channel.invokeMethod('appIcon', {'bundleId': bundleId, 'size': size});

  @override
  Future<Uint8List?> siteTile(Uint8List image, {int size = 128}) =>
      _channel.invokeMethod('siteTile', {'image': image, 'size': size});

  /// One listener at a time: a second one takes over the channel.
  @override
  Stream<OpenApps> watchOpenApps() => _openApps.receiveBroadcastStream().map((event) {
        final state = event as Map;
        return OpenApps(running: {...(state['running'] as List).cast<String>()}, active: state['active']);
      });

  @override
  Future<MacActionResult> openApp(String bundleId, {int? display}) => display == null
      ? _run('openApp', bundleId)
      : _run('openAppOnDisplay', {'bundleId': bundleId, 'display': display});

  /// One listener at a time, as with [watchOpenApps].
  @override
  Stream<List<MacDisplay>> watchDisplays() => _displays.receiveBroadcastStream().map((event) => [
        for (final d in (event as List).cast<Map>())
          MacDisplay(id: d['id'], name: d['name'], frame: Rect.fromLTWH(d['x'], d['y'], d['width'], d['height'])),
      ]);

  @override
  Future<SystemStats> systemStats() async {
    final s = (await _channel.invokeMapMethod<String, Object?>('systemStats'))!;
    return SystemStats(
      cpu: s['cpu']! as double,
      cores: s['cores']! as int,
      memoryUsed: s['memoryUsed']! as int,
      memoryTotal: s['memoryTotal']! as int,
      diskFree: s['diskFree']! as int,
      diskTotal: s['diskTotal']! as int,
      networkIn: s['networkIn']! as int,
      networkOut: s['networkOut']! as int,
      battery: s['battery'] as double?,
      charging: s['charging'] == true,
      minutesLeft: s['minutesLeft'] as int?,
      volume: s['volume'] as double?,
      muted: s['muted'] == true,
      micMuted: s['micMuted'] as bool?,
    );
  }

  @override
  Future<void> keepAwake(bool on) => _channel.invokeMethod('keepAwake', on);

  @override
  Future<MacActionResult> runCommand(SystemCommand command) => _run('runCommand', command.name);

  @override
  Future<MacActionResult> setMicMuted(bool muted) => _run('setMicMuted', muted);

  @override
  Future<bool> opensAtLogin() async => (await _channel.invokeMethod<bool>('opensAtLogin'))!;

  @override
  Future<bool> setOpensAtLogin(bool on) async => (await _channel.invokeMethod<bool>('setOpensAtLogin', on))!;

  @override
  Future<MacActionResult> openUrl(String url) => _run('openUrl', url);

  @override
  Future<MacActionResult> sendKeys(KeyCombo combo) => _run('sendKeys', combo.toJson());

  @override
  Future<MacActionResult> sendKeysTo(String bundleId, KeyCombo combo, {String? windowTitle}) =>
      _run('sendKeysTo', {'bundleId': bundleId, 'combo': combo.toJson(), 'windowTitle': windowTitle});

  @override
  Future<List<AudioApp>> audioApps() async => [
        for (final app in (await _channel.invokeListMethod<Map>('audioApps'))!)
          AudioApp(
            bundleId: app['bundleId'],
            name: app['name'],
            playing: app['playing'],
            recording: app['recording'],
            windowTitles: (app['windowTitles'] as List).cast<String>(),
          ),
      ];

  @override
  Future<bool> hasAccessibility() async => (await _channel.invokeMethod<bool>('hasAccessibility'))!;

  @override
  Future<void> requestAccessibility() => _channel.invokeMethod('requestAccessibility');

  @override
  Future<KeyCombo?> recordCombo() async {
    final combo = await _channel.invokeMapMethod<String, Object?>('recordCombo');
    return combo == null ? null : KeyCombo.fromJson(combo);
  }

  @override
  Future<void> cancelRecording() => _channel.invokeMethod('cancelRecording');

  @override
  Future<void> preventAppNap() => _channel.invokeMethod('preventAppNap');

  Future<MacActionResult> _run(String method, Object arguments) async {
    try {
      final result = await _channel.invokeMethod<String>(method, arguments);
      return MacActionResult.values.byName(result!);
    } on PlatformException {
      return MacActionResult.failed;
    }
  }
}
