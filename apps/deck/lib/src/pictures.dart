import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';

/// The icons of the buttons. A button that changes size gets an icon with
/// another hash; until that one is here, this still has the one before.
class Pictures {
  Pictures(this._controller);

  final DeckController _controller;
  final _last = <int, ({String hash, String label, Uint8List png})>{};

  Uint8List? of(DeckKey key) {
    final hash = key.iconHash;
    if (hash == null) return null;
    final png = _controller.icon(hash);
    if (png != null) {
      _last[key.id] = (hash: hash, label: key.label, png: png);
      return png;
    }
    final last = _last[key.id];
    // With another name it is most likely another app.
    return last != null && last.hash != hash && last.label == key.label ? last.png : null;
  }

  void keepOnly(Iterable<DeckKey> keys) {
    final ids = {for (final k in keys) k.id};
    _last.removeWhere((id, _) => !ids.contains(id));
  }
}
