import 'dart:convert';
import 'dart:math';

import 'package:deck_host/deck_config.dart';
import 'package:deck_host/shortcuts.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

import 'support.dart';

DeckConfig _reload(DeckConfig c) => DeckConfig.fromJson((jsonDecode(jsonEncode(c.toJson())) as Map).cast());

void main() {
  test('ids stay unique and are never reused, also after undo, save and load', () {
    var c = const DeckConfig.blank();
    final seen = <int>{c.pages.single.id};
    void fresh(int id) => expect(seen.add(id), isTrue, reason: 'id $id was used before');
    for (var round = 0; round < 5; round++) {
      final before = c;
      c = c.addBlock(c.pages.first.id, BlockSize.wide)!;
      final block = c.pages.first.blocks.single.id;
      fresh(block);
      c = c.withButton(copy);
      fresh(c.buttons.single.id);
      c = c.removeBlock(block)!.addPage('P')!;
      fresh(c.pages.last.id);
      c = _reload(before.withIdsFrom(c));
    }
  });

  test('swapping keeps ids, also between blocks and pages', () {
    var c = const DeckConfig.blank().addBlock(1, BlockSize.big)!.addBlock(1, BlockSize.panel)!.addPage('Two')!;
    c = c.addBlock(c.pages.last.id, BlockSize.wide)!;
    final [big, panel, wide] = [for (final b in c.blocks) b.id];
    c = c.withButton(copy, (block: big, index: 0)).withButton(reload, (block: panel, index: 2));
    final [a, b] = [for (final x in c.buttons) x.id];

    c = c.moveButton(a, (block: panel, index: 2));
    expect([c.spotOf(b), c.spotOf(a)], [(block: big, index: 0), (block: panel, index: 2)]);
    c = c.moveButton(a, (block: wide, index: 0));
    expect(c.buttonAt((block: panel, index: 2)), isNull);
    expect(c.spotOf(a), (block: wide, index: 0));
    expect(identical(c.moveButton(a, (block: wide, index: 0)), c), isTrue, reason: 'dropped on itself');
  });

  test('a block keeps its button when resized and its buttons when moved', () {
    var c = const DeckConfig.blank().addBlock(1, BlockSize.big)!.withButton(copy);
    final block = c.blocks.single.id, button = c.buttons.single.id;
    c = c.resizeBlock(block, BlockSize.wide)!.addBlock(1, BlockSize.panel)!.moveBlock(block, 1)!;
    expect([for (final b in c.blocks) b.size], [BlockSize.panel, BlockSize.wide]);
    expect(c.spotOf(button), (block: block, index: 0));
  });

  test('panel rows: 1 to 4, and removing takes out the right one', () {
    var c = const DeckConfig.blank().addBlock(1, BlockSize.panel)!;
    final panel = c.blocks.single.id;
    expect(c.removeRow(panel, 0), isNull);
    c = c.addRow(panel)!.addRow(panel)!.addRow(panel)!;
    expect(c.addRow(panel), isNull);
    for (var i = 0; i < 16; i++) {
      c = c.withButton(copy, (block: panel, index: i));
    }
    final ids = [for (final b in c.buttons) b.id];
    c = c.removeRow(panel, 1)!;
    expect([for (final b in c.buttons) b.id], [...ids.take(4), ...ids.skip(8)]);
  });

  test('no edit ever makes a page too full, and removing always works', () {
    final random = Random(3);
    var refused = 0;
    for (var deck = 0; deck < 150; deck++) {
      var c = const DeckConfig.blank().addPage('Two')!;
      for (var step = 0; step < 60; step++) {
        final page = c.pages[random.nextInt(2)];
        final block = page.blocks.isEmpty ? null : page.blocks[random.nextInt(page.blocks.length)];
        final DeckConfig? next;
        switch (random.nextInt(7)) {
          case 0 || 1:
            next = c.addBlock(page.id, BlockSize.values[random.nextInt(3)]);
          case 2 when block?.size == BlockSize.panel:
            next = c.addRow(block!.id);
          case 2 when block != null:
            next = c.resizeBlock(block.id, random.nextBool() ? BlockSize.big : BlockSize.wide);
          case 3 || 4 when block != null:
            next = c.moveBlock(block.id, random.nextInt(page.blocks.length));
          case 5 when block != null:
            next = c.moveBlockToPage(block.id, c.pages[random.nextInt(2)].id);
          case 6 when block != null:
            next = c.removeBlock(block.id);
            expect(next, isNotNull, reason: 'a block could not be removed from ${page.toJson()}');
          default:
            continue;
        }
        if (next == null) refused++;
        c = next ?? c;
        for (final p in c.pages) {
          expect(DeckGrid.rowsOf([for (final b in p.blocks) b.shape]), lessThanOrEqualTo(DeckGrid.maxRows));
        }
      }
      expect(_reload(c).toJson(), c.toJson());
    }
    expect(refused, greaterThan(100), reason: 'the limit was really reached');
  });

  test('reordering can make a page too full', () {
    // Wides pair up in this order, but not when something comes between them.
    var c = const DeckConfig.blank();
    for (final size in [BlockSize.wide, BlockSize.wide, BlockSize.panel]) {
      c = c.addBlock(1, size)!;
    }
    final panel = c.blocks.last.id;
    c = c.addRow(panel)!.addRow(panel)!.addRow(panel)!;
    c = c.addBlock(1, BlockSize.panel)!;
    final second = c.blocks.last.id;
    c = c.addRow(second)!.addRow(second)!;
    expect(c.pages.single.rows, DeckGrid.maxRows);
    expect(c.moveBlock(panel, 1), isNull);
    expect(c.moveBlock(panel, 0), isNotNull);
  });

  test('the last page stays, and a deck has no more pages than the phone takes', () {
    var c = const DeckConfig.blank();
    expect(c.removePage(1).pages, hasLength(1));
    while (c.pages.length < DeckLayout.maxPages) {
      c = c.addPage('P')!;
    }
    expect(c.addPage('P'), isNull);
  });

  test('the layout for the phone says nothing about what a button does', () {
    var c = const DeckConfig.blank().addBlock(1, BlockSize.big)!.addBlock(1, BlockSize.panel)!;
    final big = c.blocks.first.id, panel = c.blocks.last.id;
    const vault = OpenApp('com.secret.bundle', name: 'Vault');
    c = c
        .withButton(vault, (block: big, index: 0))
        .withButton(vault, (block: panel, index: 0))
        .withButton(const OpenUrl('https://intranet.example.com/private?token=abc'), (block: panel, index: 1))
        .withButton(reload, (block: panel, index: 2))
        .withButton(copy, (block: panel, index: 3));
    final layout = layoutOf(c, (p) => '${p.bundleId.length}-${p.pixels}');

    expect([for (final b in layout.pages.single.blocks) (b.id, b.size)], [(big, BlockSize.big), (panel, BlockSize.panel)]);
    expect([for (final k in layout.keys) k.id], [for (final b in c.buttons) b.id]);
    expect([for (final k in layout.keys) k.isApp], [true, true, false, false, false]);
    expect([for (final k in layout.keys) k.iconHash], ['17-256', '17-192', '28-192', null, null]);
    // Only a shortcut without a picture of its own shows its keys.
    expect([for (final k in layout.keys) k.combo], [null, null, null, '⌘R', null]);

    final wire = jsonEncode(layout.toJson());
    for (final secret in ['com.secret', 'http', 'example', 'token', 'command', 'keyCode', 'action', '⌘C']) {
      expect(wire, isNot(contains(secret)));
    }
    expect(DeckLayout.fromJson((jsonDecode(wire) as Map).cast()), layout);
  });

  test('an app with two buttons is open and in use as two ids', () {
    var c = const DeckConfig.blank().addBlock(1, BlockSize.panel)!;
    final panel = c.blocks.single.id;
    c = c
        .withButton(const OpenApp('a', name: 'A'), (block: panel, index: 0))
        .withButton(const OpenApp('b', name: 'B'), (block: panel, index: 1))
        .withButton(const OpenApp('a', name: 'A'), (block: panel, index: 2))
        .withButton(copy, (block: panel, index: 3));
    final [a1, b, a2, _] = [for (final x in c.buttons) x.id];
    expect(activityOf(c, const OpenApps(running: {'a', 'b', 'other'}, active: 'a')),
        DeckActivity(running: {a1, b, a2}, active: {a1, a2}));
    expect(activityOf(c, const OpenApps(running: {'b'}, active: 'other')), DeckActivity(running: {b}));
  });

  group('the first deck', () {
    MacApp app(String id) => MacApp(bundleId: id, name: id.split('.').last, path: '');
    List<BlockSize> sizes(DeckConfig c) => [for (final b in c.blocks) b.size];
    List<String> bundleIds(DeckConfig c) => [
          for (final b in c.buttons)
            if (b.action case OpenApp(:final bundleId)) bundleId,
        ];

    test('looks like the approved page when there are enough apps', () {
      final installed = [
        for (var i = 0; i < 30; i++) app('some.app$i'),
        for (final id in ['finder', 'Safari', 'Notes', 'Terminal', 'mail', 'iCal', 'Music', 'Photos', 'Maps']) app('com.apple.$id'),
        app(ownBundleId),
      ];
      final c = defaultConfig(
        installed,
        const OpenApps(running: {'com.apple.finder', ownBundleId, 'some.app7', 'some.app4', 'com.apple.Music', 'gone', 'some.app1', 'some.app2', 'some.app3'}),
      );
      expect(sizes(c), [BlockSize.big, BlockSize.big, BlockSize.panel, BlockSize.panel, ...List.filled(4, BlockSize.wide)]);
      expect(c.pages.single.rows, DeckGrid.maxRows);
      // Open ones first, the Finder as the last of them, then known ones.
      expect(bundleIds(c), [
        'com.apple.Music', 'some.app1', 'some.app2', 'some.app3', 'some.app4', 'some.app7', 'com.apple.finder',
        'com.apple.Safari', 'com.apple.Terminal', 'com.apple.mail', 'com.apple.iCal', 'com.apple.Notes',
        'com.apple.Photos', 'com.apple.Maps',
      ]);
      expect([for (final b in c.buttons.skip(14)) b.label],
          ['Copy', 'Paste', 'Undo', 'Redo', 'Screenshot', 'Lock', 'Commands', 'Reload']);
    });

    test('fits, is full of buttons and has no app twice, with any number of apps', () {
      for (var n = 0; n <= 20; n++) {
        final c = defaultConfig([for (var i = 0; i < n; i++) app('a.$i')], OpenApps(running: {for (var i = 0; i < n; i++) 'a.$i'}));
        expect(_reload(c).toJson(), c.toJson(), reason: '$n apps');
        expect(c.blocks.every((b) => !b.buttons.contains(null)), isTrue, reason: '$n apps');
        expect(bundleIds(c), hasLength(min(n, 14)));
        expect(bundleIds(c).toSet(), hasLength(min(n, 14)));
      }
    });
  });

  group('normalizeUrl', () {
    const good = {
      'github.com': 'https://github.com',
      '  github.com/flutter?tab=x#y ': 'https://github.com/flutter?tab=x#y',
      'HTTP://example.com': 'http://example.com',
      'github.com:8080/a': 'https://github.com:8080/a',
      'localhost:3000': 'https://localhost:3000',
      'http://intranet/wiki': 'http://intranet/wiki',
      'example.com/redirect?to=ftp://x': 'https://example.com/redirect?to=ftp://x',
    };
    for (final MapEntry(:key, :value) in good.entries) {
      test('accepts "$key"', () => expect(normalizeUrl(key), value));
    }
    for (final bad in [
      '', '   ', 'github', 'not a site.com', 'ftp://example.com', 'file:///etc/passwd', 'javascript:alert(1)',
      'mailto:me@example.com', 'https://', 'https:///path', 'github.', '.com', 'x-apple.systempreferences:foo',
    ]) {
      test('rejects "$bad"', () => expect(normalizeUrl(bad), isNull));
    }
  });

  test('every new kind of action survives a round trip', () {
    final actions = [
      for (final k in WidgetKind.values) if (k != WidgetKind.agent) ShowWidget(k),
      claude,
      for (final c in SystemCommand.values) RunCommand(c),
    ];
    final c = deckOf(actions).withAccent(DeckAccent.pink), again = _reload(c);
    expect([for (final b in again.buttons) b.action], actions);
    expect((again.accent, again.toJson().toString()), (DeckAccent.pink, c.toJson().toString()));
    for (final bad in [
      {'type': 'widget', 'kind': 'fridge'},
      {'type': 'widget', 'kind': 'agent'},
      {'type': 'system', 'command': 'shutdown'},
    ]) {
      expect(() => ButtonAction.fromJson(bad), throwsA(anything));
    }
    final keys = layoutOf(c, (_) => null).keys.toList();
    expect(keys.map((k) => k.widget).take(10), [for (final a in actions.take(10)) (a as ShowWidget).kind.widget]);
    expect(keys.skip(10).map((k) => k.widget).toSet(), {null});
    expect(layoutOf(c, (_) => null).accent, DeckAccent.pink);
  });

  test('the accent is never lost in an edit', () {
    var c = const DeckConfig.blank().withAccent(DeckAccent.lime);
    expect(identical(c.withAccent(DeckAccent.lime), c), isTrue);
    void step(DeckConfig? next) {
      c = next!;
      expect(c.accent, DeckAccent.lime);
    }

    step(c.addPage('Two'));
    step(c.renamePage(1, 'One'));
    step(c.movePage(0, 1));
    step(c.addBlock(1, BlockSize.big));
    final big = c.blocks.single.id;
    step(c.withButton(copy, (block: big, index: 0)));
    step(c.updateButton(c.buttons.single.id, (b) => b.copyWith(label: 'X')));
    step(c.resizeBlock(big, BlockSize.wide));
    step(c.addBlock(1, BlockSize.panel));
    final panel = c.blocks.last.id;
    step(c.addRow(panel));
    step(c.removeRow(panel, 1));
    step(c.moveBlock(panel, 0));
    step(c.moveButton(c.buttons.single.id, (block: panel, index: 2)));
    step(c.removeButton(c.buttons.single.id));
    step(c.moveBlockToPage(big, c.pages.first.id));
    step(c.removeBlock(panel));
    step(c.removePage(1));
    step(withSystemPage(c, const []));
    step(c.withIdsFrom(const DeckConfig.blank()));
    step(_reload(c));
  });

  for (final found in [0, 1, 2, 3]) {
    test('a system page with $found agents', () {
      final agents = [for (var i = 0; i < found; i++) (id: 'a$i', name: 'Agent $i')];
      final c = withSystemPage(defaultConfig(const [], OpenApps.none), agents)!, page = c.pages.last;
      expect(page.name, 'System');
      expect(page.rows, lessThanOrEqualTo(DeckGrid.maxRows));
      expect([for (final b in page.blocks) (b.size, [for (final x in b.buttons) x!.label].join(' '))], [
        (BlockSize.big, 'CPU'),
        (BlockSize.big, 'Memory'),
        (BlockSize.wide, 'Disk'),
        (BlockSize.wide, 'Network'),
        (BlockSize.panel, 'Keep awake Microphone Focus timer Clock'),
        if (found > 0) (BlockSize.big, 'Agent 0'),
        if (found > 1) (BlockSize.big, 'Agent 1'),
        (BlockSize.panel, 'Previous Play/Pause Next Mute'),
      ]);
      expect(_reload(c).toJson().toString(), c.toJson().toString());
    });
  }
}
