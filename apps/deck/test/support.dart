import 'dart:io';
import 'dart:ui' as ui;

import 'package:deck/src/app.dart';
import 'package:deck/src/deck_button.dart';
import 'package:deck/src/theme_choice.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const upright = Size(393, 873), sideways = Size(873, 393);
const ms = Duration(milliseconds: 1);

Future<void> show(
  WidgetTester tester,
  DeckController deck, {
  Size size = upright,
  ThemeChoice? theme,
  ThemeMode mode = ThemeMode.dark,
  Rect? camera,
  EdgeInsets padding = EdgeInsets.zero,
  bool still = false,
  double pixels = 1,
}) async {
  tester.view
    ..devicePixelRatio = pixels
    ..physicalSize = size * pixels
    ..padding = FakeViewPadding(left: padding.left, top: padding.top, right: padding.right, bottom: padding.bottom)
    ..displayFeatures = [
      if (camera != null)
        ui.DisplayFeature(
          bounds: camera,
          type: ui.DisplayFeatureType.cutout,
          state: ui.DisplayFeatureState.unknown,
        ),
    ];
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    DeckApp(controller: deck, theme: theme ?? ThemeChoice(File('/dev/null/theme'), mode)),
  );
  await tester.pump();
}

/// Several frames, because an animation starts counting at its first one.
Future<void> wait(WidgetTester tester, int milliseconds) async {
  await tester.pump();
  for (var done = 0; done < milliseconds; done += 20) {
    await tester.pump(ms * 20);
  }
}

/// Every haptic from now on.
List<String> recordHaptics() {
  final haptics = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add('${call.arguments}');
      return null;
    },
  );
  return haptics;
}

Finder button(int id) => find.byWidgetPredicate((w) => w is DeckButton && w.deckKey.id == id);
Finder inButton(int id, Finder what) => find.descendant(of: button(id), matching: what);

/// What the Mac makes of a move: both spots trade what is in them.
DeckLayout swapped(DeckLayout layout, int keyId, int block, int index) {
  final moving = layout.keys.firstWhere((k) => k.id == keyId);
  final there = layout.pages.expand((p) => p.blocks).firstWhere((b) => b.id == block).keys[index];
  return DeckLayout(accent: layout.accent, pages: [
    for (final p in layout.pages)
      DeckPage(name: p.name, blocks: [
        for (final b in p.blocks)
          DeckBlock(id: b.id, size: b.size, keys: [
            for (final (i, k) in b.keys.indexed) b.id == block && i == index ? moving : k?.id == keyId ? there : k,
          ]),
      ]),
  ]);
}

/// Moves buttons like the real Mac: first the new layout, then the answer.
class MovingDeck extends FakeDeckController {
  MovingDeck({super.layout, super.status});

  @override
  Future<PressStatus> move(int keyId, {required int block, required int index}) async {
    final answer = await super.move(keyId, block: block, index: index);
    if (answer == PressStatus.ok) update(() => layout = swapped(layout, keyId, block, index));
    return answer;
  }
}

/// The held button as it is drawn above the pages.
final heldFace = find.descendant(
  of: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_HeldFace'),
  matching: find.byType(KeyFace),
);
