import 'dart:convert';
import 'dart:io';

import 'package:deck_host/config_store.dart';
import 'package:deck_host/deck_config.dart';
import 'package:deck_host/deck_editor.dart';
import 'package:deck_host/shortcuts.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

import 'support.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('deck_store_test'));
  tearDown(() {
    Process.runSync('chmod', ['-R', 'u+rwx', dir.path]);
    dir.deleteSync(recursive: true);
  });

  ConfigStore store() => ConfigStore(dir);
  File file() => File('${dir.path}/deck.json');

  test('a deck with every kind of action survives a save and load', () async {
    var config = defaultConfig(await FakeMacActions().listApps(), OpenApps.none).addPage('Wëb 🌍')!;
    final page = config.pages.last.id;
    config = config.addBlock(page, BlockSize.big)!.addBlock(page, BlockSize.panel)!;
    config = config.withButton(const OpenUrl('https://a.com'), (block: config.blocks.last.id, index: 3));
    final first = store();
    await first.load();
    await first.save(config);

    final loaded = await store().load();
    expect(loaded!.toJson(), config.toJson());
    expect(jsonDecode(file().readAsStringSync())['version'], 2);
    expect(dir.listSync(), hasLength(1), reason: 'the temporary file is gone');
  });

  final valid = const DeckConfig.blank().addBlock(1, BlockSize.panel)!.toJson();
  final page = (valid['pages']! as List).first as Map;
  final block = (page['blocks']! as List).first as Map;
  String withBlocks(List<Map> blocks) => jsonEncode({
        ...valid,
        'nextId': 100,
        'pages': [
          {...page, 'blocks': blocks},
        ],
      });
  final damaged = {
    'cut off': '{"version":2,"pages":[',
    'not an object': '[]',
    'from another version': jsonEncode({...valid, 'version': 3}),
    'half a panel row': withBlocks([
      {...block, 'buttons': [null, null]},
    ]),
    'too full': withBlocks([
      for (var i = 10; i < 19; i++) {...block, 'id': i},
    ]),
    'duplicate id': withBlocks([block, block]),
    'id counter behind': jsonEncode({...valid, 'nextId': 1}),
  };
  for (final MapEntry(:key, :value) in damaged.entries) {
    test('a damaged file ($key) is kept aside and replaced by the default', () async {
      file().writeAsStringSync(value);
      final editor = await DeckEditor.open(FakeMacActions(), store());
      await editor.flush();

      final kept = dir.listSync().whereType<File>().where((f) => f.path.contains('deck-damaged-')).single;
      expect(kept.readAsStringSync(), value);
      expect(editor.notice, contains(kept.path));
      expect(editor.config.buttons, isNotEmpty);
      expect((await store().load())!.toJson(), editor.config.toJson());
      editor.dispose();
    });
  }

  test('an unreadable file that cannot be moved is never overwritten', () async {
    file().writeAsStringSync('damaged');
    Process.runSync('chmod', ['500', dir.path]);
    final editor = await DeckEditor.open(FakeMacActions(), store());
    expect(editor.notice, contains('will not be saved'));
    Process.runSync('chmod', ['700', dir.path]);

    editor.edit(editor.config.addPage('New')!);
    await editor.flush();
    expect(file().readAsStringSync(), 'damaged');
    editor.dispose();
  });

  test('a deck saved before there were widgets and accents loads unchanged', () async {
    const old = '''
{"version": 2, "nextId": 9, "pages": [
  {"id": 1, "name": "Main", "blocks": [
    {"id": 2, "size": "big", "buttons": [
      {"id": 3, "label": "Web", "glyph": "app", "action": {"type": "app", "bundleId": "com.apple.Safari", "name": "Safari"}}
    ]},
    {"id": 4, "size": "panel", "buttons": [
      {"id": 5, "label": "Copy", "glyph": "copy",
        "action": {"type": "shortcut", "combo": {"keyCode": 8, "keyLabel": "C", "modifiers": ["command"]}}},
      null,
      {"id": 6, "label": "Docs", "glyph": "link", "action": {"type": "url", "url": "https://example.com/a?b=c"}},
      null
    ]}
  ]},
  {"id": 8, "name": "Empty", "blocks": []}
]}''';
    file().writeAsStringSync(old);
    final editor = await DeckEditor.open(FakeMacActions(), store());
    expect(editor.notice, isNull);
    expect(editor.config.accent, DeckAccent.indigo);
    expect(jsonDecode(jsonEncode(editor.config.toJson())), {...(jsonDecode(old) as Map), 'accent': 'indigo'});
    expect(file().readAsStringSync(), old, reason: 'reading it is no reason to write it');
    editor.dispose();

    file().writeAsStringSync(old.replaceFirst('"nextId"', '"accent": "ultraviolet", "nextId"'));
    expect((await store().load())!.accent, DeckAccent.indigo);
  });
}
