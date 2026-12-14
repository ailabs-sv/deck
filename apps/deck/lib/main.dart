import 'dart:async';

import 'package:deck_link/deck_link.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/fake_deck.dart';
import 'src/file_deck_cache.dart';
import 'src/theme_choice.dart';

const _fake = bool.fromEnvironment('FAKE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  final cache = await FileDeckCache.open();
  final theme = await ThemeChoice.load(cache.directory);
  if (_fake) return runApp(FakeDeckApp(theme: theme));

  final session = DeckSession(link: createPhoneLink(), cache: cache);
  await _startFromCache(session);
  runApp(DeckApp(controller: session, theme: theme));
}

/// Returns at the session's first notification, which it sends once the cached
/// page is loaded. Waiting for it keeps the first-run screen from flashing.
Future<void> _startFromCache(DeckSession session) async {
  final loaded = Completer<void>();
  void done() {
    if (!loaded.isCompleted) loaded.complete();
  }

  session.addListener(done);
  unawaited(session.start());
  await loaded.future;
  session.removeListener(done);
}
