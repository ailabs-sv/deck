import 'dart:ui' as ui;

import 'package:deck/src/copy.dart';
import 'package:deck/src/deck_button.dart';
import 'package:deck/src/hold_layer.dart';
import 'package:deck/src/monitor_menu.dart';
import 'package:deck/src/page_view.dart';
import 'package:deck/src/spots.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Two pages more than fit next to each other, the last one with empty spots.
final threePages = DeckLayout(pages: [
  ...sampleLayout.pages,
  const DeckPage(name: 'Last', blocks: [
    DeckBlock(id: 150, size: BlockSize.panel, keys: [DeckKey(id: 60, label: 'Only'), null, null, null]),
  ]),
]);

Future<TestGesture> hold(WidgetTester tester, int id) async {
  final finger = await tester.startGesture(tester.getCenter(button(id)));
  await wait(tester, 420);
  return finger;
}

Hold held(WidgetTester tester) => tester.widget<HoldLayer>(find.byType(HoldLayer)).hold;
Finder monitor(String name) => find.bySemanticsLabel(Copy.openOn(name)).hitTestable();
Rect onPage(WidgetTester tester, int id) => tester.getRect(button(id));
Offset pageOffset(WidgetTester tester) => tester.getTopLeft(find.byType(PageView));
double scroll(WidgetTester tester) => tester.widget<PageView>(find.byType(PageView)).controller!.page!;

void main() {
  late List<String> haptics;
  setUp(() => haptics = recordHaptics());

  void isOver(WidgetTester tester) {
    expect(held(tester).away.value, isNull);
    expect(held(tester).drag.value, isNull);
    expect(heldFace, findsNothing);
    expect(tester.takeException(), isNull);
  }

  group('holding', () {
    testWidgets('a tap presses once, as soon as the finger is up', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      final finger = await tester.startGesture(tester.getCenter(button(1)));
      await tester.pump(ms * 340);
      await finger.up();
      expect(deck.pressed, [1]);
      await wait(tester, 800);
      expect(deck.pressed, [1]);
      isOver(tester);
    });

    testWidgets('a hold lifts the button and is never a press', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      final finger = await hold(tester, 15);
      expect(heldFace, findsOneWidget);
      expect(haptics, hasLength(2), reason: 'one for the touch, one for the lift');
      await wait(tester, 300);
      expect(tester.getRect(heldFace).width, greaterThan(onPage(tester, 15).width * 1.04));
      expect(find.byType(MonitorMenu).hitTestable(), findsNothing, reason: 'it opens no app');
      await finger.up();
      await wait(tester, 600);
      expect(deck.pressed, isEmpty);
      expect(deck.moves, isEmpty);
      isOver(tester);
    });

    testWidgets('a swipe still changes the page', (tester) async {
      await show(tester, FakeDeckController());
      final finger = await tester.startGesture(tester.getCenter(button(8)));
      for (var i = 0; i < 12; i++) {
        await finger.moveBy(const Offset(-20, 0));
        await tester.pump(ms * 40);
      }
      expect(heldFace, findsNothing);
      await finger.up();
      await wait(tester, 800);
      expect(scroll(tester), 1);
    });

    testWidgets('without a Mac nothing lifts', (tester) async {
      await show(tester, FakeDeckController(status: LinkStatus.searching));
      final finger = await hold(tester, 1);
      isOver(tester);
      await finger.up();
    });

    testWidgets('other fingers neither press nor swipe meanwhile', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      // This one is down before anything is lifted.
      final early = await tester.startGesture(tester.getCenter(button(20)), pointer: 7);
      final finger = await tester.startGesture(tester.getCenter(button(15)), pointer: 8);
      await wait(tester, 100);
      await early.moveBy(const Offset(0, 5));
      await wait(tester, 340);
      await tester.tap(button(16), pointer: 9, warnIfMissed: false);
      await tester.flingFrom(tester.getCenter(button(8)), const Offset(-250, 0), 1500, pointer: 10);
      await wait(tester, 500);
      expect(deck.pressed, isEmpty);
      expect(scroll(tester), 0);
      await early.up();
      await finger.up();
      await wait(tester, 600);
      expect(deck.pressed, isEmpty);
      isOver(tester);
      await tester.tap(button(16));
      expect(deck.pressed, [16]);
      await wait(tester, 2500);
    });

    testWidgets('a finger that was swiping cannot pull the page from under it', (tester) async {
      await show(tester, FakeDeckController());
      final other = await tester.startGesture(tester.getCenter(button(21)) + const Offset(0, 80), pointer: 7);
      final finger = await tester.startGesture(tester.getCenter(button(15)), pointer: 8);
      await wait(tester, 420);
      for (var i = 0; i < 10; i++) {
        await other.moveBy(const Offset(-25, 0));
        await tester.pump(ms * 16);
      }
      expect(scroll(tester), 0);
      await other.up();
      await wait(tester, 500);
      expect(scroll(tester), 0);
      await finger.up();
      await wait(tester, 600);
      isOver(tester);
    });
  });

  group('monitors', () {
    testWidgets('an app opens on the one that is tapped', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      final finger = await hold(tester, 2);
      await finger.up();
      await wait(tester, 500);
      final left = tester.getRect(monitor('Studio Display')), right = tester.getRect(monitor('Built-in Display'));
      expect(left.right, lessThan(right.left), reason: 'as they stand on the desk');
      expect(left.width, greaterThan(right.width));
      for (final r in [left, right]) {
        expect(r.shortestSide, greaterThanOrEqualTo(48));
      }
      await tester.tap(monitor('Built-in Display'));
      await wait(tester, 600);
      expect(deck.sentTo, [(2, 2)]);
      expect(deck.pressed, [2]);
      expect(monitor('Built-in Display'), findsNothing);
      isOver(tester);
    });

    testWidgets('the app in front is sent too, and shows when that is slow', (tester) async {
      final deck = FakeDeckController()
        ..latency = const Duration(seconds: 1)
        ..result = PressStatus.cannotMove;
      await show(tester, deck);
      await (await hold(tester, 1)).up();
      await wait(tester, 300);
      await tester.tap(monitor('Studio Display'));
      await wait(tester, 700);
      final opacity = tester.widget<Opacity>(inButton(1, find.descendant(of: find.byType(KeyFace), matching: find.byType(Opacity))).first).opacity;
      expect(opacity, lessThan(.95));
      await wait(tester, 700);
      expect(deck.sentTo, [(1, 1)]);
      expect(inButton(1, find.text("Can't move")), findsOneWidget);
      expect(find.text("That window can't move to another monitor"), findsOneWidget);
      await wait(tester, 4500);
    });

    testWidgets('coming to the front does not hide that the window stayed', (tester) async {
      final deck = FakeDeckController()
        ..latency = const Duration(milliseconds: 400)
        ..result = PressStatus.cannotMove;
      await show(tester, deck);
      await (await hold(tester, 3)).up();
      await wait(tester, 300);
      await tester.tap(monitor('Studio Display'));
      await wait(tester, 100);
      deck.update(() => deck.activity = const DeckActivity(running: {1, 3}, active: {3}));
      await wait(tester, 600);
      expect(inButton(3, find.text("Can't move")), findsOneWidget);
      await wait(tester, 4500);
    });

    for (final (name, close) in <(String, Future<void> Function(WidgetTester, FakeDeckController))>[
      ('a tap elsewhere', (tester, deck) => tester.tapAt(const Offset(200, 800))),
      ('losing the Mac', (tester, deck) async {
        deck.update(() => deck
          ..displays = const []
          ..status = LinkStatus.bluetoothOff);
      }),
      ('unplugging a monitor', (tester, deck) async => deck.update(() => deck.displays = [sampleDisplays.first])),
      ('an edit', (tester, deck) async => deck.update(() => deck.layout = swapped(deck.layout, 2, 104, 1))),
      ('turning the phone', (tester, deck) async => tester.view.physicalSize = sideways),
    ]) {
      testWidgets('$name closes the menu', (tester) async {
        final deck = FakeDeckController();
        await show(tester, deck);
        await (await hold(tester, 2)).up();
        await wait(tester, 300);
        expect(monitor('Studio Display'), findsOneWidget);
        await close(tester, deck);
        await wait(tester, 700);
        expect(find.byType(MonitorMenu), findsNothing);
        expect(deck.pressed, isEmpty);
        isOver(tester);
      });
    }

    testWidgets('with one monitor there is nothing to choose', (tester) async {
      final deck = FakeDeckController()..displays = [sampleDisplays.first];
      await show(tester, deck);
      final finger = await hold(tester, 1);
      expect(heldFace, findsOneWidget);
      expect(monitor('Studio Display'), findsNothing);
      await finger.up();
      await wait(tester, 400);
      isOver(tester);
    });

    testWidgets('the menu stays on the screen, for every button both ways', (tester) async {
      for (final size in [upright, sideways]) {
        final deck = FakeDeckController();
        await show(tester, deck, size: size);
        await wait(tester, 100);
        for (final id in [1, 2, 3, 6, 11, 14]) {
          await (await hold(tester, id)).up();
          await wait(tester, 300);
          for (final name in ['Studio Display', 'Built-in Display']) {
            final r = tester.getRect(monitor(name));
            expect((Offset.zero & size).expandToInclude(r), Offset.zero & size, reason: '$id $name');
            expect(r.overlaps(tester.getRect(heldFace)), isFalse, reason: '$id is behind its menu');
          }
          await tester.tapAt(const Offset(1, 1));
          await wait(tester, 500);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    test('any number of monitors can be touched', () {
      DeckDisplay at(int id, double x, double y, double w, double h) =>
          DeckDisplay(id: id, name: '$id', frame: Rect.fromLTWH(x, y, w, h));
      for (final room in const [Size(361, 800), Size(800, 361), Size(300, 280)]) {
        for (final displays in [
          [at(1, 0, 0, 1512, 982), at(2, -3840, -600, 3840, 2160)],
          [at(1, 0, 0, 5120, 1440), at(2, 5120, 400, 1080, 1920)],
          [at(1, 0, 0, 1920, 1080), at(2, 0, 0, 1920, 1080)],
          [for (var i = 0; i < 8; i++) at(i, i * 1920, 0, 1920, 1080)],
          [for (var i = 0; i < 6; i++) at(i, 0, i * 1080, 1920, 1080)],
        ]) {
          final map = MonitorMap.of(displays, room);
          expect(map.tiles, hasLength(displays.length));
          expect(map.size.width, lessThanOrEqualTo(room.width));
          expect(map.size.height, lessThanOrEqualTo(room.height));
          for (final (i, t) in map.tiles.indexed) {
            expect(t.shortestSide, greaterThanOrEqualTo(47.99));
            expect((Offset.zero & map.size).expandToInclude(t), Offset.zero & map.size);
            expect(map.tiles.skip(i + 1).any(t.overlaps), isFalse);
          }
        }
      }
    });

    testWidgets('without holding: an action for each monitor', (tester) async {
      final semantics = tester.ensureSemantics();
      final deck = FakeDeckController();
      await show(tester, deck);
      final node = tester.getSemantics(find.bySemanticsLabel('Cursor'));
      final actions = node.getSemanticsData().customSemanticsActionIds!.map(CustomSemanticsAction.getAction).toList();
      expect([for (final a in actions) a!.label], ['Open on Studio Display', 'Open on Built-in Display']);
      tester.binding.performSemanticsAction(SemanticsActionEvent(
        type: ui.SemanticsAction.customAction,
        viewId: tester.view.viewId,
        nodeId: node.id,
        arguments: CustomSemanticsAction.getIdentifier(actions.last!),
      ));
      await wait(tester, 300);
      expect(deck.sentTo, [(1, 2)]);
      expect(tester.getSemantics(find.bySemanticsLabel('Copy')).getSemanticsData().customSemanticsActionIds, isEmpty);
      semantics.dispose();
    });
  });

  group('dragging', () {
    testWidgets('onto another button: both trade places, with no flash back', (tester) async {
      final deck = MovingDeck();
      await show(tester, deck);
      final old15 = onPage(tester, 15), old5 = onPage(tester, 5);
      final finger = await hold(tester, 15);
      final target = old5.center;
      await finger.moveTo(target);
      await wait(tester, 200);
      expect(deck.moves, isEmpty);
      expect(tester.getCenter(heldFace), offsetMoreOrLessEquals(target, epsilon: .5));
      expect(held(tester).drag.value, (key: 15, block: 103, index: 2));
      await finger.up();
      expect(deck.moves, [(15, 103, 2)]);
      await tester.pump(ms * 20);
      expect(tester.getCenter(heldFace), offsetMoreOrLessEquals(target, epsilon: .5), reason: 'waits where it was dropped');
      var other = old5.center.dy;
      for (var i = 0; i < 24; i++) {
        await tester.pump(ms * 20);
        if (heldFace.evaluate().isNotEmpty) {
          expect(tester.getCenter(heldFace.first), offsetMoreOrLessEquals(target, epsilon: .5));
        }
        final now = onPage(tester, 5).center.dy;
        expect(now, greaterThanOrEqualTo(other), reason: 'the other one only ever goes the other way');
        other = now;
      }
      await wait(tester, 300);
      expect(onPage(tester, 15), rectMoreOrLessEquals(old5, epsilon: .1));
      expect(onPage(tester, 5), rectMoreOrLessEquals(old15, epsilon: .1));
      expect(deck.pressed, isEmpty);
      isOver(tester);
      await tester.tap(button(15));
      expect(deck.pressed, [15]);
      await wait(tester, 2500);
    });

    testWidgets('between a panel and a big spot, with the app in use', (tester) async {
      final deck = MovingDeck();
      await show(tester, deck);
      final big = onPage(tester, 1), small = onPage(tester, 15);
      final finger = await hold(tester, 1);
      await finger.moveTo(small.center);
      await wait(tester, 100);
      await finger.up();
      await wait(tester, 800);
      expect(deck.moves, [(1, 104, 0)]);
      expect(onPage(tester, 1), rectMoreOrLessEquals(small, epsilon: .1));
      expect(onPage(tester, 15), rectMoreOrLessEquals(big, epsilon: .1));
      isOver(tester);
    });

    testWidgets('a move closes the menu', (tester) async {
      await show(tester, FakeDeckController());
      final finger = await hold(tester, 2);
      expect(find.byType(MonitorMenu), findsOneWidget);
      await finger.moveBy(const Offset(0, 8));
      await wait(tester, 100);
      expect(held(tester).drag.value, isNull, reason: 'a finger is never quite still');
      await finger.moveBy(const Offset(0, 40));
      await wait(tester, 400);
      expect(find.byType(MonitorMenu), findsNothing);
      expect(held(tester).drag.value, isNotNull);
      await finger.moveTo(const Offset(200, 10));
      await finger.up();
      await wait(tester, 600);
      isOver(tester);
    });

    testWidgets('onto an empty spot two pages further, by waiting at the edge', (tester) async {
      final deck = MovingDeck(layout: threePages);
      await show(tester, deck);
      final finger = await hold(tester, 15);
      await finger.moveTo(const Offset(385, 300));
      await wait(tester, 500);
      expect(scroll(tester), 0);
      await wait(tester, 600);
      expect(scroll(tester), 1);
      await wait(tester, 1400);
      expect(scroll(tester), 2);
      await finger.moveTo(tester.getCenter(button(60)) + Offset(onPage(tester, 60).width * 2, 0));
      await wait(tester, 200);
      expect(heldFace, findsOneWidget, reason: 'its own page is long gone');
      await finger.up();
      await wait(tester, 800);
      expect(deck.moves, [(15, 150, 2)]);
      expect(onPage(tester, 15).left, moreOrLessEquals(onPage(tester, 60).left + onPage(tester, 60).width * 2, epsilon: .1));
      expect(scroll(tester), 2);
      isOver(tester);
    });

    testWidgets('leaving the edge in time stays on the page', (tester) async {
      await show(tester, FakeDeckController());
      final finger = await hold(tester, 15);
      await finger.moveTo(const Offset(385, 300));
      await wait(tester, 400);
      await finger.moveTo(const Offset(300, 300));
      await wait(tester, 800);
      expect(scroll(tester), 0);
      await finger.cancel();
      await wait(tester, 600);
      isOver(tester);
    });

    for (final (name, where) in [('outside', const Offset(200, 10)), ('on itself', null)]) {
      testWidgets('dropped $name it goes back', (tester) async {
        final deck = FakeDeckController();
        await show(tester, deck);
        final home = onPage(tester, 17);
        final finger = await hold(tester, 17);
        await finger.moveBy(const Offset(0, -200));
        await finger.moveTo(where ?? home.center + const Offset(10, 5));
        await wait(tester, 200);
        await finger.up();
        await wait(tester, 600);
        expect(deck.moves, isEmpty);
        expect(deck.pressed, isEmpty);
        expect(onPage(tester, 17), home);
        isOver(tester);
      });
    }

    testWidgets('a failure travels back, then says why', (tester) async {
      final deck = FakeDeckController()..result = PressStatus.failed;
      await show(tester, deck);
      final finger = await hold(tester, 15);
      await finger.moveTo(tester.getCenter(button(5)));
      await wait(tester, 200);
      await finger.up();
      await wait(tester, 200);
      expect(tester.getCenter(heldFace).dy, greaterThan(tester.getCenter(button(5)).dy + 5));
      await wait(tester, 700);
      expect(inButton(15, find.text('Failed')), findsOneWidget);
      expect(find.text(Copy.failure(PressStatus.failed).message), findsOneWidget);
      isOver(tester);
      await wait(tester, 4500);
    });

    testWidgets('a failure on another page goes back to the page it came from', (tester) async {
      final deck = FakeDeckController(layout: threePages)..result = PressStatus.timeout;
      await show(tester, deck);
      final finger = await hold(tester, 15);
      await finger.moveTo(const Offset(385, 300));
      await wait(tester, 1100);
      await finger.moveTo(tester.getCenter(button(26)));
      await wait(tester, 100);
      await finger.up();
      await wait(tester, 1000);
      expect(deck.moves, [(15, 110, 0)]);
      expect(scroll(tester), 0);
      expect(inButton(15, find.text('No answer')), findsOneWidget);
      isOver(tester);
      await wait(tester, 4500);
    });

    testWidgets('a yes without a new layout does not hang', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      final home = onPage(tester, 15);
      final finger = await hold(tester, 15);
      await finger.moveTo(tester.getCenter(button(5)));
      await finger.up();
      await wait(tester, 1700);
      expect(onPage(tester, 15), home);
      isOver(tester);
    });

    testWidgets('a Mac that never answers does not hang', (tester) async {
      final deck = FakeDeckController()..latency = const Duration(minutes: 1);
      await show(tester, deck);
      final finger = await hold(tester, 15);
      await finger.moveTo(tester.getCenter(button(5)));
      await finger.up();
      await wait(tester, 1000);
      await tester.tap(button(20));
      expect(deck.pressed, [20], reason: 'the others still work');
      await wait(tester, 6000);
      expect(inButton(15, find.text('No answer')), findsOneWidget);
      isOver(tester);
      await tester.pump(const Duration(minutes: 1));
    });

    for (final (name, change) in <(String, void Function(FakeDeckController))>[
      ('an edit', (deck) => deck.layout = swapped(deck.layout, 15, 104, 3)),
      ('an edit that removes it', (deck) => deck.layout = DeckLayout(pages: [sampleLayout.pages.last])),
      ('a Mac that is gone', (deck) => deck
        ..status = LinkStatus.bluetoothOff
        ..displays = const []),
    ]) {
      for (final still in [false, true]) {
        testWidgets('$name in the middle of it ends it${still ? ', without motion' : ''}', (tester) async {
          final deck = FakeDeckController();
          await show(tester, deck, still: still);
          final finger = await hold(tester, 15);
          await finger.moveTo(tester.getCenter(button(5)));
          await wait(tester, 100);
          deck.update(() => change(deck));
          await wait(tester, 700);
          isOver(tester);
          await finger.moveBy(const Offset(-40, 60));
          await finger.up();
          await wait(tester, 500);
          expect(deck.moves, isEmpty);
          expect(deck.pressed, isEmpty);
          isOver(tester);
        });
      }
    }

    testWidgets('turning the phone in the middle of it ends it', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      final finger = await hold(tester, 15);
      await finger.moveTo(tester.getCenter(button(5)));
      await wait(tester, 100);
      tester.view.physicalSize = sideways;
      await wait(tester, 100);
      isOver(tester);
      await finger.up();
      await wait(tester, 300);
      expect(deck.moves, isEmpty);
    });

    testWidgets('a large button shrinks around the finger, so that the spot stays in sight', (tester) async {
      await show(tester, FakeDeckController());
      final start = tester.getTopLeft(button(2)) + const Offset(40, 40);
      final finger = await tester.startGesture(start);
      await wait(tester, 420);
      await finger.moveTo(const Offset(200, 400));
      await wait(tester, 300);
      final r = tester.getRect(heldFace);
      expect(r.longestSide, moreOrLessEquals(136, epsilon: .5));
      expect(r.contains(const Offset(200, 400)), isTrue);
      await finger.cancel();
      await wait(tester, 600);
      isOver(tester);
    });

    testWidgets('the next one can be held while the last one lands', (tester) async {
      final deck = MovingDeck();
      await show(tester, deck);
      var finger = await hold(tester, 15);
      await finger.moveTo(tester.getCenter(button(5)));
      await finger.up();
      // Lands 40 ms from now, and that takes 420.
      await tester.pump(ms * 10);
      finger = await tester.startGesture(tester.getCenter(button(20)));
      await wait(tester, 400);
      expect(held(tester).away.value, 20);
      await finger.moveTo(tester.getCenter(button(19)));
      await finger.up();
      await wait(tester, 800);
      expect(deck.moves, [(15, 103, 2), (20, 105, 0)]);
      expect(deck.pressed, isEmpty);
      isOver(tester);
    });

    testWidgets('remove animations: it fades from one place to the other', (tester) async {
      final deck = MovingDeck();
      await show(tester, deck, still: true);
      final from = onPage(tester, 15), to = onPage(tester, 5);
      final finger = await hold(tester, 15);
      expect(tester.getRect(heldFace), from, reason: 'no growing');
      await finger.moveTo(to.center + const Offset(10, 10));
      await wait(tester, 100);
      await finger.up();
      await wait(tester, 140);
      final places = [for (var i = 0; i < heldFace.evaluate().length; i++) tester.getCenter(heldFace.at(i))];
      expect(places, [to.center + const Offset(10, 10), to.center]);
      await wait(tester, 400);
      expect(onPage(tester, 15), to);
      isOver(tester);
    });

    testWidgets('following the finger builds nothing and repaints no page', (tester) async {
      await show(tester, FakeDeckController());
      final finger = await hold(tester, 15);
      await finger.moveTo(tester.getCenter(button(5)));
      await wait(tester, 400);
      final built = <Type>{};
      final layers = find.descendant(of: find.byType(DeckPageView).first, matching: find.byType(RepaintBoundary));
      final page = [for (var i = 0; i < 4; i++) tester.renderObject<RenderRepaintBoundary>(layers.at(i))];
      for (final layer in page) {
        layer.debugResetMetrics();
      }
      debugOnRebuildDirtyWidget = (element, _) => built.add(element.widget.runtimeType);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var i = 0; i < 5; i++) {
        await finger.moveBy(const Offset(3, 2));
        await tester.pump(ms * 8);
      }
      debugOnRebuildDirtyWidget = null;
      expect(built.difference({AnimatedBuilder, Positioned}), isEmpty, reason: 'only what moves it');
      expect([for (final l in page) l.debugSymmetricPaintCount + l.debugAsymmetricPaintCount], [0, 0, 0, 0]);
      await finger.cancel();
      await wait(tester, 600);
    });
  });

  testWidgets('a button that changes size keeps its picture until the new one is here', (tester) async {
    const before = '0000000000000001', after = '0000000000000002';
    final png = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
      final image = await recorder.endRecording().toImage(8, 8);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    DeckLayout layout({required bool big, int page = 0}) => DeckLayout(pages: [
          for (var i = 0; i < 2; i++)
            DeckPage(name: '$i', blocks: [
              if (i == page)
                DeckBlock(
                  id: 1,
                  size: big ? BlockSize.big : BlockSize.wide,
                  keys: [DeckKey(id: 1, label: 'Cursor', isApp: true, iconHash: big ? after : before)],
                ),
            ]),
        ]);
    for (final page in [0, 1]) {
      final deck = FakeDeckController(layout: layout(big: false))..icons[before] = png!;
      await show(tester, deck);
      expect(inButton(1, find.byType(Image)), findsOneWidget);
      deck.update(() => deck
        ..icons.clear()
        ..layout = layout(big: true, page: page));
      await wait(tester, 400);
      if (page == 1) {
        await tester.tap(find.text('1'));
        await wait(tester, 500);
      }
      expect(inButton(1, find.byType(Image)), findsOneWidget, reason: 'on page $page');
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('widgets', () {
    const system = DeckLayout(pages: [
      DeckPage(name: 'System', blocks: [
        DeckBlock(id: 1, size: BlockSize.panel, keys: [
          DeckKey(id: 1, label: 'Memory', widget: DeckWidget.meter),
          DeckKey(id: 2, label: 'Time', widget: DeckWidget.value),
          DeckKey(id: 3, label: 'Mic', widget: DeckWidget.toggle),
          DeckKey(id: 4, label: 'Copy', glyph: DeckGlyph.copy),
        ]),
      ]),
    ]);

    testWidgets('a reading rebuilds only its own button', (tester) async {
      final deck = FakeDeckController(layout: system);
      await show(tester, deck);
      await wait(tester, 300);
      final built = <Element>{};
      debugOnRebuildDirtyWidget = (element, _) => built.add(element);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      deck.reading(1).value = const DeckReading(text: '42%', detail: '10 of 24 GB', level: .42);
      await tester.pump();
      debugOnRebuildDirtyWidget = null;
      expect(built.map((e) => e.widget), contains(tester.widget(button(1))));
      for (final e in built) {
        DeckButton? owner = e.widget is DeckButton ? e.widget as DeckButton : null;
        e.visitAncestorElements((a) {
          if (a.widget case final DeckButton b) owner = b;
          return owner == null;
        });
        expect(owner?.deckKey.id, 1, reason: '${e.widget}');
      }
      expect(tester.widget<KeyFace>(inButton(1, find.byType(KeyFace))).reading!.text, '42%');

      deck.update(() => deck.status = LinkStatus.bluetoothOff);
      await wait(tester, 400);
      expect(tester.widget<KeyFace>(inButton(1, find.byType(KeyFace))).reading!.text, '42%', reason: 'the last one stays');
    });

    testWidgets('a toggle shows neither a check nor a trace, an action both', (tester) async {
      final deck = FakeDeckController(layout: system);
      deck.reading(3).value = const DeckReading(text: 'On', on: true);
      await show(tester, deck);
      Future<(bool check, bool trace)> tap(int id) async {
        await tester.tap(button(id));
        await wait(tester, 400);
        final paints = inButton(id, find.byType(CustomPaint)).evaluate().map((e) => e.widget as CustomPaint);
        final check = paints.any((p) => '${p.foregroundPainter.runtimeType}' == '_Check');
        final raised = _Alphas();
        paints.firstWhere((p) => '${p.painter.runtimeType}' == '_Raised').painter!.paint(raised, const Size(90, 90));
        return (check, raised.any);
      }

      expect(await tap(3), (false, false));
      expect(await tap(4), (true, true));
      expect(deck.pressed, [3, 4]);
      await wait(tester, 2500);
    });

    testWidgets('readings are read aloud', (tester) async {
      final semantics = tester.ensureSemantics();
      final deck = FakeDeckController(layout: system);
      deck.reading(1).value = const DeckReading(text: '42%', detail: '10 of 24 GB', level: .42);
      deck.reading(3).value = const DeckReading(text: 'On', on: true);
      await show(tester, deck);
      expect(tester.getSemantics(find.bySemanticsLabel('Memory')), isSemantics(value: '42%, 10 of 24 GB'));
      expect(tester.getSemantics(find.bySemanticsLabel('Mic')), isSemantics(value: 'On', hasToggledState: true, isToggled: true));
      semantics.dispose();
    });
  });

  group('accent', () {
    Color dot(WidgetTester tester) {
      final name = find.text('MacBook Pro');
      final box = find.descendant(
        of: find.ancestor(of: name, matching: find.byType(Row)).first,
        matching: find.byType(DecoratedBox),
      );
      return (tester.widget<DecoratedBox>(box.first).decoration as BoxDecoration).color!;
    }

    testWidgets('the Mac is green while connected, and the theme follows the accent', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      DeckColors colors() => DeckColors.of(tester.element(find.byType(PageView)));
      expect(dot(tester), DeckColors.dark.connected);
      expect(colors().accent, DeckColors.shade(DeckAccent.indigo, Brightness.dark));
      deck.update(() => deck.layout = DeckLayout(pages: deck.layout.pages, accent: DeckAccent.pink));
      await wait(tester, 400);
      expect(colors().accent, DeckColors.shade(DeckAccent.pink, Brightness.dark));
      expect(find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == colors().accent), findsOneWidget);
    });

    testWidgets('a tap on the Mac offers the accents', (tester) async {
      final semantics = tester.ensureSemantics();
      final deck = FakeDeckController();
      for (final size in [upright, sideways]) {
        await show(tester, deck, size: size);
        await wait(tester, 100);
        await tester.tap(find.text('MacBook Pro'));
        await wait(tester, 400);
        for (final a in DeckAccent.values) {
          final at = find.bySemanticsLabel(RegExp('^${a.name}\$', caseSensitive: false));
          expect(tester.getSemantics(at), isSemantics(isButton: true, isSelected: a == DeckAccent.indigo));
          final r = tester.getRect(at);
          expect((Offset.zero & size).expandToInclude(r), Offset.zero & size);
          expect(r.shortestSide, greaterThanOrEqualTo(48));
        }
        await tester.tap(find.bySemanticsLabel('Teal'));
        expect(deck.accents, [DeckAccent.teal]);
        deck.accents.clear();
        await tester.tapAt(size.center(const Offset(60, 120)));
        await wait(tester, 400);
        expect(find.bySemanticsLabel('Teal'), findsNothing);
        expect(deck.pressed, isEmpty);
      }
      semantics.dispose();
    });

    testWidgets('it closes with the connection, and does not open without one', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      await tester.tap(find.text('MacBook Pro'));
      await wait(tester, 300);
      expect(find.bySemanticsLabel('Teal'), findsOneWidget);
      deck.update(() => deck.status = LinkStatus.searching);
      await wait(tester, 1700);
      expect(find.bySemanticsLabel('Teal'), findsNothing);
      await tester.tap(find.text(Copy.reconnecting));
      await wait(tester, 300);
      expect(find.bySemanticsLabel('Teal'), findsNothing);
    });
  });
}

class _Alphas implements Canvas {
  var any = false;

  @override
  void drawRRect(RRect rrect, Paint paint) => any |= paint.color.a > 0;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
