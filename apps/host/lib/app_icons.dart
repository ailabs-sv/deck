import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:mac_actions/mac_actions.dart';

import 'site_icons.dart';

/// The icon at one size of an app, or of a website: then [bundleId] is its
/// address, such as "https://example.com".
typedef AppPicture = ({String bundleId, int pixels});

/// Real app icons, by app for the editor and by content hash for the phone.
class AppIcons {
  AppIcons(this._mac, {this._sites, this._onSite});

  /// Without it, websites have no icons.
  final SiteIcons? _sites;

  /// The icon of a site has arrived. Nothing waits for those: it can take long.
  final VoidCallback? _onSite;

  /// For lists in the editor.
  static const listPixels = 192;

  final MacActions _mac;
  final _icons = <AppPicture, ({Uint8List png, String hash})?>{};
  final _loading = <AppPicture, Future<void>>{};

  Uint8List? png(AppPicture picture) => _icons[picture]?.png;
  String? hash(AppPicture picture) => _icons[picture]?.hash;

  /// At another size if need be, while the right one is on its way.
  String? anyHash(AppPicture p) =>
      hash(p) ?? _icons.entries.where((e) => e.key.bundleId == p.bundleId).firstOrNull?.value?.hash;

  /// True once we know that the app is not installed.
  bool isMissing(String bundleId) => _icons.entries.any((e) => e.key.bundleId == bundleId && e.value == null);

  Uint8List? byHash(String hash) => _icons.values.nonNulls.where((i) => i.hash == hash).firstOrNull?.png;

  Future<void> load(Iterable<AppPicture> pictures) =>
      _all(pictures.where((p) => !_icons.containsKey(p)));

  /// Asks again, for apps that were installed, removed or updated meanwhile.
  Future<void> refresh(Iterable<AppPicture> pictures) =>
      _all({
        for (final p in pictures) if (!_isSite(p) || _icons[p] == null) p,
        for (final e in _icons.entries) if (e.value == null) e.key,
      });

  static bool _isSite(AppPicture p) => p.bundleId.startsWith('http');

  Future<void> _all(Iterable<AppPicture> pictures) async {
    final (sites, apps) = (pictures.where(_isSite).toList(), [for (final p in pictures) if (!_isSite(p)) p]);
    for (final p in sites) {
      unawaited(_fetch(p).then((_) {
        if (_icons[p] != null) _onSite?.call();
      }));
    }
    await Future.wait(apps.map(_fetch));
  }

  Future<Uint8List?> _draw(AppPicture p) async {
    if (!_isSite(p)) return _mac.appIcon(p.bundleId, size: p.pixels);
    final found = await _sites?.find(p.bundleId, (image) async => await _mac.siteTile(image) != null);
    return found == null ? null : await _mac.siteTile(found, size: p.pixels);
  }

  Future<void> _fetch(AppPicture p) => _loading[p] ??= () async {
        try {
          final png = await _draw(p);
          final hash = png == null ? null : contentHash(png);
          // Keeping the old bytes when nothing changed avoids decoding them again.
          if (!_icons.containsKey(p) || _icons[p]?.hash != hash) _icons[p] = png == null ? null : (png: png, hash: hash!);
        } catch (e) {
          debugPrint('no icon for ${p.bundleId}: $e'); // Not proof that the app is gone, so not missing.
        }
      }()
          .whenComplete(() {
        _loading.remove(p); // Not returned: that would wait for itself.
      });
}
