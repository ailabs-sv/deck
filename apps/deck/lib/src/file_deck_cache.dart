import 'dart:convert';
import 'dart:io';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// The last layout, Mac name and icons, as plain files. Anything missing,
/// damaged or unwritable counts as not cached: the Mac can always send it again.
class FileDeckCache implements DeckCache {
  FileDeckCache(this.directory);

  static Future<FileDeckCache> open() async =>
      FileDeckCache(Directory('${(await getApplicationSupportDirectory()).path}/deck'));

  final Directory directory;

  // Icon hashes arrive over the air and become file names.
  static final _validHash = RegExp(r'^[0-9a-f]{16}$');

  /// Writes run one after the other, so the newest layout always wins.
  Future<void> _writes = Future.value();

  File get _layout => File('${directory.path}/layout.json');
  File get _hostName => File('${directory.path}/host.txt');
  Directory get _icons => Directory('${directory.path}/icons');
  File _icon(String hash) => File('${_icons.path}/$hash.png');

  @override
  Future<DeckLayout?> loadLayout() =>
      _read(_layout, (bytes) => DeckLayout.fromJson((jsonDecode(utf8.decode(bytes)) as Map).cast()));

  @override
  Future<void> saveLayout(DeckLayout layout) => _write(_layout, utf8.encode(jsonEncode(layout.toJson())));

  @override
  Future<String?> loadHostName() => _read(_hostName, (bytes) {
        final name = utf8.decode(bytes);
        return name.isEmpty ? null : name;
      });

  @override
  Future<void> saveHostName(String name) => _write(_hostName, utf8.encode(name));

  @override
  Future<Uint8List?> loadIcon(String hash) async {
    if (!_validHash.hasMatch(hash)) return null;
    return _read(_icon(hash), (bytes) => contentHash(bytes) == hash ? bytes : null);
  }

  @override
  Future<void> saveIcon(String hash, Uint8List png) async {
    if (_validHash.hasMatch(hash)) await _write(_icon(hash), png);
  }

  @override
  Future<void> keepOnlyIcons(Set<String> hashes) => _enqueue(() async {
        if (!await _icons.exists()) return;
        final keep = {for (final h in hashes) '$h.png'};
        await for (final file in _icons.list()) {
          if (!keep.contains(file.uri.pathSegments.last)) await file.delete();
        }
      });

  Future<T?> _read<T>(File file, T? Function(Uint8List bytes) parse) async {
    try {
      return await file.exists() ? parse(await file.readAsBytes()) : null;
    } catch (e) {
      debugPrint('ignoring cached ${file.path}: $e');
      return null;
    }
  }

  /// Writes beside the target and renames, so a crash never leaves half a file.
  Future<void> _write(File file, List<int> bytes) => _enqueue(() async {
        await file.parent.create(recursive: true);
        final temp = await File('${file.path}.tmp').writeAsBytes(bytes, flush: true);
        await temp.rename(file.path);
      });

  Future<void> _enqueue(Future<void> Function() job) => _writes = _writes.then((_) => job()).catchError((Object e) {
        debugPrint('cache write failed: $e');
      });
}
