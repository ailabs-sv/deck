import 'dart:typed_data';

import 'package:deck_host/deck_config.dart';
import 'package:deck_host/deck_editor.dart';
import 'package:deck_host/readings.dart';
import 'package:deck_host/serve.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

import 'support.dart';

class _BrokenMac extends FakeMacActions {
  @override
  Future<MacActionResult> openApp(String bundleId, {int? display}) => throw StateError('plugin gone');
}

/// Lets no window be moved and no media key be pressed.
class _StrictMac extends FakeMacActions {
  MacActionResult onMove = MacActionResult.cannotMove;
  @override
  Future<MacActionResult> openApp(String bundleId, {int? display}) async {
    final result = await super.openApp(bundleId, display: display);
    return display == null ? result : onMove;
  }

  @override
  Future<MacActionResult> runCommand(SystemCommand command) async {
    await super.runCommand(command);
    return accessibility ? MacActionResult.ok : MacActionResult.needsPermission;
  }
}

class _SlowIcons extends FakeMacActions {
  @override
  Future<Uint8List?> appIcon(String bundleId, {int size = 128}) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return super.appIcon(bundleId);
  }
}

/// Lets messages travel in real time.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

final onePanel = const DeckConfig.blank().addBlock(1, BlockSize.panel)!.addRow(2)!;
Spot spot(int index) => (block: onePanel.blocks.single.id, index: index);

class _SizedIcons extends FakeMacActions {
  final sizes = <int>[];
  @override
  Future<Uint8List?> appIcon(String bundleId, {int size = 128}) async {
    sizes.add(size);
    return Uint8List.fromList([...FakeMacActions.pixel, size & 0xff]);
  }
}

void main() {
  test('the first deck starts with what is open', () async {
    final mac = FakeMacActions()..openApps = const OpenApps(running: {'com.apple.Notes'}, active: 'com.apple.Notes');
    final editor = await DeckEditor.open(mac, MemoryStore());
    expect(editor.config.buttons.take(2).map((b) => b.label), ['Notes', 'Safari']);
    expect(editor.activity.value.active, {editor.config.buttons.first.id});
    editor.dispose();
  });

  test('a press runs the action and reports how it went', () async {
    final mac = FakeMacActions();
    final editor = await DeckEditor.open(mac, MemoryStore(onePanel));
    Future<(PressStatus, String)> press(ButtonAction action) async {
      final spot = editor.config.pages.first.firstFreeSpot!;
      editor.setAction(spot, action);
      mac.calls.clear();
      return (await editor.press(editor.config.buttonAt(spot)!.id), mac.calls.join());
    }

    expect(await press(const OpenApp('com.apple.Notes', name: 'Notes')), (PressStatus.ok, 'openApp com.apple.Notes'));
    expect((await press(const OpenApp('gone', name: 'Gone'))).$1, PressStatus.appNotFound);
    expect(await press(const OpenUrl('https://a.com')), (PressStatus.ok, 'openUrl https://a.com'));
    expect(await press(const SendShortcut(KeyCombo.copy)), (PressStatus.ok, 'sendKeys ⌘C'));
    mac.accessibility = false;
    expect((await press(const SendShortcut(KeyCombo.paste))).$1, PressStatus.needsPermission);
    expect(await editor.press(9999), PressStatus.unknownKey);
    editor.dispose();

    final broken = await DeckEditor.open(_BrokenMac(), MemoryStore());
    expect(await broken.press(broken.config.buttons.first.id), PressStatus.failed);
    broken.dispose();
  });

  testWidgets('typing is saved and published once, after it pauses', (tester) async {
    final store = MemoryStore();
    final editor = await DeckEditor.open(FakeMacActions(), store);
    final id = editor.config.buttons.first.id;
    var published = 0;
    editor.layout.addListener(() => published++);
    final savesBefore = store.saves;

    for (final text in ['S', 'Su', 'Sur', 'Surf']) {
      editor.edit(editor.config.updateButton(id, (b) => b.copyWith(label: text)), typing: true);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect((published, store.saves - savesBefore), (0, 0));
    await tester.pump(DeckEditor.typingPause);
    expect((published, store.saves - savesBefore), (1, 1));
    expect(editor.layout.value.keys.first.label, 'Surf');

    // Quitting does not wait for the pause.
    editor.edit(editor.config.updateButton(id, (b) => b.copyWith(label: 'Web')), typing: true);
    await editor.flush();
    expect(store.saved!.button(id)!.label, 'Web');
    editor.dispose();
  });

  testWidgets('a new app is published once, with its icon', (tester) async {
    final editor = await DeckEditor.open(FakeMacActions(), MemoryStore(onePanel));
    editor.dispose();

    final opening = DeckEditor.open(_SlowIcons(), MemoryStore(onePanel));
    await tester.pump();
    final slow = await opening;
    final layouts = <DeckLayout>[];
    slow.layout.addListener(() => layouts.add(slow.layout.value));
    slow.setAction(spot(0), const OpenApp('com.apple.Notes', name: 'Notes'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(layouts, isEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    expect(layouts.single.keys.single.iconHash, contentHash(FakeMacActions.pixel));
    slow.dispose();
  });

  testWidgets('an uninstalled app keeps its button and recovers', (tester) async {
    final mac = FakeMacActions();
    final editor = await DeckEditor.open(mac, MemoryStore());
    final all = mac.apps;
    mac.apps = const [];
    await editor.refresh();
    expect(editor.icons.isMissing('com.apple.Safari'), isTrue);
    expect(editor.layout.value.keys.first, isA<DeckKey>().having((k) => k.label, 'label', 'Safari').having((k) => k.iconHash, 'icon', null));

    mac.apps = all;
    await editor.refresh();
    expect(editor.icons.isMissing('com.apple.Safari'), isFalse);
    expect(editor.layout.value.keys.first.iconHash, isNotNull);
    editor.dispose();
  });

  test('an edit reaches the phone, with its icon, and its press runs', () async {
    final mac = FakeMacActions();
    final editor = await DeckEditor.open(mac, MemoryStore(onePanel));
    final (macLink, phoneLink) = FakeLink.pair();
    final phone = DeckSession(link: phoneLink, cache: MemoryCache());
    final host = await serve(editor, macLink, hostName: 'Mac');
    await phone.start();
    macLink.setStatus(LinkStatus.connected);
    await settle();
    expect(phone.layout.keys, isEmpty);

    editor.setAction(spot(2), const OpenApp('com.apple.Notes', name: 'Notes'));
    await settle();
    final key = phone.layout.pages.single.blocks.single.keys[2]!;
    expect(key.label, 'Notes');
    expect(phone.icon(key.iconHash!), FakeMacActions.pixel);

    expect(await phone.press(key.id), PressStatus.ok);
    expect(mac.calls, ['openApp com.apple.Notes']);
    await settle();
    expect(phone.activity, DeckActivity(running: {key.id}, active: {key.id}));

    // Another button for the same app: the activity has to follow the layout.
    editor.setAction(spot(3), const OpenApp('com.apple.Notes', name: 'Notes'));
    await settle();
    expect(phone.activity.active, {key.id, phone.layout.pages.single.blocks.single.keys[3]!.id});

    editor.edit(editor.config.removeButton(key.id));
    await settle();
    expect(await phone.press(key.id), PressStatus.unknownKey);

    phone.dispose();
    await host.dispose();
    editor.dispose();
  });

  testWidgets('undo and redo, with a run of typing as one step', (tester) async {
    final store = MemoryStore(onePanel);
    final editor = await DeckEditor.open(FakeMacActions(), store);
    expect(editor.canUndo, isFalse);
    editor.setAction(spot(0), copy);
    final id = editor.config.buttons.single.id;
    for (final text in ['D', 'Du', 'Dup']) {
      editor.edit(editor.config.updateButton(id, (b) => b.copyWith(label: text)), typing: true);
    }
    editor.undo();
    expect(editor.config.button(id)!.label, 'Copy');
    await tester.pump();
    expect(editor.layout.value.keys.single.label, 'Copy');
    editor.undo();
    expect(editor.config.buttons, isEmpty);

    editor.redo();
    editor.redo();
    expect(editor.config.button(id)!.label, 'Dup');
    expect(editor.canRedo, isFalse);

    // A new edit after undoing must not reuse the id the phone already saw.
    editor.undo();
    editor.undo();
    editor.setAction(spot(0), reload);
    expect(editor.config.buttons.single.id, greaterThan(id));
    expect(editor.canRedo, isFalse);
    await editor.flush();
    expect(store.saved!.toJson(), editor.config.toJson());
    editor.dispose();
  });

  testWidgets('a big block has a sharper icon', (tester) async {
    final mac = _SizedIcons();
    final editor = await DeckEditor.open(mac, MemoryStore(const DeckConfig.blank().addBlock(1, BlockSize.wide)!));
    final block = editor.config.blocks.single.id;
    editor.setAction((block: block, index: 0), const OpenApp('com.apple.Notes', name: 'Notes'));
    editor.edit(editor.config.resizeBlock(block, BlockSize.big)!);
    await tester.pump();
    expect(mac.sizes, [192, 256]);
    expect(editor.icons.byHash(editor.layout.value.keys.single.iconHash!)!.last, 0);
    editor.dispose();
  });

  test('a tap on a widget or a command does its job', () async {
    final mac = FakeMacActions()..apps = const [
        MacApp(bundleId: 'com.apple.ActivityMonitor', name: 'Activity Monitor', path: ''),
        MacApp(bundleId: 'com.apple.iCal', name: 'Calendar', path: ''),
      ];
    final opened = <String>[];
    var opens = true;
    final editor = await DeckEditor.open(
      mac,
      MemoryStore(deckOf([for (final k in WidgetKind.values) if (k != WidgetKind.agent) ShowWidget(k)])),
      openSettings: (url) async {
        opened.add(url);
        return opens;
      },
    );
    int id(WidgetKind k) => editor.config.buttons.firstWhere((b) => b.action == ShowWidget(k)).id;
    Future<String> tap(WidgetKind kind) async {
      mac.calls.clear();
      opened.clear();
      expect(await editor.press(id(kind)), PressStatus.ok);
      return [...mac.calls, ...opened].join();
    }

    for (final k in [WidgetKind.cpu, WidgetKind.memory, WidgetKind.network]) {
      expect(await tap(k), 'openApp com.apple.ActivityMonitor');
    }
    expect(await tap(WidgetKind.clock), 'openApp com.apple.iCal');
    expect(await tap(WidgetKind.disk), 'x-apple.systempreferences:com.apple.settings.Storage');
    expect(await tap(WidgetKind.battery), 'x-apple.systempreferences:com.apple.Battery-Settings.extension');
    opens = false;
    expect(await editor.press(id(WidgetKind.disk)), PressStatus.failed);

    DeckReading shown(WidgetKind k) => editor.readings.values.value[id(k)]!;
    expect(await tap(WidgetKind.caffeine), 'keepAwake true');
    expect(shown(WidgetKind.caffeine).on, isTrue);
    expect(await tap(WidgetKind.microphone), 'setMicMuted true');
    expect(shown(WidgetKind.microphone).on, isTrue);
    expect(await tap(WidgetKind.timer), '');
    expect(shown(WidgetKind.timer).detail, 'Tap to pause');

    expect(await editor.run(const RunCommand(SystemCommand.next)), PressStatus.ok);
    expect(mac.calls, ['runCommand next']);
    editor.dispose();
    await settle();
    expect(mac.awake, isFalse);
  });

  testWidgets('a monitor that an app cannot go to, and permission for that', (tester) async {
    final mac = _StrictMac()..accessibility = false;
    final editor = await DeckEditor.open(mac, MemoryStore(deckOf(const [OpenApp('com.apple.Notes', name: 'Notes')])));
    final id = editor.config.buttons.single.id;
    expect(editor.displays.value.map((d) => d.id), [1, 2]);
    expect(await editor.press(id, 2), PressStatus.cannotMove);
    expect(mac.calls, ['openApp com.apple.Notes on 2']);
    expect(editor.needsAccessibility, isFalse);

    mac.onMove = MacActionResult.needsPermission;
    expect(await editor.press(id, 2), PressStatus.needsPermission);
    await tester.pump();
    expect(editor.needsAccessibility, isTrue);
    mac.accessibility = true;
    await tester.pump(const Duration(seconds: 1));
    expect(editor.needsAccessibility, isFalse);

    mac.accessibility = false;
    expect(await editor.run(const RunCommand(SystemCommand.playPause)), PressStatus.needsPermission);
    await tester.pump();
    expect(editor.needsAccessibility, isTrue);
    editor.dispose();
  });

  testWidgets('a button dragged on the phone', (tester) async {
    final store = MemoryStore(onePanel);
    final editor = await DeckEditor.open(FakeMacActions(), store);
    editor.setAction(spot(0), copy);
    editor.setAction(spot(1), reload);
    await tester.pump();
    final [a, b] = [for (final x in editor.config.buttons) x.id];

    for (final (id, block, index, status) in [
      (999, spot(0).block, 0, PressStatus.unknownKey),
      (a, 999, 0, PressStatus.failed),
      (a, 1, 0, PressStatus.failed), // A page.
      (a, spot(0).block, 8, PressStatus.failed),
      (a, spot(0).block, -1, PressStatus.failed),
    ]) {
      final before = editor.config;
      expect(await editor.moveFromPhone(id, block, index), status);
      expect(editor.config, same(before));
    }
    expect(await editor.moveFromPhone(a, spot(0).block, 0), PressStatus.ok, reason: 'where it already is');

    // A name being typed goes with the move, and both can be undone.
    editor.edit(editor.config.updateButton(a, (x) => x.copyWith(label: 'Dupl')), typing: true);
    final moved = await editor.moveFromPhone(a, spot(0).block, 1);
    expect(moved, PressStatus.ok);
    List<String?> labels() => [for (final k in editor.layout.value.pages.single.blocks.single.keys.take(2)) k?.label];
    expect(labels(), ['Shortcut', 'Dupl']);
    expect(store.saved!.button(a)!.label, 'Dupl');
    editor.undo();
    await tester.pump();
    expect(labels(), ['Dupl', 'Shortcut']);
    editor.undo();
    await tester.pump();
    expect(labels(), ['Copy', 'Shortcut']);
    expect(editor.config.spotOf(b), spot(1));
    editor.dispose();
  });

  testWidgets('a move is only done when the phone can have the new layout', (tester) async {
    var config = onePanel.addBlock(1, BlockSize.big)!;
    config = config.withButton(const OpenApp('com.apple.Notes', name: 'Notes'), spot(0));
    final opening = DeckEditor.open(_SlowIcons(), MemoryStore(config));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final editor = await opening;
    final big = config.blocks.last.id, id = config.buttons.single.id;
    PressStatus? status;
    // The icon is needed in another size first.
    editor.moveFromPhone(id, big, 0).then((s) => status = s).ignore();
    await tester.pump(const Duration(milliseconds: 100));
    editor.setAccent(DeckAccent.teal); // Publishes over it.
    await tester.pump(const Duration(milliseconds: 100));
    expect(status, isNull);
    await tester.pump(const Duration(milliseconds: 100));
    expect(status, PressStatus.ok);
    expect(editor.layout.value.pages.single.blocks.last.keys.single!.id, id);
    editor.dispose();
  });

  test('accent: an edit like any other', () async {
    final editor = await DeckEditor.open(FakeMacActions(), MemoryStore(onePanel));
    editor.setAccent(DeckAccent.indigo);
    expect(editor.canUndo, isFalse);
    editor.setAccent(DeckAccent.pink);
    await settle();
    expect((editor.accent.value, editor.layout.value.accent), (DeckAccent.pink, DeckAccent.pink));
    editor.undo();
    expect(editor.accent.value, DeckAccent.indigo);
    editor.redo();
    await editor.flush();
    expect(editor.config.accent, DeckAccent.pink);
    editor.dispose();
  });

  test('readings, moves, monitors and the accent go all the way to the phone and back', () async {
    final mac = FakeMacActions(), agents = FakeAgents();
    agents.answers['claude'] = () async => const DeckReading(text: '62%', level: .62);
    final editor = await DeckEditor.open(
      mac,
      MemoryStore(onePanel.withButton(claude, spot(0)).withButton(copy, spot(1))),
      readings: Readings(mac, agents: agents)..windowVisible = false,
    );
    final [agent, plain] = [for (final b in editor.config.buttons) b.id];
    final (macLink, phoneLink) = FakeLink.pair();
    final phone = DeckSession(link: phoneLink, cache: MemoryCache());
    final host = await serve(editor, macLink, hostName: 'Mac');
    await phone.start();
    await settle();
    expect(agents.asked, isEmpty, reason: 'nobody is looking');
    macLink.setStatus(LinkStatus.connected);
    await settle();
    expect(phone.reading(agent).value, const DeckReading(text: '62%', level: .62));
    expect(phone.displays, editor.displays.value);

    // A widget added while connected: its reading must not arrive before it.
    editor.setAction(spot(2), const ShowWidget(WidgetKind.caffeine));
    await settle();
    final caffeine = phone.layout.keys.last;
    expect(caffeine.widget, DeckWidget.toggle);
    expect(phone.reading(caffeine.id).value, const DeckReading(text: 'Off', on: false));
    expect(await phone.press(caffeine.id), PressStatus.ok);
    expect(phone.reading(caffeine.id).value!.on, isTrue, reason: 'there before the answer');

    final block = phone.layout.pages.single.blocks.single.id;
    expect(await phone.move(plain, block: block, index: 0), PressStatus.ok);
    expect([for (final k in phone.layout.pages.single.blocks.single.keys.take(2)) k!.id], [plain, agent]);
    expect(await phone.move(plain, block: block, index: 99), PressStatus.failed);
    expect(await phone.move(12345, block: block, index: 1), PressStatus.unknownKey);

    phone.setAccent(DeckAccent.amber);
    await settle();
    expect((phone.layout.accent, editor.config.accent), (DeckAccent.amber, DeckAccent.amber));

    mac.displays = [mac.displays.first];
    await settle();
    expect(phone.displays.single.name, 'Studio Display');

    macLink.setStatus(LinkStatus.searching);
    expect(editor.readings.phoneConnected, isFalse);
    phone.dispose();
    await host.dispose();
    editor.dispose();
    await settle();
  });
}
