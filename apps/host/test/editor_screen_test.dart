import 'dart:io';
import 'dart:ui' show CheckedState;

import 'package:deck_host/deck_config.dart';
import 'package:deck_host/deck_editor.dart';
import 'package:deck_host/main.dart';
import 'package:deck_host/readings.dart';
import 'package:deck_host/settings.dart';
import 'package:deck_host/ui/preview.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:mac_actions/mac_actions.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

class _Mac extends FakeMacActions {
  /// As when the user said no in System Settings.
  var refuses = false;
  @override
  Future<bool> setOpensAtLogin(bool on) async => refuses ? atLogin : await super.setOpensAtLogin(on);
}

void main() {
  setUpAll(loadFont);

  late _Mac mac;
  late DeckEditor editor;
  late ValueNotifier<LinkStatus> status;
  late Directory directory;
  late FakeAgents agents;

  /// Two wides, then a panel of two rows with a button in its first spot.
  final small = () {
    var c = const DeckConfig.blank().addBlock(1, BlockSize.wide)!.addBlock(1, BlockSize.wide)!.addBlock(1, BlockSize.panel)!;
    c = c.addRow(c.blocks.last.id)!;
    return c
        .withButton(const OpenApp('com.apple.Safari', name: 'Safari'), (block: c.blocks.first.id, index: 0))
        .withButton(copy, (block: c.blocks.last.id, index: 0));
  }();

  List<ConfigBlock> blocks([int page = 0]) => editor.config.pages[page].blocks;
  List<String?> labels(int block, [int page = 0]) => [for (final b in blocks(page)[block].buttons) b?.label];

  Finder button(String label) => find.byKey(ValueKey('button-${editor.config.buttons.firstWhere((b) => b.label == label).id}'));
  Finder empty(int block, int index) => find.byKey(ValueKey('empty-${blocks()[block].id}-$index'));
  Finder field(String hint) => find.widgetWithText(TextField, hint);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tap(tester, find.text(text).last);
  }

  Future<void> drag(WidgetTester tester, Finder from, Finder to) async {
    final start = tester.getCenter(from);
    await tester.timedDragFrom(start, tester.getCenter(to) - start, const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  Future<void> commandZ(WidgetTester tester, {bool shift = false}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  /// Opens the window at its minimum size, where overflows would show.
  Future<void> open(WidgetTester tester, {DeckConfig? config}) async {
    tester.view
      ..physicalSize = const Size(860, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    withoutAnimations(tester);
    directory = Directory.systemTemp.createTempSync('deck_screen_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    mac = _Mac();
    status = ValueNotifier(LinkStatus.searching);
    agents = FakeAgents([(id: 'claude', name: 'Claude'), (id: 'codex', name: 'Codex')]);
    editor = await DeckEditor.open(
      mac,
      MemoryStore(config ?? small),
      readings: Readings(mac, agents: agents, now: tester.binding.clock.now),
    );
    addTearDown(editor.dispose);
    await tester.pumpWidget(DeckHostApp(editor: editor, linkStatus: status, settings: Settings(directory)));
    await tester.pumpAndSettle();
  }

  const onMac = TargetPlatformVariant({TargetPlatform.macOS});

  testWidgets('the selected spot pulses, but not behind another app or without animations', (tester) async {
    await open(tester);
    final fade = find.descendant(of: find.byKey(const ValueKey('selection')), matching: find.byType(FadeTransition));
    double tone() => tester.widget<FadeTransition>(fade).opacity.value;
    expect(tone(), 1);
    expect(tester.hasRunningAnimations, isFalse);

    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    final tones = <double>[];
    for (var i = 0; i < 22; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      tones.add(tone());
    }
    expect(tones.reduce((a, b) => a < b ? a : b), closeTo(DeckMotion.selectionLow, .02));
    expect(tones.reduce((a, b) => a > b ? a : b), closeTo(1, .02));

    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(tone(), 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tone(), lessThan(1));
  });

  testWidgets('add an app by searching, then give it another name', (tester) async {
    await open(tester);
    await tap(tester, empty(1, 0));
    await tester.enterText(field('Search apps'), 'not');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Safari'), findsNothing);
    await tap(tester, find.widgetWithText(TextButton, 'Notes'));
    expect(blocks()[1].buttons.single!.action, const OpenApp('com.apple.Notes', name: 'Notes'));
    expect(find.text('Opens Notes'), findsOneWidget);

    await tester.enterText(field('Notes'), 'Ideas');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(editor.layout.value.pages.first.blocks[1].keys.single!.label, 'Ideas');
  });

  testWidgets('add a preset shortcut, change its glyph', (tester) async {
    await open(tester);
    await tap(tester, empty(2, 5));
    await tapText(tester, 'Shortcut');
    await tapText(tester, 'Undo');
    DeckButton made() => blocks()[2].buttons[5]!;
    expect((made().label, made().glyph), ('Undo', DeckGlyph.undo));
    await tester.ensureVisible(find.byIcon(LucideIcons300.star));
    await tap(tester, find.byIcon(LucideIcons300.star));
    expect(made().glyph, DeckGlyph.star);
  });

  testWidgets('record a shortcut, then build another by hand', (tester) async {
    await open(tester);
    await tap(tester, empty(1, 0));
    await tapText(tester, 'Shortcut');
    await tapText(tester, 'Record a shortcut');
    KeyCombo combo() => (blocks()[1].buttons.single!.action as SendShortcut).combo;
    expect(combo().display, '⌘S');
    expect(editor.layout.value.pages.first.blocks[1].keys.single!.combo, '⌘S');

    await tester.ensureVisible(find.byIcon(LucideIcons300.option));
    await tap(tester, find.byIcon(LucideIcons300.option));
    final keyField = find.descendant(of: find.byType(DropdownMenu<String>), matching: find.byType(TextField));
    await tester.enterText(keyField, 'Spa');
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(MenuItemButton, 'Space').last);
    await tester.ensureVisible(find.text('Use '));
    await tap(tester, find.text('Use '));
    expect((combo().keyCode, combo().display), (0x31, '⌥⌘Space'));
  });

  testWidgets('add a link, refusing what is not one, and test it', (tester) async {
    await open(tester);
    await tap(tester, empty(1, 0));
    await tapText(tester, 'Link');
    await tester.enterText(field('github.com'), 'file:///etc/passwd');
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    expect(find.textContaining('Enter a web address'), findsOneWidget);
    expect(labels(1), [null]);

    await tester.enterText(field('github.com'), 'github.com');
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    expect(blocks()[1].buttons.single!.action, const OpenUrl('https://github.com'));
    await tapText(tester, 'Test');
    expect(mac.calls, contains('openUrl https://github.com'));
  });

  testWidgets('drag a button to swap it', (tester) async {
    await open(tester);
    await drag(tester, button('Safari'), button('Copy'));
    expect((labels(0).single, labels(2).first), ('Copy', 'Safari'));
    await drag(tester, button('Safari'), empty(2, 6));
    expect((labels(2)[0], labels(2)[6]), (null, 'Safari'));
    expect(find.text('Opens Safari'), findsOneWidget, reason: 'the selection follows');
  });

  testWidgets('drag a block by its grip to reorder, refusing what does not fit', (tester) async {
    await open(tester);
    final [first, second, panel] = [for (final b in blocks()) b.id];
    await tap(tester, button('Copy'));
    final grip = find.byKey(ValueKey('grip-$panel'));
    await drag(tester, grip, button('Safari'));
    expect([for (final b in blocks()) b.id], [panel, first, second]);

    // Full to the last row, with the two wides next to each other.
    editor.edit(editor.config.addRow(panel)!.addRow(panel)!.addBlock(1, BlockSize.panel)!);
    final last = blocks().last.id;
    editor.edit(editor.config.addRow(last)!.addRow(last)!);
    await tester.pumpAndSettle();
    final before = editor.config;
    await drag(tester, grip, button('Safari'));
    expect(editor.config, same(before), reason: 'the wides would no longer pair up');
  });

  testWidgets('the keyboard moves the selection, and the button with Option', (tester) async {
    await open(tester);
    await tap(tester, button('Copy'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(labels(2).indexOf('Copy'), 5);

    for (final key in [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.delete]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect((labels(0).single, labels(2)[5]), (null, 'Copy'), reason: 'up twice is the wide with Safari');
  });

  testWidgets('add, resize and remove blocks until the page is full', (tester) async {
    await open(tester);
    await tap(tester, button('Safari'));
    await tap(tester, find.widgetWithText(TextButton, 'Big').last);
    expect((blocks().first.size, labels(0).single), (BlockSize.big, 'Safari'));

    await tap(tester, button('Copy'));
    await tapText(tester, 'Add row');
    expect(blocks()[2].shape.rows, 3);
    await tapText(tester, 'Remove row'); // The one with Copy in it.
    expect(labels(2), List.filled(8, null));

    final addPanel = find.widgetWithText(TextButton, 'Panel');
    while (tester.widget<TextButton>(addPanel).enabled) {
      await tap(tester, addPanel);
    }
    expect(editor.config.pages.first.rows, DeckGrid.maxRows);
    expect(find.text('This page is full.'), findsWidgets);
    expect(find.text('Empty spot'), findsOneWidget, reason: 'the new block is selected');

    await tap(tester, find.byIcon(LucideIcons300.trash2));
    expect(tester.widget<TextButton>(addPanel).enabled, isTrue);
  });

  testWidgets('Command Z takes back edits, but in a field only the typing', variant: onMac, (tester) async {
    await open(tester);
    await tap(tester, button('Copy'));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(labels(2).first, isNull);
    await commandZ(tester);
    expect(labels(2).first, 'Copy');
    await commandZ(tester, shift: true);
    expect(labels(2).first, isNull);
    await commandZ(tester);

    // After the focused field is gone, the shortcut still has to arrive.
    await tap(tester, find.widgetWithText(TextField, 'Copy'));
    await tapText(tester, 'Remove button');
    expect(labels(2).first, isNull);
    await commandZ(tester);
    expect(labels(2).first, 'Copy');

    final before = editor.config;
    await tap(tester, find.widgetWithText(TextField, 'Copy'));
    await commandZ(tester);
    expect(editor.config, same(before), reason: 'the field has nothing to undo, and the deck is left alone');
  });

  testWidgets('pages: add, rename, delete with a warning, drop a button on one', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('Add page'));
    await tap(tester, find.text('Empty page'));
    expect(find.text('Add a block to start this page.'), findsOneWidget);
    await tap(tester, find.widgetWithText(TextButton, 'Wide'));
    await tapText(tester, 'Main');
    await drag(tester, button('Copy'), find.text('Page 2'));
    expect((labels(2).first, labels(0, 1).single), (null, 'Copy'));

    Future<void> choose(String item) async {
      await tap(tester, find.byIcon(LucideIcons300.ellipsis));
      await tap(tester, find.text(item).last);
    }

    await tapText(tester, 'Main');
    await choose('Rename');
    expect(tester.widget<TextField>(field('Main')).focusNode!.hasFocus, isTrue);
    await tester.enterText(field('Main'), 'Work');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect([for (final p in editor.config.pages) p.name], ['Work', 'Page 2']);
    expect(find.widgetWithText(TextButton, 'Work'), findsOneWidget);

    await choose('Delete');
    expect(find.text('The button on this page is deleted too.'), findsOneWidget);
    await tapText(tester, 'Cancel');
    expect(editor.config.pages, hasLength(2));
    await choose('Delete');
    await tapText(tester, 'Delete page');
    expect([for (final p in editor.config.pages) p.name], ['Page 2']);
  });

  testWidgets('the preview follows the Mac', (tester) async {
    await open(tester);
    KeyFace face() => tester.widget(find.descendant(of: button('Safari'), matching: find.byType(KeyFace)));
    expect((face().running, face().active), (false, false));
    mac.openApps = const OpenApps(running: {'com.apple.Safari'}, active: 'com.apple.Safari');
    await tester.pumpAndSettle();
    expect((face().running, face().active), (true, true));
  });

  testWidgets('a widget in a panel can be made wider', (tester) async {
    await open(tester, config: deckOf(const [ShowWidget(WidgetKind.cpu)]));
    final block = editor.config.blocks.single, id = editor.config.buttons.single.id;
    final narrow = tester.getSize(find.byKey(ValueKey('button-$id'))).width;
    await tap(tester, find.text('2 × 1'));
    expect(editor.config.blocks.single.spans, [2, 0, 1, 1]);
    expect(tester.getSize(find.byKey(ValueKey('button-$id'))).width, 2 * narrow);
    expect(find.byKey(ValueKey('empty-${block.id}-1')), findsNothing);
    await tap(tester, find.text('1 × 1'));
    expect(editor.config.blocks.single.spans, [1, 1, 1, 1]);
  });

  testWidgets('the page for meetings can be switched off', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('Settings'));
    await tap(tester, find.text('Meeting and media page'));
    expect(Settings(directory).live.value, isFalse);
  });

  testWidgets('the theme follows the system until the switch is used, then stays', (tester) async {
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await open(tester);
    Color ground() => Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor;
    expect(ground(), DeckColors.dark.ground);
    await tap(tester, find.byTooltip('Light'));
    expect(ground(), DeckColors.light.ground);
    expect(Settings(directory).theme.value, ThemeMode.light);
  });

  testWidgets('the Accessibility notice leaves by itself once granted', (tester) async {
    await open(tester, config: const DeckConfig.blank().addBlock(1, BlockSize.wide));
    mac.accessibility = false;
    const title = 'Shortcut buttons need your permission';
    await editor.refresh();
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing, reason: 'no shortcut button needs it');

    editor.setAction((block: blocks().single.id, index: 0), copy);
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    await tapText(tester, 'Allow access');
    expect(mac.calls, contains('requestAccessibility'));

    mac.accessibility = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
  });

  testWidgets('nothing overflows at the minimum size with extreme content', (tester) async {
    const long = 'An extraordinarily long name that goes on and on and on';
    var config = const DeckConfig.blank().addBlock(1, BlockSize.big)!.addBlock(1, BlockSize.wide)!.addBlock(1, BlockSize.panel)!;
    for (var i = 0; i < 6; i++) {
      config = config.addButton(config.pages.first.firstFreeSpot!, label: long, glyph: DeckGlyph.link, action: const OpenApp('gone', name: long));
    }
    while (config.pages.length < DeckLayout.maxPages) {
      config = config.addPage('$long ${config.pages.length}')!;
    }
    await open(tester, config: config.renamePage(1, long));
    mac.accessibility = false;
    editor.edit(editor.config.addBlock(1, BlockSize.wide)!.withButton(copy));
    editor.notice = long * 5;
    for (final s in LinkStatus.values) {
      status.value = s;
      await editor.refresh();
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Show the phone on its side'));
      await tap(tester, find.byTooltip('Show the phone upright'));
    }
    expect(find.textContaining('is not installed on this Mac'), findsOneWidget);
  });

  testWidgets('widgets go on the deck from their own tab, live in the preview', (tester) async {
    await open(tester);
    await tap(tester, empty(1, 0));
    await tapText(tester, 'Widget');
    expect(find.textContaining('never sees its sign-in'), findsOneWidget);
    await tapText(tester, 'CPU');
    expect(blocks()[1].buttons.single!.action, const ShowWidget(WidgetKind.cpu));
    expect(find.text('Opens Activity Monitor'), findsOneWidget);
    expect(find.text('Icon'), findsNothing);
    DeckReading? shown(String label) =>
        tester.widget<KeyFace>(find.descendant(of: button(label), matching: find.byType(KeyFace))).reading;
    expect(shown('CPU')!.text, '42%');

    var rebuilds = 0;
    editor.addListener(() => rebuilds++);
    mac.nextStats = const SystemStats(
      cpu: .77, cores: 12, memoryUsed: 1, memoryTotal: 2, diskFree: 1, diskTotal: 2, networkIn: 0, networkOut: 0,
    );
    await tester.pump(Readings.samplePause);
    await tester.pumpAndSettle();
    expect((shown('CPU')!.text, rebuilds), ('77%', 0));

    await tap(tester, empty(2, 5));
    await tapText(tester, 'Widget');
    await tapText(tester, 'Mute');
    expect(blocks()[2].buttons[5]!.action, const RunCommand(SystemCommand.mute));
    expect(find.text('Icon'), findsOneWidget);
    await tapText(tester, 'Test');
    expect(mac.calls, contains('runCommand mute'));

    await tap(tester, empty(2, 6));
    await tapText(tester, 'Widget');
    await tapText(tester, 'Display off'); // The last one in the list.
    expect(blocks()[2].buttons[6]!.action, const RunCommand(SystemCommand.displayOff));
    editor.readings.windowVisible = false;
  });

  testWidgets('an agent can be swapped for another, and its name follows', (tester) async {
    await open(tester);
    await tap(tester, empty(1, 0));
    await tapText(tester, 'Widget');
    await tapText(tester, 'Claude');
    expect(blocks()[1].buttons.single!.action, claude);
    await tapText(tester, 'Codex');
    expect((blocks()[1].buttons.single!.action, labels(1).single), (codex, 'Codex'));
    expect(agents.asked, ['claude', 'codex']);
    agents.found = [];
    await editor.refresh();
    await tap(tester, button('Copy'));
    await tap(tester, button('Codex'));
    expect(find.text('This agent is no longer on this Mac.'), findsOneWidget);
    editor.readings.windowVisible = false;
  });

  testWidgets('a system page is one step', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('Add page'));
    await tap(tester, find.text('System page'));
    expect(editor.config.pages.last.name, 'System');
    expect(button('Claude'), findsOneWidget);
    expect(button('Focus timer'), findsOneWidget);
    for (final turn in ['Show the phone on its side', 'Show the phone upright']) {
      await tap(tester, find.byTooltip(turn));
    }
    editor.undo();
    await tester.pumpAndSettle();
    expect(editor.config.pages, hasLength(1));
    expect(editor.canUndo, isFalse);
    editor.readings.windowVisible = false;
  });

  testWidgets('the settings menu: accent, and what really opens at login', (tester) async {
    await open(tester);
    await tap(tester, find.byTooltip('Settings'));
    final check = find.descendant(of: find.byTooltip('Pink'), matching: find.byIcon(LucideIcons300.check));
    expect(check, findsNothing);
    await tap(tester, find.byTooltip('Pink'));
    expect(check, findsOneWidget);
    expect(editor.layout.value.accent, DeckAccent.pink);
    expect(DeckColors.of(tester.element(find.byType(DeckPreview))).accent, DeckColors.shade(DeckAccent.pink, Brightness.light));

    bool checked() => tester.getSemantics(find.text('Open at login')).flagsCollection.isChecked == CheckedState.isTrue;
    expect(checked(), isFalse);
    await tap(tester, find.text('Open at login'));
    expect((mac.atLogin, checked()), (true, true));
    mac.refuses = true;
    await tap(tester, find.text('Open at login'));
    expect((mac.atLogin, checked()), (true, true));
    expect(find.textContaining('macOS did not allow it'), findsOneWidget);
  });

  testWidgets('a button moved by the phone stays selected, with its name being typed', (tester) async {
    await open(tester);
    await tap(tester, button('Copy'));
    await tester.enterText(field('Copy'), 'Dup');
    expect(await editor.moveFromPhone(blocks()[2].buttons.first!.id, blocks()[2].id, 6), PressStatus.ok);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Dup')).focusNode!.hasFocus, isTrue);
    await tester.enterText(field('Dup'), 'Duplicate');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(labels(2)[6], 'Duplicate');
  });
}
