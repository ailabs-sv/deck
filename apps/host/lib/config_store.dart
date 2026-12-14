import 'dart:convert';
import 'dart:io';

import 'deck_config.dart';

/// Keeps the deck in `deck.json`.
class ConfigStore {
  ConfigStore(this.directory);

  final Directory directory;
  File get file => File('${directory.path}/deck.json');

  /// Set by [load] when the file was damaged: where it was moved to.
  String? setAside;

  /// False until [load] has made sure nothing would be lost.
  bool canSave = false;

  /// Null when there is nothing usable and a new deck should be started.
  /// Throws if a damaged file can't be moved out of the way. [save] then
  /// refuses to run, so that the file is never overwritten.
  Future<DeckConfig?> load() async {
    if (!await file.exists()) {
      canSave = true;
      return null;
    }
    DeckConfig? config;
    try {
      config = DeckConfig.fromJson((jsonDecode(await file.readAsString()) as Map).cast());
    } catch (_) {
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '.');
      setAside = (await file.rename('${directory.path}/deck-damaged-$stamp.json')).path;
    }
    canSave = true;
    return config;
  }

  /// Writes a temporary file and renames it, so a crash can't leave half a deck.
  Future<void> save(DeckConfig config) async {
    if (!canSave) throw StateError('the saved deck could not be read');
    await directory.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(const JsonEncoder.withIndent('  ').convert(config.toJson()), flush: true);
    await temp.rename(file.path);
  }
}
