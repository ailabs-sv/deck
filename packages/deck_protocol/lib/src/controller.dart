
import 'package:flutter/foundation.dart';

import 'layout.dart';
import 'link.dart';
import 'messages.dart';
import 'reading.dart';

/// Everything the phone UI needs. The UI never touches Bluetooth directly.
/// Notifies listeners when any getter changes.
abstract class DeckController implements Listenable {
  /// The cached layout until the Mac sends a newer one.
  DeckLayout get layout;

  /// PNG bytes, or null while the icon is still on its way.
  Uint8List? icon(String hash);

  LinkStatus get status;

  /// Which apps are open and in front. [DeckActivity.none] while disconnected.
  DeckActivity get activity;

  /// Known after the first successful connection, kept afterwards.
  String? get hostName;

  /// Never throws. Offline or no answer come back as a [PressStatus].
  /// With [display], an app also comes to that monitor, which can be
  /// [DeckDisplay.other].
  Future<PressStatus> press(int keyId, {int? display});

  /// The monitors of the Mac. Empty while disconnected.
  List<DeckDisplay> get displays;

  /// What a widget shows, null while unknown. Changes here do not notify the
  /// listeners of this controller. The same object for as long as it lives.
  ValueListenable<DeckReading?> reading(int keyId);

  /// Swaps a button with whatever is in another spot. [layout] has changed
  /// when this completes with [PressStatus.ok]. Never throws.
  Future<PressStatus> move(int keyId, {required int block, required int index});

  /// [layout] follows when the Mac agrees.
  void setAccent(DeckAccent accent);
}

/// Where the phone keeps its last layout and icons between launches.
abstract interface class DeckCache {
  Future<DeckLayout?> loadLayout();
  Future<void> saveLayout(DeckLayout layout);
  Future<String?> loadHostName();
  Future<void> saveHostName(String name);
  Future<Uint8List?> loadIcon(String hash);
  Future<void> saveIcon(String hash, Uint8List png);

  /// Delete every stored icon that is not in [hashes].
  Future<void> keepOnlyIcons(Set<String> hashes);
}
