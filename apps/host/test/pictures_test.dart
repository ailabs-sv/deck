import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deck_host/deck_config.dart';
import 'package:deck_host/deck_editor.dart';
import 'package:deck_host/fake.dart';
import 'package:deck_host/live.dart';
import 'package:deck_host/main.dart';
import 'package:deck_host/readings.dart';
import 'package:deck_host/settings.dart';
import 'package:deck_host/site_icons.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Pictures of the window to look at, without running the app:
/// flutter test test/pictures_test.dart --dart-define=OUT=/some/folder
/// and, for real app icons, --dart-define=ICONS=/folder/of/pngs
const _out = String.fromEnvironment('OUT'), _icons = String.fromEnvironment('ICONS');

/// The icon font, from wherever pub put the package.
String get _lucide {
  final packages = (jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map)['packages'] as List;
  final root = packages.cast<Map>().firstWhere((p) => p['name'] == 'lucide_icons_flutter')['rootUri'] as String;
  return '${Uri.parse(root).toFilePath()}/assets/build_font/LucideVariable-w300.ttf';
}

class _RealIcons extends FakeMacActions {
  final files = {
    if (_icons.isNotEmpty) for (final f in Directory(_icons).listSync().whereType<File>())
      if (f.path.endsWith('.png')) f.path.split('/').last.replaceAll('.png', ''): f,
  };
  @override
  Future<List<MacApp>> listApps() async =>
      [for (final name in files.keys.toList()..sort()) MacApp(bundleId: name, name: name, path: '')];
  @override
  Future<Uint8List?> appIcon(String bundleId, {int size = 128}) async => files[bundleId]?.readAsBytesSync();
}

/// Every site has the icon that is in ICONS under its name.
class _Sites extends SiteIcons {
  _Sites(this.mac) : super(Directory('unused'));
  final _SiteMac mac;
  @override
  Future<Uint8List?> find(String origin, Future<bool> Function(Uint8List) usable) async =>
      mac.files[Uri.parse(origin).host.replaceAll('.com', '').replaceAll('.app', '')]?.readAsBytesSync();
}

class _SiteMac extends _RealIcons {
  @override
  Future<Uint8List?> siteTile(Uint8List image, {int size = 128}) async => image;
}

/// The demo Mac, a minute into its life, without waiting for drawn icons.
class _BusyMac extends DemoMacActions {
  @override
  Future<Uint8List?> appIcon(String bundleId, {int size = 128}) async => null;
}

void main() {
  testWidgets('pictures of websites, widths and a meeting', skip: _icons.isEmpty || _out.isEmpty, (tester) async {
    await tester.runAsync(() async {
      await loadFont();
      await loadFont('packages/lucide_icons_flutter/Lucide300', _lucide);
    });
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(1060, 900) * 2;
    addTearDown(tester.view.reset);
    withoutAnimations(tester);
    final mac = _SiteMac();
    const youtube = OpenUrl('https://youtube.com');
    var config = const DeckConfig.blank().addBlock(1, BlockSize.big)!.addBlock(1, BlockSize.wide)!.addBlock(1, BlockSize.wide)!;
    for (final a in const [youtube, youtube, ShowWidget(WidgetKind.memory)]) {
      config = config.withButton(a);
    }
    config = config.addBlock(1, BlockSize.panel)!;
    final panel = config.blocks.last.id;
    for (var i = 0; i < 3; i++) {
      config = config.addRow(panel)!;
    }
    late int cpu;
    for (final (index, action, width) in const [
      (0, ShowWidget(WidgetKind.cpu), 2), (2, youtube, 1), (3, OpenUrl('https://github.com'), 1), //
      (4, ShowWidget(WidgetKind.memory), 3), (7, OpenUrl('https://linear.app'), 1),
      (8, ShowWidget(WidgetKind.battery), 4),
      (12, ShowWidget(WidgetKind.caffeine), 2), (14, ShowWidget(WidgetKind.clock), 2),
    ]) {
      config = config.withButton(action, (block: panel, index: index));
      final id = config.buttonAt((block: panel, index: index))!.id;
      if (index == 0) cpu = id;
      if (width > 1) config = config.setWidth(id, width)!;
    }
    config = config.withLivePage(livePage(
      (bundleId: 'linear', name: 'Dia', kind: MeetingKind.meet),
      (bundleId: 'youtube', name: 'Music'),
    ));
    final editor = await DeckEditor.open(mac, MemoryStore(config),
        readings: Readings(mac, now: tester.binding.clock.now), sites: _Sites(mac));
    final window = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: window,
      child: DeckHostApp(
        editor: editor,
        linkStatus: ValueNotifier(LinkStatus.connected),
        settings: Settings(Directory('/nowhere')),
      ),
    ));
    Future<void> picture(String name) async {
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate().toList()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final image = await (window.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await tester.pump(Readings.samplePause);
    await tester.tap(find.byKey(ValueKey('button-$cpu')));
    await picture('widths');
    await tester.tap(find.byKey(ValueKey('button-${config.buttons.first.id}')));
    await picture('website');
    await tester.tap(find.text('Meeting'));
    await picture('meeting');
    await tester.pumpWidget(const SizedBox());
    editor.dispose();
  });

  for (final mode in [Brightness.dark, Brightness.light]) {
    testWidgets('pictures in ${mode.name}', skip: _out.isEmpty, (tester) async {
      await tester.runAsync(() async {
        await loadFont();
        await loadFont('packages/lucide_icons_flutter/Lucide300', _lucide);
      });
      tester.platformDispatcher.platformBrightnessTestValue = mode;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      withoutAnimations(tester);
      void size(double w, double h) => tester.view.physicalSize = Size(w, h) * 2;
      size(1060, 900);

      final window = GlobalKey(), status = ValueNotifier(LinkStatus.connected);

      Future<void> picture(String name) async {
        // Not pumpAndSettle: a measurement every two seconds never settles.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
        });
        await tester.pump(const Duration(milliseconds: 600));
        await tester.runAsync(() async {
          final image = await (window.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory(_out).createSync(recursive: true);
          File('$_out/$name-${mode.name}.png').writeAsBytesSync(data!.buffer.asUint8List());
        });
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<DeckEditor> open(MacActions mac) async {
        final editor = await DeckEditor.open(
          mac,
          MemoryStore(),
          readings: Readings(mac, agents: DemoAgentUsage(), now: tester.binding.clock.now, use24Hours: () => true),
        );
        await tester.pumpWidget(RepaintBoundary(
          key: window,
          child: DeckHostApp(
            key: ValueKey(editor),
            editor: editor,
            linkStatus: status,
            settings: Settings(Directory('/nowhere')),
          ),
        ));
        return editor;
      }

      final demo = await open(_BusyMac());
      await tap(find.byTooltip('Add page'));
      await picture('add-page');
      await tap(find.text('System page'));
      final awake = demo.config.buttons.firstWhere((b) => b.label == 'Keep awake');
      await demo.press(awake.id);
      await demo.press(demo.config.buttons.firstWhere((b) => b.label == 'Focus timer').id);
      for (var i = 0; i < 40; i++) {
        await tester.pump(Readings.samplePause);
      }
      await picture('system');
      await tap(find.byTooltip('Show the phone on its side'));
      await picture('system-sideways');
      await tap(find.byTooltip('Show the phone upright'));
      await tap(find.byTooltip('Settings'));
      await tap(find.byTooltip('Teal'));
      await picture('settings');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tap(find.byKey(ValueKey('button-${demo.config.buttons.firstWhere((b) => b.label == 'Claude').id}')));
      await picture('agent');
      await tap(find.byKey(ValueKey('button-${awake.id}')));
      await picture('toggle');
      await tap(find.text('Remove button'));
      await tap(find.text('Widget'));
      await picture('widget-tab');
      size(860, 640);
      await tester.pumpAndSettle();
      await tester.drag(find.text('Coding agents'), const Offset(0, -300));
      await picture('widget-tab-smallest');
      demo.dispose();
      size(1060, 900);

      if (_icons.isEmpty) return; // The rest is about apps.
      final mac = _RealIcons();
      final apps = mac.files.keys.toList()..sort();
      mac.openApps = OpenApps(running: {...apps.take(6)}, active: apps[4]);
      final editor = await open(mac);
      editor.edit(editor.config.addPage('Design')!.addPage('Calls')!);
      Finder button(String label) =>
          find.byKey(ValueKey('button-${editor.config.buttons.firstWhere((b) => b.label == label).id}'));

      await picture('main');
      await tap(button('Reload'));
      await picture('shortcut');
      await tap(find.byTooltip('Show the phone on its side'));
      await picture('sideways');
      await tap(find.byTooltip('Show the phone upright'));

      await tap(button('Paste'));
      editor.edit(editor.config.removeButton(editor.config.buttons.firstWhere((b) => b.label == 'Paste').id));
      status.value = LinkStatus.bluetoothOff;
      mac.accessibility = false;
      mac.files.remove(apps.last);
      await editor.refresh();
      size(860, 640);
      await picture('smallest');
      await tap(find.text('Shortcut'));
      await picture('add-shortcut');

      await tap(find.text('Design'));
      await tap(find.byType(MenuAnchor).first);
      await picture('empty-page');
      await tester.pumpWidget(const SizedBox());
      editor.dispose();
    });
  }
}
