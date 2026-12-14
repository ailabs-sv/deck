import 'dart:io';
import 'dart:typed_data';

import 'package:deck_host/deck_config.dart';
import 'package:deck_host/deck_editor.dart';
import 'package:deck_host/site_icons.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

import 'support.dart';

void main() {
  test('the best icon of a page comes first', () {
    const page = '''
      <link rel="stylesheet" href="/a.css"><link rel="mask-icon" href="/mask.svg">
      <link rel="shortcut icon" href="/fav.ico"><link rel='icon' sizes="32x32 192x192" href='big.png?a=1&amp;b=2'>
      <LINK href=//cdn.example.com/touch.png rel=apple-touch-icon><link rel="icon" href="data:image/png;base64,AA">''';
    expect(iconLinks(page, Uri.parse('https://example.com/x/')).map((u) => '$u'), [
      'https://cdn.example.com/touch.png',
      'https://example.com/x/big.png?a=1&b=2',
      'https://example.com/apple-touch-icon.png',
      'https://example.com/fav.ico',
      'https://example.com/favicon.ico',
    ]);
  });

  test('finds an icon past a broken one, and keeps it', () async {
    final directory = Directory.systemTemp.createTempSync('site_icons');
    addTearDown(() => directory.deleteSync(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final asked = <String>[];
    server.listen((r) {
      asked.add(r.uri.path);
      switch (r.uri.path) {
        case '/':
          r.response.write('<link rel="apple-touch-icon" href="/gone.png"><link rel="icon" href="/ok.png">');
        case '/ok.png':
          r.response.add([1, 2, 3]);
        default:
          r.response.statusCode = 404;
      }
      r.response.close();
    });
    await HttpOverrides.runZoned(() async {
      final icons = SiteIcons(directory), origin = 'http://127.0.0.1:${server.port}';
      for (var i = 0; i < 2; i++) {
        expect(await icons.find(origin, (_) async => true), [1, 2, 3]);
      }
      expect(asked, ['/', '/gone.png', '/apple-touch-icon.png', '/ok.png']);
      await server.close(force: true);
      expect(await SiteIcons(directory).find(origin, (_) async => true), [1, 2, 3], reason: 'also without a network');
    }, createHttpClient: (c) => _RealHttp().createHttpClient(c));
  });

  testWidgets('a website shows its own icon until another one is chosen', (tester) async {
    final editor = await DeckEditor.open(
      FakeMacActions(),
      MemoryStore(deckOf(const [OpenUrl('https://youtube.com/feed')])),
      sites: _Sites(),
    );
    await tester.pump();
    DeckKey key() => editor.layout.value.keys.single;
    expect(key().iconHash, contentHash(FakeMacActions.pixel));
    expect(key().isApp, isFalse);
    expect(_Sites.asked, {'https://youtube.com'});
    editor.edit(editor.config.updateButton(key().id, (b) => b.copyWith(glyph: DeckGlyph.star)));
    await tester.pump();
    expect((key().iconHash, key().glyph), (null, DeckGlyph.star));
    editor.dispose();
  });
}

class _RealHttp extends HttpOverrides {}

class _Sites extends SiteIcons {
  _Sites() : super(Directory('unused'));
  static final asked = <String>{};

  @override
  Future<Uint8List?> find(String origin, Future<bool> Function(Uint8List) usable) async {
    asked.add(origin);
    return Uint8List(3);
  }
}
