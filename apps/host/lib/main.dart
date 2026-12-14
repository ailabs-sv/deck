import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:deck_link/deck_link.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:mac_actions/mac_actions.dart';
import 'package:material_ui/material_ui.dart';

import 'cli_agent_usage.dart';
import 'config_store.dart';
import 'deck_editor.dart';
import 'fake.dart';
import 'readings.dart';
import 'serve.dart';
import 'settings.dart';
import 'site_icons.dart';
import 'ui/editor_screen.dart';
import 'ui/theme.dart';

const _fake = bool.fromEnvironment('FAKE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final mac = _fake ? DemoMacActions() : createMacActions();
  final link = _fake ? demoLink() : createHostLink();
  unawaited(mac.preventAppNap());

  final support = '${Platform.environment['HOME']}/Library/Application Support';
  final directory = Directory('$support/Deck${_fake ? ' (fake)' : ''}');
  final editor = await DeckEditor.open(
    mac,
    ConfigStore(directory),
    readings: Readings(mac, agents: _fake ? DemoAgentUsage() : CliAgentUsage(), ring: _ring),
    openSettings: _openSettings,
    sites: SiteIcons(Directory('${directory.path}/site-icons')),
  );
  final settings = Settings(directory);
  void liveChanged() => editor.live.enabled = settings.live.value;
  settings.live.addListener(liveChanged);
  liveChanged();

  AppLifecycleListener(
    onResume: editor.refresh,
    // Hidden also means: closed, minimised, or behind other windows.
    onStateChange: (state) => editor.readings.windowVisible =
        state == AppLifecycleState.resumed || state == AppLifecycleState.inactive,
    // Cmd+Q right after typing must not lose the last edit.
    onExitRequested: () async {
      await editor.flush();
      await editor.readings.release();
      return AppExitResponse.exit;
    },
  );
  runApp(DeckHostApp(editor: editor, linkStatus: link.status, settings: settings));

  await serve(editor, link, hostName: await _computerName());
}

void _ring() => unawaited(Process.run('/usr/bin/afplay', ['/System/Library/Sounds/Glass.aiff'])
    .then((_) {}, onError: (Object e) => debugPrint('no sound: $e')));

Future<bool> _openSettings(String url) async => (await Process.run('/usr/bin/open', [url])).exitCode == 0;

/// The name from System Settings, such as "Ana’s MacBook Pro".
Future<String> _computerName() async {
  try {
    final result = await Process.run('/usr/sbin/scutil', ['--get', 'ComputerName']);
    final name = (result.stdout as String).trim();
    if (name.isNotEmpty) return name;
  } catch (e) {
    debugPrint('no computer name: $e');
  }
  return Platform.localHostname;
}

class DeckHostApp extends StatelessWidget {
  const DeckHostApp({super.key, required this.editor, required this.linkStatus, required this.settings});

  final DeckEditor editor;
  final ValueListenable<LinkStatus> linkStatus;
  final Settings settings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([settings.theme, editor.accent]),
        builder: (context, _) => MaterialApp(
          title: 'Deck',
          debugShowCheckedModeBanner: false,
          theme: editorTheme(Brightness.light, editor.accent.value),
          darkTheme: editorTheme(Brightness.dark, editor.accent.value),
          themeMode: settings.theme.value,
          themeAnimationDuration: DeckMotion.fade,
          home: EditorScreen(
            editor: editor,
            linkStatus: linkStatus,
            settings: settings,
          ),
        ),
      );
}
