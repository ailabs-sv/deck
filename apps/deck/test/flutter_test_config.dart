import 'dart:async';
import 'dart:io';

import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// With the real font, so that tests can tell whether a text fits.
Future<void> testExecutable(FutureOr<void> Function() main) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final font = File('../../packages/deck_ui/fonts/Figtree.ttf').readAsBytes().then(ByteData.sublistView);
  await (FontLoader(DeckColors.fontFamily)..addFont(font)).load();
  await main();
}
