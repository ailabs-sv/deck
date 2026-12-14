import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'fake_system.dart';
import 'theme_choice.dart';

/// The deck without a Mac, for `--dart-define=FAKE=true`. Hold the strip to
/// choose what the pretend Mac does. `ICONS=/folder/of/pngs` gives it real
/// app icons on a simulator.
class FakeDeckApp extends StatefulWidget {
  const FakeDeckApp({super.key, required this.theme});

  final ThemeChoice theme;

  @override
  State<FakeDeckApp> createState() => _FakeDeckAppState();
}

class _FakeDeckAppState extends State<FakeDeckApp> {
  final _mac = _FakeMac();

  @override
  void initState() {
    super.initState();
    unawaited(_mac.sendIcons());
  }

  @override
  void dispose() {
    _mac.dispose();
    super.dispose();
  }

  void _showControls(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ListenableBuilder(
              listenable: _mac,
              builder: (context, _) {
                /// Closes the sheet first, so that there is something to see.
                Widget action(String name, FutureOr<void> Function() run) => ActionChip(
                      label: Text(name),
                      onPressed: () async {
                        Navigator.pop(context);
                        await Future<void>.delayed(const Duration(milliseconds: 900));
                        await run();
                      },
                    );
                Widget choice(String name, bool on, void Function(bool on) set) => ChoiceChip(
                      label: Text(name),
                      selected: on,
                      onSelected: (on) => _mac.update(() => set(on)),
                    );
                return Wrap(spacing: 8, children: [
                  for (final s in LinkStatus.values) action(s.name, () => _mac.update(() => _mac.status = s)),
                  action('drop 0.8 s', () async {
                    _mac.update(() => _mac.status = LinkStatus.searching);
                    await Future<void>.delayed(const Duration(milliseconds: 800));
                    _mac.update(() => _mac.status = LinkStatus.connected);
                  }),
                  for (final r in PressStatus.values)
                    choice('press ${r.name}', _mac.result == r, (_) => _mac.result = r),
                  choice('slow answers', _mac.slow, (on) => _mac.slow = on),
                  choice('two monitors', _mac.monitors.length > 1, (on) => _mac.monitors = on ? sampleDisplays : [sampleDisplays.first]),
                  choice('apps never open', _mac.neverOpens, (on) => _mac.neverOpens = on),
                  action('Cmd+Tab', _mac.nextApp),
                  action('other app in front', () => _mac.update(() => _mac.front = null)),
                  action('quit all apps', () => _mac.update(() {
                        _mac
                          ..running = {}
                          ..front = null;
                      })),
                  action('move blocks', () => _mac.show(listEquals(_mac.layout.pages, _edited.pages) ? _layout : _edited)),
                  action('normal page', () => _mac.show(_layout)),
                  action('few buttons', () => _mac.show(_few)),
                  action('empty page', () => _mac.show(const DeckLayout(pages: [DeckPage(name: 'Main', blocks: [])]))),
                  action('long names', () => _mac.show(_long)),
                  action('first run', () => _mac.update(() {
                        _mac
                          ..layout = DeckLayout.empty
                          ..hostName = null
                          ..status = LinkStatus.searching;
                      })),
                  action('icons again', _mac.sendIcons),
                ]);
              },
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) =>
      DeckApp(controller: _mac, theme: widget.theme, onStripLongPress: _showControls);
}

class _FakeMac extends ChangeNotifier implements DeckController {
  _FakeMac() {
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _read());
    _read();
  }

  @override
  DeckLayout layout = _layout;
  @override
  LinkStatus status = LinkStatus.connected;
  @override
  String? hostName = 'MacBook';
  final _icons = <String, Uint8List>{};
  late final Timer _clock;
  final _readings = <int, ValueNotifier<DeckReading?>>{};
  var _on = {108};
  List<DeckDisplay> monitors = sampleDisplays;

  /// Names of apps.
  var running = {'Cursor', 'Figma', 'Chrome', 'Slack', 'Ghostty', 'Claude', 'Linear'};
  String? front = 'Cursor';

  var result = PressStatus.ok, slow = false, neverOpens = false;

  @override
  DeckActivity get activity => status != LinkStatus.connected
      ? DeckActivity.none
      : DeckActivity(
          running: {for (final k in layout.keys) if (k.isApp && running.contains(k.label)) k.id},
          active: {for (final k in layout.keys) if (k.isApp && k.label == front) k.id},
        );

  @override
  List<DeckDisplay> get displays => status == LinkStatus.connected ? monitors : const [];

  @override
  ValueNotifier<DeckReading?> reading(int keyId) => _readings.putIfAbsent(keyId, () => ValueNotifier(null));

  void _read() {
    if (status != LinkStatus.connected) return;
    fakeReadings(_clock.tick, _on, DateTime.now()).forEach((id, r) => reading(id).value = r);
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Uint8List? icon(String hash) => _icons[hash];

  void update(void Function() change) {
    change();
    notifyListeners();
  }

  void show(DeckLayout next) {
    update(() => layout = DeckLayout(pages: [for (final p in next.pages) _withIcons(p)], accent: layout.accent));
    unawaited(_sendMissing());
  }

  @override
  void setAccent(DeckAccent accent) => Timer(const Duration(milliseconds: 50), () {
        if (status == LinkStatus.connected) update(() => layout = DeckLayout(pages: layout.pages, accent: accent));
      });

  @override
  Future<PressStatus> move(int keyId, {required int block, required int index}) async {
    await Future<void>.delayed(Duration(milliseconds: slow ? 2000 : 50));
    if (status != LinkStatus.connected) return PressStatus.offline;
    if (result != PressStatus.ok) return result;
    final moving = layout.keys.where((k) => k.id == keyId).firstOrNull;
    final target = layout.pages.expand((p) => p.blocks).where((b) => b.id == block).firstOrNull;
    if (moving == null || target == null || index < 0 || index >= target.keys.length) return PressStatus.unknownKey;
    final there = target.keys[index];
    show(DeckLayout(pages: [
      for (final p in layout.pages)
        DeckPage(name: p.name, blocks: [
          for (final b in p.blocks)
            DeckBlock(id: b.id, size: b.size, keys: [
              for (final (i, k) in b.keys.indexed)
                if (b.id == block && i == index) moving else if (k?.id == keyId) there else k,
            ]),
        ]),
    ]));
    return PressStatus.ok;
  }

  void nextApp() {
    final apps = [...running];
    if (apps.isNotEmpty) update(() => front = apps[(apps.indexOf(front ?? '') + 1) % apps.length]);
  }

  @override
  Future<PressStatus> press(int keyId, {int? display}) async {
    await Future<void>.delayed(Duration(milliseconds: slow ? 2000 : 40));
    if (status != LinkStatus.connected) return PressStatus.offline;
    if (result != PressStatus.ok) return result;
    final key = layout.keys.where((k) => k.id == keyId).firstOrNull;
    if (key == null) return PressStatus.unknownKey;
    if (key.isApp) unawaited(_open(key.label));
    if (key.widget == DeckWidget.toggle) {
      _on = _on.contains(keyId) ? ({..._on}..remove(keyId)) : {..._on, keyId};
      _read();
    }
    return PressStatus.ok;
  }

  Future<void> _open(String app) async {
    if (!running.contains(app)) {
      if (neverOpens) return;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    update(() {
      running = {...running, app};
      front = app;
    });
  }

  /// Late, like over Bluetooth, so that the glyphs show first.
  Future<void> sendIcons() async {
    update(_icons.clear);
    await _sendMissing();
  }

  Future<void> _sendMissing() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    for (final key in layout.keys.toList()) {
      final hash = key.iconHash;
      if (hash == null || _icons.containsKey(hash)) continue;
      final png = await _iconOf(key.label, _apps.indexOf(key.label));
      update(() => _icons[hash] = png);
    }
  }
}

const _apps = [
  'Cursor', 'Figma', 'Chrome', 'Slack', 'Ghostty', 'Notion', 'Linear', 'Claude', 'Discord', 'Raycast', //
  'Xcode', 'Granola', 'Calendar', 'Music',
];

/// Like the real Mac, which sends every size its own picture.
String _hash(String app, [BlockSize size = BlockSize.panel]) => contentHash('$app ${size.name}'.codeUnits);

DeckKey _app(int id, String name, [BlockSize size = BlockSize.panel]) =>
    DeckKey(id: id, label: name, isApp: true, iconHash: _hash(name, size));

DeckPage _withIcons(DeckPage page) => DeckPage(name: page.name, blocks: [
      for (final b in page.blocks)
        DeckBlock(id: b.id, size: b.size, keys: [for (final k in b.keys) k != null && k.isApp ? _app(k.id, k.label, b.size) : k]),
    ]);

final _main = _withIcons(sampleLayout.pages.first);

/// The second page of the approved mockup.
final _design = DeckPage(name: 'Design', blocks: [
  DeckBlock(id: 201, size: BlockSize.panel, keys: [
    for (final (i, app) in const ['Figma', 'Cursor', 'Chrome', 'Notion', 'Slack', 'Linear', 'Claude', 'Music'].indexed)
      _app(40 + i, app),
  ]),
  const DeckBlock(id: 202, size: BlockSize.panel, keys: [
    DeckKey(id: 50, label: 'Copy', glyph: DeckGlyph.copy),
    DeckKey(id: 51, label: 'Paste', glyph: DeckGlyph.paste),
    DeckKey(id: 52, label: 'Undo', glyph: DeckGlyph.undo),
    DeckKey(id: 53, label: 'Redo', glyph: DeckGlyph.redo),
  ]),
  for (final (i, (name, combo)) in const [
    ('Frame', 'F'), ('Text', 'T'), ('Auto layout', '⇧A'), ('Component', '⌥⌘K'), //
    ('Zoom to fit', '⇧1'), ('Outline', '⇧O'), ('Group', '⌘G'), ('Ungroup', '⇧⌘G'),
  ].indexed)
    DeckBlock(id: 210 + i, size: BlockSize.wide, keys: [
      DeckKey(id: 60 + i, label: name, glyph: DeckGlyph.keyboard, combo: combo),
    ]),
]);

final _layout = DeckLayout(pages: [_main, _design, fakeSystemPage]);

/// The same buttons in other places, one gone and one new.
final _edited = DeckLayout(pages: [
  DeckPage(name: 'Main', blocks: [
    for (final i in const [2, 3, 0, 1, 5, 4, 6]) _main.blocks[i],
    const DeckBlock(id: 301, size: BlockSize.wide, keys: [DeckKey(id: 90, label: 'Mute', glyph: DeckGlyph.mute)]),
  ]),
  _design,
  fakeSystemPage,
]);

final _few = DeckLayout(pages: [
  DeckPage(name: 'Few', blocks: [
    _main.blocks[0],
    DeckBlock(id: 401, size: BlockSize.panel, keys: [_app(91, 'Slack'), null, null, _app(92, 'Music')]),
  ]),
]);

final _long = DeckLayout(pages: [
  for (final (p, name) in const ['Everything for editing videos', 'Meetings', 'Development', 'Writing', 'Music'].indexed)
    DeckPage(name: name, blocks: [
      for (final (b, size) in const [BlockSize.big, BlockSize.big, BlockSize.panel, BlockSize.wide, BlockSize.wide].indexed)
        DeckBlock(id: 1000 + p * 100 + b, size: size, keys: [
          for (var k = 0; k < (size == BlockSize.panel ? 8 : 1); k++)
            DeckKey(
              id: 10000 + p * 1000 + b * 100 + k,
              label: const [
                'Export the selected clips as ProRes',
                'Donaudampfschifffahrt',
                'Toggle Picture in Picture',
                'OK',
              ][(b + k) % 4],
              glyph: DeckGlyph.values[b * 3 + k],
            ),
        ]),
    ]),
]);

const _iconFolder = String.fromEnvironment('ICONS');

/// The real icon, or a plain tile with a letter and a macOS icon's margin.
Future<Uint8List> _iconOf(String app, int index) async {
  if (_iconFolder.isNotEmpty) {
    for (final name in [app, 'Google_$app']) {
      final file = File('$_iconFolder/$name.png');
      if (await file.exists()) return file.readAsBytes();
    }
  }
  const size = 256.0;
  final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
  final hue = HSLColor.fromAHSL(1, index * 360 / _apps.length, .6, .5).toColor();
  canvas.drawRSuperellipse(
    RSuperellipse.fromRectAndRadius(const Rect.fromLTWH(0, 0, size, size).deflate(22), const Radius.circular(50)),
    Paint()..color = hue,
  );
  final letter = TextPainter(
    text: TextSpan(text: app[0], style: deckText(size: 130, color: const Color(0xFFFFFFFF))),
    textDirection: TextDirection.ltr,
  )..layout();
  letter.paint(canvas, Offset((size - letter.width) / 2, (size - letter.height) / 2));
  final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
