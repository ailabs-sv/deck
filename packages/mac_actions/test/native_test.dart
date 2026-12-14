import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('mac_actions');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final mac = createMacActions();
  late MethodCall call;

  void answer(Object? Function() reply) =>
      messenger.setMockMethodCallHandler(channel, (received) async {
        call = received;
        return reply();
      });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('listApps reads the maps Swift sends', () async {
    answer(() => [
          {'bundleId': 'com.apple.Notes', 'name': 'Notes', 'path': '/System/Applications/Notes.app'},
        ]);
    final app = (await mac.listApps()).single;
    expect((app.bundleId, app.name, app.path),
        ('com.apple.Notes', 'Notes', '/System/Applications/Notes.app'));
  });

  test('appIcon passes the size and gives null for a missing app', () async {
    answer(() => null);
    expect(await mac.appIcon('gone.app', size: 64), isNull);
    expect(call.arguments, {'bundleId': 'gone.app', 'size': 64});
  });

  test('every result Swift can send is understood', () async {
    for (final result in MacActionResult.values) {
      answer(() => result.name);
      expect(await mac.openApp('a.b'), result);
      expect(await mac.openUrl('https://example.com'), result);
      expect(await mac.sendKeys(KeyCombo.copy), result);
      expect(await mac.openApp('a.b', display: 2), result);
      expect(await mac.runCommand(SystemCommand.mute), result);
      expect(await mac.setMicMuted(true), result);
    }
  });

  test('a native error is a failed action, not an exception', () async {
    answer(() => throw PlatformException(code: 'bad-arguments'));
    expect(await mac.openApp('a.b'), MacActionResult.failed);
  });

  test('openApp with a display is another method', () async {
    answer(() => 'ok');
    await mac.openApp('a.b');
    expect((call.method, call.arguments), ('openApp', 'a.b'));
    await mac.openApp('a.b', display: 7);
    expect((call.method, call.arguments['bundleId'], call.arguments['display']), ('openAppOnDisplay', 'a.b', 7));
  });

  test('keys for one app, and the apps that use sound', () async {
    answer(() => 'ok');
    expect(await mac.sendKeysTo('a.b', KeyCombo.copy, windowTitle: '^Meet'), MacActionResult.ok);
    expect(call.method, 'sendKeysTo');
    expect(call.arguments, {'bundleId': 'a.b', 'combo': KeyCombo.copy.toJson(), 'windowTitle': '^Meet'});
    answer(() => [
          {'bundleId': 'a.b', 'name': 'A', 'playing': true, 'recording': false, 'windowTitles': <String>[]},
        ]);
    final app = (await mac.audioApps()).single;
    expect((app.bundleId, app.name, app.playing, app.recording, app.windowTitles.length), ('a.b', 'A', true, false, 0));
  });

  test('commands and switches send plain values', () async {
    answer(() => 'ok');
    for (final command in SystemCommand.values) {
      await mac.runCommand(command);
      expect((call.method, call.arguments), ('runCommand', command.name));
    }
    await mac.setMicMuted(true);
    expect((call.method, call.arguments), ('setMicMuted', true));
    answer(() => null);
    await mac.keepAwake(false);
    expect((call.method, call.arguments), ('keepAwake', false));
  });

  test('opening at login gives what it is afterwards', () async {
    answer(() => false);
    expect(await mac.opensAtLogin(), isFalse);
    expect(await mac.setOpensAtLogin(true), isFalse);
    expect((call.method, call.arguments), ('setOpensAtLogin', true));
  });

  // Swift leaves out what the Mac does not have.
  const desktop = {
    'cpu': 0.0,
    'cores': 12,
    'memoryUsed': 15 << 30,
    'memoryTotal': 24 << 30,
    'diskFree': 200000000000,
    'diskTotal': 494000000000,
    'networkIn': 1 << 40,
    'networkOut': 5,
    'muted': false,
  };

  test('systemStats reads a Mac with everything', () async {
    answer(() => {
          ...desktop,
          'battery': 1.0,
          'charging': true,
          'minutesLeft': 42,
          'volume': 0.5,
          'muted': true,
          'micMuted': false,
        });
    final stats = await mac.systemStats();
    expect((stats.cpu, stats.cores, stats.memoryUsed, stats.memoryTotal), (0.0, 12, 15 << 30, 24 << 30));
    expect((stats.diskFree, stats.diskTotal), (200000000000, 494000000000));
    expect((stats.networkIn, stats.networkOut), (1 << 40, 5));
    expect((stats.battery, stats.charging, stats.minutesLeft), (1.0, true, 42));
    expect((stats.volume, stats.muted, stats.micMuted), (0.5, true, false));
  });

  test('systemStats reads a Mac without battery, volume or microphone', () async {
    answer(() => desktop);
    final stats = await mac.systemStats();
    expect((stats.battery, stats.charging, stats.minutesLeft), (null, false, null));
    expect((stats.volume, stats.muted, stats.micMuted), (null, false, null));
  });

  test('watchDisplays reads the maps Swift sends', () async {
    const events = EventChannel('mac_actions/displays');
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, sink) => sink
          ..success([
            {'id': 3, 'name': 'LG', 'x': 0.0, 'y': 0.0, 'width': 2048.0, 'height': 1152.0},
            {'id': 1, 'name': 'LG 2', 'x': -1512.0, 'y': 170.5, 'width': 1512.0, 'height': 982.0},
          ])
          ..success(<Object?>[]),
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(events, null));
    expect(await mac.watchDisplays().take(2).toList(), [
      const [
        MacDisplay(id: 3, name: 'LG', frame: Rect.fromLTWH(0, 0, 2048, 1152)),
        MacDisplay(id: 1, name: 'LG 2', frame: Rect.fromLTWH(-1512, 170.5, 1512, 982)),
      ],
      const <MacDisplay>[],
    ]);
  });

  test('sendKeys sends the key code and modifiers', () async {
    answer(() => 'ok');
    await mac.sendKeys(KeyCombo.screenshot);
    expect(call.arguments, {
      'keyCode': 0x15,
      'keyLabel': '4',
      'modifiers': ['command', 'shift'],
    });
  });

  test('recordCombo reads a shortcut, and null when cancelled', () async {
    answer(() => {
          'keyCode': 0x0C,
          'keyLabel': 'Q',
          'modifiers': ['control', 'command'],
        });
    expect(
      await mac.recordCombo(),
      const KeyCombo(
        keyCode: 0x0C,
        keyLabel: 'Q',
        modifiers: {KeyModifier.command, KeyModifier.control},
      ),
    );
    answer(() => null);
    expect(await mac.recordCombo(), isNull);
  });

  test('watchOpenApps reads each state, also without an app in front', () async {
    const events = EventChannel('mac_actions/open_apps');
    var listeners = 0;
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          listeners++;
          sink.success({'running': ['a.b', 'c.d'], 'active': 'c.d'});
          sink.success({'running': <String>[], 'active': null});
        },
        onCancel: (_) => listeners--,
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(events, null));

    for (var round = 0; round < 2; round++) {
      expect(await mac.watchOpenApps().take(2).toList(),
          [const OpenApps(running: {'a.b', 'c.d'}, active: 'c.d'), OpenApps.none]);
      await pumpEventQueue();
      expect(listeners, 0);
    }
  });
}
