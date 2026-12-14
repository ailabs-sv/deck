import 'dart:io';

import 'package:deck/src/fake_deck.dart';
import 'package:deck/src/theme_choice.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  testWidgets('the deck without a Mac can be tried for real', (tester) async {
    recordHaptics();
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = upright;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(FakeDeckApp(theme: ThemeChoice(File('/dev/null/theme'), ThemeMode.dark)));
    await wait(tester, 200);

    // Across pages.
    final finger = await tester.startGesture(tester.getCenter(button(1)));
    await wait(tester, 420);
    await finger.moveTo(const Offset(385, 300));
    await wait(tester, 1100);
    final target = tester.getRect(button(51));
    await finger.moveTo(target.center);
    await finger.up();
    await wait(tester, 800);
    expect(tester.getRect(button(1)), rectMoreOrLessEquals(target, epsilon: .1));

    await tester.tap(find.text('MacBook'));
    await wait(tester, 300);
    await tester.tap(find.bySemanticsLabel('Orange'));
    await wait(tester, 400);
    expect(
      DeckColors.of(tester.element(find.byType(PageView))).accent,
      DeckColors.shade(DeckAccent.orange, Brightness.dark),
    );
    await tester.tapAt(const Offset(200, 800));
    await wait(tester, 300);

    await tester.tap(find.text('System'));
    await wait(tester, 500);
    DeckReading reading(int id) => tester.widget<KeyFace>(inButton(id, find.byType(KeyFace))).reading!;
    final before = reading(100), mic = reading(105).on!;
    await tester.tap(button(105));
    await wait(tester, 1200);
    expect(reading(105).on, !mic);
    expect(reading(100), isNot(before));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
