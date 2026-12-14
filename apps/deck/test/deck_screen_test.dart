import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deck/src/copy.dart';
import 'package:deck/src/page_view.dart';
import 'package:deck/src/strip.dart';
import 'package:deck/src/theme_choice.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Answers each press only when the test says so.
class ManualDeck extends FakeDeckController {
  ManualDeck({super.layout, super.status, super.hostName});

  final waiting = <(int, Completer<PressStatus>)>[];

  @override
  Future<PressStatus> press(int keyId, {int? display}) {
    pressed.add(keyId);
    if (display != null) sentTo.add((keyId, display));
    final answer = Completer<PressStatus>();
    waiting.add((keyId, answer));
    return answer.future;
  }

  void answer(int index, PressStatus status) => waiting[index].$2.complete(status);
}

RenderFlow flow(WidgetTester tester, [int page = 0]) => tester.renderObject(find.byType(Flow).at(page));

/// What the highlight paints, as (rect, opacity), on the page with [button].
List<(Rect, double)> highlights(WidgetTester tester, int id) {
  final page = find.ancestor(of: button(id), matching: find.byType(DeckPageView));
  final paints = find.descendant(of: page, matching: find.byType(CustomPaint)).evaluate().toList();
  final recorder = _Recorder();
  (paints[1].widget as CustomPaint).painter!.paint(recorder, Size.zero);
  final origin = tester.getTopLeft(page);
  return [for (final (r, a) in recorder.rects) (r.shift(origin), a)];
}

class _Recorder implements Canvas {
  final rects = <(Rect, double)>[];

  @override
  void drawRRect(RRect rrect, Paint paint) => rects.add((rrect.outerRect, paint.color.a));
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

double artOpacity(WidgetTester tester, int id) => tester
    .widget<Opacity>(inButton(id, find.descendant(of: find.byType(KeyFace), matching: find.byType(Opacity))).first)
    .opacity;

/// How far the content of a button is moved sideways.
double shift(WidgetTester tester, int id) =>
    tester.getCenter(inButton(id, find.byType(KeyFace))).dx - tester.getCenter(button(id)).dx;

double veil(WidgetTester tester) => tester
    .widget<FadeTransition>(find.ancestor(
      of: find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFF000000)),
      matching: find.byType(FadeTransition),
    ).first)
    .opacity
    .value;

/// The part of [opacity] that the page puts on a button, read from its layer.
double lit(WidgetTester tester, int id) {
  final target = tester.renderObject(button(id));
  Layer? layer = target.debugLayer;
  RenderObject? at = target;
  while (layer == null) {
    at = at!.parent;
    layer = at!.debugLayer;
  }
  for (Layer? l = layer; l != null; l = l.parent) {
    if (l is OpacityLayer) return l.alpha! / 255;
  }
  return 1;
}

void main() {
  late List<String> haptics;
  setUp(() {
    haptics = recordHaptics();
  });

  group('presses', () {
    testWidgets('several at once never wait for each other', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      for (final id in [15, 16, 19]) {
        await tester.tap(button(id));
      }
      expect(deck.pressed, [15, 16, 19]);
      await wait(tester, 160);
      expect(artOpacity(tester, 15), 1, reason: 'no sign of waiting before 200 ms');
      await wait(tester, 500);
      for (final id in [15, 16, 19]) {
        expect(artOpacity(tester, id), lessThan(.9));
      }
      deck.answer(1, PressStatus.ok);
      await wait(tester, 1300);
      expect(artOpacity(tester, 16), 1);
      deck
        ..answer(0, PressStatus.ok)
        ..answer(2, PressStatus.ok);
      await wait(tester, 1300);
      expect(artOpacity(tester, 15), 1);
    });

    testWidgets('a double tap moves the app in front to the other monitor, and only that one', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      Future<void> twice(int id, {int pause = 100}) async {
        await tester.tap(button(id));
        await wait(tester, pause);
        await tester.tap(button(id));
        await wait(tester, 500);
      }

      await tester.tap(button(1));
      expect(deck.pressed, [1], reason: 'the first tap does not wait for a second');
      await wait(tester, 500);
      await twice(1);
      expect(deck.sentTo, [(1, DeckDisplay.other)]);

      deck.sentTo.clear();
      await twice(1, pause: 400);
      await twice(15);
      expect(deck.sentTo, isEmpty, reason: 'too slow, and not an app');

      // The first tap brings it to the front, the second must not move it.
      await tester.tap(button(2));
      await wait(tester, 60);
      deck.update(() => deck.activity = const DeckActivity(running: {1, 2}, active: {2}));
      await wait(tester, 60);
      await tester.tap(button(2));
      await wait(tester, 500);
      expect(deck.sentTo, isEmpty);

      deck.update(() => deck.displays = [sampleDisplays.first]);
      await twice(2);
      expect(deck.sentTo, isEmpty, reason: 'nowhere to go');
    });

    testWidgets('touch down shows at once, a swipe is not a press', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      final finger = await tester.startGesture(tester.getCenter(button(15)));
      await wait(tester, 100);
      expect(haptics, hasLength(1));
      expect(tester.getSize(button(15)).width, greaterThan(90));
      final face = inButton(15, find.byType(KeyFace));
      expect(tester.getRect(face).width, moreOrLessEquals(tester.getSize(button(15)).width * .96, epsilon: .1));
      await finger.moveBy(const Offset(-60, 0));
      await wait(tester, 300);
      expect(tester.getRect(face).width, moreOrLessEquals(tester.getSize(button(15)).width, epsilon: .1));
      await finger.up();
      await wait(tester, 600);
      expect(deck.pressed, isEmpty);
    });

    testWidgets('a late answer says nothing about a newer press', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      await tester.tap(button(15));
      await wait(tester, 100);
      await tester.tap(button(15));
      deck.answer(1, PressStatus.ok);
      await wait(tester, 100);
      deck.answer(0, PressStatus.timeout);
      await wait(tester, 300);
      expect(inButton(15, find.text('No answer')), findsNothing);
      expect(inButton(15, find.text('Copy')), findsOneWidget);
    });

    testWidgets('a failure says why on the button and what to do in the strip, then both go away', (tester) async {
      final deck = FakeDeckController()..result = PressStatus.needsPermission;
      await show(tester, deck);
      await tester.tap(button(16));
      await wait(tester, 120);
      expect(shift(tester, 16).abs(), greaterThan(.5));
      await wait(tester, 400);
      expect(haptics, hasLength(3), reason: 'one for the touch, two for the failure');
      expect(inButton(16, find.text('Not allowed')), findsOneWidget);
      expect(find.text(Copy.failure(PressStatus.needsPermission).message), findsOneWidget);
      expect(find.text('Design'), findsNothing);
      await wait(tester, 2000);
      expect(inButton(16, find.text('Paste')), findsOneWidget);
      expect(inButton(16, find.text('Not allowed')), findsNothing);
      await wait(tester, 2000);
      expect(find.text('Design'), findsOneWidget);
      expect(find.text(Copy.failure(PressStatus.needsPermission).message), findsNothing);
    });
  });

  group('apps', () {
    testWidgets('a closed app waits for the Mac to say it is in front, not for the answer', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      await tester.tap(button(14));
      await wait(tester, 60);
      deck.answer(0, PressStatus.ok);
      await wait(tester, 700);
      expect(artOpacity(tester, 14), lessThan(.95), reason: 'still opening');
      deck.update(() => deck.activity = const DeckActivity(running: {1, 14}, active: {14}));
      await wait(tester, 500);
      expect(artOpacity(tester, 14), 1);
      expect(highlights(tester, 14).single.$1, rectMoreOrLessEquals(tester.getRect(button(14)).deflate(5), epsilon: .1));
    });

    testWidgets('it gives up quietly after 10 s', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      await tester.tap(button(14));
      deck.answer(0, PressStatus.ok);
      await wait(tester, 9600);
      final seen = <double>[];
      for (var i = 0; i < 4; i++) {
        await wait(tester, 80);
        seen.add(artOpacity(tester, 14));
      }
      expect(seen.any((o) => o < 1), isTrue);
      await wait(tester, 600);
      expect(artOpacity(tester, 14), 1);
      expect(inButton(14, find.text('Music')), findsOneWidget);
      expect(haptics, hasLength(1));
    });

    testWidgets('the app already in front never waits', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      await tester.tap(button(1));
      await wait(tester, 800);
      expect(artOpacity(tester, 1), 1);
      expect(deck.pressed, [1]);
    });

    testWidgets('the highlight follows the Mac, on every page', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      final from = tester.getRect(button(1)).deflate(5), to = tester.getRect(button(2)).deflate(5);
      expect(highlights(tester, 1).single.$1, from);
      deck.update(() => deck.activity = const DeckActivity(running: {1, 2, 23}, active: {2, 23}));
      await wait(tester, 60);
      final (onTheWay, _) = highlights(tester, 1).single;
      expect(onTheWay.left, inExclusiveRange(from.left, to.left));
      await wait(tester, 400);
      expect(highlights(tester, 1).single.$1, rectMoreOrLessEquals(to, epsilon: .1));

      await tester.tap(find.text('Design'));
      await wait(tester, 500);
      expect(highlights(tester, 23).single, (tester.getRect(button(23)).deflate(5), 1.0));

      deck.update(() => deck.activity = const DeckActivity(running: {1}));
      await wait(tester, 300);
      expect(highlights(tester, 23), isEmpty, reason: 'the app in front has no button');
    });
  });

  group('connection', () {
    testWidgets('buttons dim without a Mac and light up from the top', (tester) async {
      final deck = ManualDeck(status: LinkStatus.searching);
      await show(tester, deck);
      expect(find.text(Copy.connecting), findsOneWidget);
      expect(lit(tester, 1), moreOrLessEquals(.28, epsilon: .01));
      expect(highlights(tester, 1), isEmpty);

      await tester.tap(button(15));
      await wait(tester, 100);
      expect(deck.pressed, isEmpty);
      expect(haptics, isEmpty);
      expect(shift(tester, 15), 0, reason: 'the status shakes, not the button');

      deck.update(() => deck.status = LinkStatus.connected);
      await tester.pump();
      await tester.pump(ms * 130);
      expect(lit(tester, 1), greaterThan(lit(tester, 22)));
      await wait(tester, 400);
      expect(lit(tester, 22), 1);
      expect(find.text('MacBook Pro'), findsOneWidget);
    });

    testWidgets('a short drop is never seen, a long one is', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      final was = deck.activity;
      void drop() => deck.update(() {
            deck
              ..status = LinkStatus.searching
              ..activity = DeckActivity.none;
          });
      drop();
      await wait(tester, 800);
      deck.update(() => deck.status = LinkStatus.connected);
      await wait(tester, 100);
      expect(highlights(tester, 1).single.$2, 1);
      deck.update(() => deck.activity = was);
      await wait(tester, 100);
      expect(lit(tester, 1), 1);

      drop();
      await wait(tester, 1600);
      expect(find.text(Copy.reconnecting), findsOneWidget);
      expect(lit(tester, 1), moreOrLessEquals(.28, epsilon: .01));
      expect(highlights(tester, 1), isEmpty);
    });

    testWidgets('a press that finds no Mac shows the loss at once', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      await tester.tap(button(15));
      deck.update(() => deck.status = LinkStatus.searching);
      deck.answer(0, PressStatus.offline);
      await wait(tester, 300);
      expect(find.text(Copy.reconnecting), findsOneWidget);
      expect(inButton(15, find.text('Copy')), findsOneWidget);
    });

    testWidgets('Bluetooth off says what to do', (tester) async {
      await show(tester, FakeDeckController(status: LinkStatus.bluetoothOff));
      expect(find.text('Turn on Bluetooth'), findsOneWidget);
    });

    testWidgets('with no page yet there is one sentence', (tester) async {
      final deck = FakeDeckController(layout: DeckLayout.empty, status: LinkStatus.searching, hostName: null);
      await show(tester, deck);
      expect(find.text(Copy.firstRun), findsOneWidget);
      deck.update(() => deck.status = LinkStatus.unauthorized);
      await wait(tester, 300);
      expect(find.text(Copy.toDo(LinkStatus.unauthorized)!), findsOneWidget);
      deck.update(() => deck
        ..status = LinkStatus.connected
        ..layout = sampleLayout);
      await wait(tester, 500);
      expect(button(1), findsOneWidget);
    });
  });

  group('screen', () {
    testWidgets('the veil comes after two minutes, and the touch that lifts it also presses', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      await tester.pump(const Duration(minutes: 1, seconds: 59));
      await wait(tester, 200);
      expect(veil(tester), 0);
      await wait(tester, 2200);
      expect(veil(tester), moreOrLessEquals(DeckMotion.idleVeil, epsilon: .01));
      await tester.tap(button(17));
      await wait(tester, 300);
      expect(veil(tester), 0);
      expect(deck.pressed, [17]);
    });

    testWidgets('without a Mac there is no veil', (tester) async {
      await show(tester, FakeDeckController(status: LinkStatus.bluetoothOff));
      await tester.pump(const Duration(minutes: 3));
      await wait(tester, 1200);
      expect(veil(tester), 0);
    });

    testWidgets('an edit moves what stays, while a press is waiting for its answer', (tester) async {
      final deck = ManualDeck();
      await show(tester, deck);
      final before = tester.getCenter(button(15));
      await tester.tap(button(15));
      await wait(tester, 700);
      final main = sampleLayout.pages.first;
      deck.update(() => deck.layout = DeckLayout(pages: [
            DeckPage(name: 'Main', blocks: [main.blocks[3], ...main.blocks.take(3), ...main.blocks.skip(5)]),
            sampleLayout.pages.last,
          ]));
      await wait(tester, 60);
      final onTheWay = tester.getCenter(button(15));
      expect(onTheWay.dy, lessThan(before.dy));
      expect(inButton(19, find.byType(KeyFace)), findsNothing, reason: 'its button is gone');
      expect(find.text('Screenshot'), findsOneWidget, reason: 'and fading out');
      await wait(tester, 500);
      final after = tester.getCenter(button(15));
      expect(after.dy, lessThan(onTheWay.dy));
      expect(find.text('Screenshot'), findsNothing);
      expect(highlights(tester, 1).single.$1, rectMoreOrLessEquals(tester.getRect(button(1)).deflate(5), epsilon: .1));

      deck.answer(0, PressStatus.appNotFound);
      await wait(tester, 300);
      expect(inButton(15, find.text('Not found')), findsOneWidget);
      await tester.tap(button(15));
      expect(deck.pressed, [15, 15], reason: 'touch works in the new place');
      deck.answer(1, PressStatus.ok);
      await wait(tester, 5000);
    });

    testWidgets('losing the page you are on goes to the last one left', (tester) async {
      final deck = FakeDeckController();
      await show(tester, deck);
      await tester.tap(find.text('Design'));
      await wait(tester, 500);
      deck.update(() => deck.layout = DeckLayout(pages: [sampleLayout.pages.first]));
      await wait(tester, 500);
      expect(tester.getRect(button(1)).left, 8);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty page says so, a panel with holes keeps its places', (tester) async {
      await show(
        tester,
        FakeDeckController(
          layout: DeckLayout(pages: [
            const DeckPage(name: 'None', blocks: []),
            DeckPage(name: 'Holes', blocks: [
              DeckBlock(id: 1, size: BlockSize.panel, keys: [sampleLayout.pages.first.blocks[3].keys[0], null, null, sampleLayout.pages.first.blocks[3].keys[1]]),
            ]),
          ]),
        ),
      );
      expect(find.text(Copy.emptyPage).hitTestable(), findsOneWidget);
      await tester.tap(find.text('Holes'));
      await wait(tester, 500);
      final first = tester.getRect(button(15)), last = tester.getRect(button(16));
      expect(last.left - first.left, moreOrLessEquals(first.width * 3, epsilon: .1));
      await tester.tapAt(Offset(first.right + 20, first.center.dy));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a swipe changes the page and the tone of its name', (tester) async {
      await show(tester, FakeDeckController());
      Color tone(String name) => DefaultTextStyle.of(tester.element(find.descendant(of: find.byType(Strip), matching: find.text(name)))).style.color!;
      expect(tone('Main'), DeckColors.dark.ink);
      await tester.fling(find.byType(PageView), const Offset(-250, 0), 1200);
      await wait(tester, 900);
      expect(tone('Design'), DeckColors.dark.ink);
      expect(tone('Main'), DeckColors.dark.muted);
    });

    testWidgets('with many pages the names scroll to the one in use', (tester) async {
      await show(
        tester,
        FakeDeckController(
          layout: DeckLayout(pages: [for (var i = 0; i < 9; i++) DeckPage(name: 'Page number $i', blocks: const [])]),
        ),
      );
      expect(find.text('Page number 8').hitTestable(), findsNothing);
      for (var i = 0; i < 8; i++) {
        await tester.fling(find.byType(PageView), const Offset(-250, 0), 1200);
        await wait(tester, 900);
      }
      expect(find.text('Page number 8').hitTestable(), findsOneWidget);
      expect(tester.getRect(find.text('MacBook Pro')).right, lessThan(393));
    });
  });

  testWidgets('the theme follows the system until the switch is used, then survives a restart', (tester) async {
    final folder = Directory.systemTemp.createTempSync('deck_theme');
    addTearDown(() => folder.deleteSync(recursive: true));
    Future<ThemeChoice> start() async => (await tester.runAsync(() => ThemeChoice.load(folder)))!;
    Color ground() => DeckColors.of(tester.element(find.byType(Strip))).ground;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await show(tester, FakeDeckController(), theme: await start());
    expect(ground(), DeckColors.dark.ground);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await wait(tester, 300);
    expect(ground(), DeckColors.light.ground);

    await tester.tap(find.bySemanticsLabel('Dark mode'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(ms * 10)); // Lets it write the file.
      await wait(tester, 40);
    }
    expect(ground(), DeckColors.dark.ground);

    await tester.pumpWidget(const SizedBox());
    await show(tester, FakeDeckController(), theme: await start());
    expect(ground(), DeckColors.dark.ground);

    File('${folder.path}/theme.txt').writeAsBytesSync([0xff, 0xfe]);
    expect((await start()).value, ThemeMode.system);
  });

  testWidgets('remove animations: nothing moves or grows, everything is still told', (tester) async {
    final deck = FakeDeckController()..result = PressStatus.needsPermission;
    await show(tester, deck, still: true);
    final at = tester.getRect(button(16));
    final finger = await tester.startGesture(at.center);
    await wait(tester, 100);
    expect(tester.getRect(inButton(16, find.byType(KeyFace))), at);
    await finger.up();
    for (var i = 0; i < 10; i++) {
      await wait(tester, 40);
      expect(shift(tester, 16), 0);
    }
    expect(inButton(16, find.text('Not allowed')), findsOneWidget);

    deck.update(() => deck.activity = const DeckActivity(running: {1, 2}, active: {2}));
    await wait(tester, 100);
    final spots = {for (final id in [1, 2]) tester.getRect(button(id)).deflate(5)};
    final painted = highlights(tester, 1);
    expect(painted, hasLength(2), reason: 'one fades out while the other fades in');
    expect({for (final (r, _) in painted) r}, spots);
    await wait(tester, 300);
    expect(highlights(tester, 1).single.$1, spots.last);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(ms * 300);
    await tester.tap(find.text('Design'));
    await wait(tester, 400);
    expect(tester.getRect(button(23)).left, 8);
  });

  testWidgets('buttons say their name and what their app is doing', (tester) async {
    final semantics = tester.ensureSemantics();
    final deck = FakeDeckController();
    await show(tester, deck);
    expect(tester.getSemantics(find.bySemanticsLabel('Cursor')), isSemantics(isButton: true, value: 'In use', hasTapAction: true));
    expect(tester.getSemantics(find.bySemanticsLabel('Chrome')), isSemantics(value: 'Open'));
    expect(tester.getSemantics(find.bySemanticsLabel('Music')), isSemantics(value: ''));
    semantics.dispose();
  });

  testWidgets('the icon replaces its empty tile without moving the name', (tester) async {
    const hash = '0123456789abcdef';
    final deck = FakeDeckController(
      layout: const DeckLayout(pages: [
        DeckPage(name: 'P', blocks: [
          DeckBlock(id: 1, size: BlockSize.panel, keys: [DeckKey(id: 1, label: 'Cursor', isApp: true, iconHash: hash), null, null, null]),
        ]),
      ]),
    );
    await show(tester, deck);
    final name = tester.getRect(find.text('Cursor'));
    expect(inButton(1, find.byIcon(glyphIcon(DeckGlyph.app))), findsNothing);
    final png = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
      final image = await recorder.endRecording().toImage(8, 8);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    deck.update(() => deck.icons[hash] = png!);
    await wait(tester, 100);
    expect(inButton(1, find.byType(Image)), findsOneWidget);
    expect(inButton(1, find.byType(KeyArt)), findsNWidgets(2), reason: 'the tile fades out');
    expect(tester.getRect(find.text('Cursor')), name);
    await wait(tester, 300);
    expect(inButton(1, find.byType(KeyArt)), findsOneWidget);
    expect(tester.getRect(find.text('Cursor')), name);
  });

  group('fits', () {
    const cameraTop = Rect.fromLTRB(181, 8, 212, 40);
    const cases = {
      'upright': (upright, null, EdgeInsets.zero),
      'upright, camera': (upright, cameraTop, EdgeInsets.only(top: 40)),
      'upright, camera in the corner': (upright, Rect.fromLTRB(20, 8, 50, 40), EdgeInsets.only(top: 40)),
      'upright, notch over the whole edge': (upright, Rect.fromLTRB(0, 0, 393, 40), EdgeInsets.only(top: 40)),
      'upright, only insets': (upright, null, EdgeInsets.only(top: 59, bottom: 34)),
      'sideways': (sideways, null, EdgeInsets.zero),
      'sideways, camera left': (sideways, Rect.fromLTRB(8, 181, 40, 212), EdgeInsets.only(left: 40)),
      'sideways, camera right': (sideways, Rect.fromLTRB(833, 181, 865, 212), EdgeInsets.only(right: 40)),
      'sideways, gesture bar': (sideways, null, EdgeInsets.only(left: 59, right: 59, bottom: 21)),
    };
    for (final MapEntry(key: name, value: (size, camera, padding)) in cases.entries) {
      testWidgets(name, (tester) async {
        final deck = FakeDeckController(
          hostName: 'Somebody’s very long MacBook Pro',
          layout: DeckLayout(pages: [
            sampleLayout.pages.first,
            for (var i = 0; i < 6; i++) DeckPage(name: 'Donaudampfschifffahrt $i', blocks: const []),
          ]),
        )..result = PressStatus.needsPermission;
        await show(tester, deck, size: size, camera: camera, padding: padding);

        void check() {
          expect(tester.takeException(), isNull);
          final free = padding.deflateRect(Offset.zero & size);
          final strip = tester.getRect(find.byType(Strip));
          for (final id in [for (final k in sampleLayout.pages.first.keys) k.id]) {
            final r = tester.getRect(button(id));
            expect(free.expandToInclude(r), free, reason: 'button $id is cut off');
            expect(r.overlaps(strip), isFalse);
          }
          if (camera != null) {
            final words = find.descendant(of: find.byType(Strip), matching: find.byType(RichText));
            for (final e in words.hitTestable().evaluate()) {
              final box = find.ancestor(of: find.byWidget(e.widget), matching: find.byType(SingleChildScrollView));
              var r = tester.getRect(find.byWidget(e.widget));
              if (box.evaluate().isNotEmpty) r = r.intersect(tester.getRect(box));
              expect(r.overlaps(camera), isFalse, reason: 'behind the camera: ${e.widget}');
            }
          }
        }

        check();
        // Every message has to be readable whole.
        for (final status in PressStatus.values.where((s) => s != PressStatus.ok && s != PressStatus.offline)) {
          deck.result = status;
          await tester.tap(button(16));
          await wait(tester, 400);
          check();
          final text = tester.renderObject<RenderParagraph>(find.text(Copy.failure(status).message));
          expect(text.didExceedMaxLines, isFalse, reason: '$status');
          expect(text.size.height, lessThanOrEqualTo(34));
        }
        for (final status in [LinkStatus.unauthorized, LinkStatus.unsupported]) {
          deck.update(() => deck.status = status);
          await wait(tester, 400);
          check();
          final text = tester.renderObject<RenderParagraph>(find.text(Copy.toDo(status)!));
          expect(text.didExceedMaxLines, isFalse, reason: '$status');
        }
        await tester.pump(const Duration(seconds: 11));
      });
    }

    testWidgets('8 px around the page and no more', (tester) async {
      await show(tester, FakeDeckController());
      expect(tester.getRect(button(1)).topLeft, const Offset(8, 50));
      expect(tester.getRect(button(22)).bottomRight, const Offset(385, 865));
      await show(tester, FakeDeckController(), size: sideways);
      await wait(tester, 100);
      final all = [for (final k in sampleLayout.pages.first.keys) tester.getRect(button(k.id))].reduce((a, b) => a.expandToInclude(b));
      expect(all, rectMoreOrLessEquals(const Rect.fromLTRB(44, 8, 865, 385), epsilon: .1));
    });
  });

  testWidgets('one button repaints alone', (tester) async {
    await show(tester, FakeDeckController());
    await wait(tester, 400);
    final page = find.byType(DeckPageView).first;
    final layers = find.descendant(of: page, matching: find.byType(RepaintBoundary));
    RenderRepaintBoundary at(int i) => tester.renderObject(layers.at(i));
    for (var i = 0; i < 4; i++) {
      at(i).debugResetMetrics();
    }
    await tester.tap(button(15));
    await wait(tester, 600);
    for (var i = 0; i < 4; i++) {
      expect(at(i).debugSymmetricPaintCount + at(i).debugAsymmetricPaintCount, 0, reason: 'layer $i');
    }
    await wait(tester, 2000);
  });
}
