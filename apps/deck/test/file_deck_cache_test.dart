import 'dart:io';
import 'dart:typed_data';

import 'package:deck/src/file_deck_cache.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_protocol/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late FileDeckCache cache;
  final png = Uint8List.fromList([1, 2, 3, 4]);
  final hash = contentHash(png);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('deck_cache');
    cache = FileDeckCache(Directory('${dir.path}/deck'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File write(String name, List<int> bytes) => File('${dir.path}/deck/$name')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  test('everything survives a restart', () async {
    await cache.saveLayout(sampleLayout);
    await cache.saveHostName('Büro Mac');
    await cache.saveIcon(hash, png);
    final next = FileDeckCache(cache.directory);
    expect(await next.loadLayout(), sampleLayout);
    expect(await next.loadHostName(), 'Büro Mac');
    expect(await next.loadIcon(hash), png);
  });

  test('missing and damaged files count as not cached', () async {
    expect(await cache.loadLayout(), isNull);
    expect(await cache.loadHostName(), isNull);
    expect(await cache.loadIcon(hash), isNull);

    const oldFormat = '{"p":[{"n":"Main","s":[{"i":1,"l":"Safari","g":"app"},null]}]}';
    const shortPanel = '{"p":[{"n":"Main","b":[{"i":1,"t":"panel","k":[null]}]}]}';
    for (final bad in ['', '{"p":[{"n"', '[]', '{"p":[{"n":1,"b":[]}]}', oldFormat, shortPanel]) {
      write('layout.json', bad.codeUnits);
      expect(await cache.loadLayout(), isNull, reason: bad);
    }
    write('layout.json', [0xff, 0xfe, 0x00]);
    expect(await cache.loadLayout(), isNull);
    write('host.txt', [0xff, 0xfe]);
    expect(await cache.loadHostName(), isNull);
    write('icons/$hash.png', png.sublist(0, 2));
    expect(await cache.loadIcon(hash), isNull, reason: 'cut short');
  });

  test('hashes that are not 16 lowercase hex characters never touch a file', () async {
    write('layout.json', [1]);
    for (final bad in ['../layout', '../../../../evil', '', hash.toUpperCase(), '${hash}0', '$hash\n', 'g' * 16]) {
      await cache.saveIcon(bad, png);
      expect(await cache.loadIcon(bad), isNull, reason: bad);
    }
    expect(Directory('${dir.path}/deck/icons').existsSync(), isFalse);
    expect(dir.listSync().length, 1);
  });

  test('keepOnlyIcons deletes the rest, even while icons are being saved', () async {
    final other = Uint8List.fromList([9, 9]);
    final saves = [cache.saveIcon(hash, png), cache.saveIcon(contentHash(other), other)];
    await cache.keepOnlyIcons({hash});
    await Future.wait(saves);
    expect(await cache.loadIcon(hash), png);
    expect(await cache.loadIcon(contentHash(other)), isNull);
  });

  test('the last of two overlapping saves wins', () async {
    final first = cache.saveLayout(sampleLayout);
    await cache.saveLayout(DeckLayout(pages: [sampleLayout.pages.last]));
    await first;
    expect((await cache.loadLayout())!.pages.single.name, 'Design');
  });

  test('an unwritable folder is ignored, and later writes still run', () async {
    write('icons', [1]); // A file where the folder should be.
    await cache.saveIcon(hash, png);
    await cache.keepOnlyIcons({});
    await cache.saveHostName('Mac');
    expect(await cache.loadHostName(), 'Mac');
  });
}
