import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// The icons that websites offer for a home screen or a tab, as the site sends
/// them. Asks only the site itself, and keeps what it gets on disk.
class SiteIcons {
  SiteIcons(this.directory, {this.client = _browser});

  final Directory directory;
  final HttpClient Function() client;

  static HttpClient _browser() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    // Many sites turn away a client they do not know.
    ..userAgent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Safari/605.1.15';

  static const _patience = Duration(seconds: 8), _freshFor = Duration(days: 30);
  static const _maxPage = 1 << 20, _maxIcon = 2 << 20, _maxTries = 6;

  /// Sites without an icon, so that they are not asked all the time.
  final _without = <String, DateTime>{};

  /// What [url] is filed under: one icon for a whole site.
  static String originOf(String url) => Uri.parse(url).origin;

  /// Null if the site has none. Throws when the site cannot be reached.
  /// [usable] says whether a picture can be drawn at all.
  Future<Uint8List?> find(String origin, Future<bool> Function(Uint8List) usable) async {
    final asked = _without[origin];
    if (asked != null && DateTime.now().difference(asked) < const Duration(hours: 1)) return null;
    final file = File('${directory.path}/${Uri.encodeComponent(origin)}');
    final saved = await file.exists() ? await file.readAsBytes() : null;
    if (saved != null && DateTime.now().difference(await file.lastModified()) < _freshFor) return saved;
    try {
      final found = await _fetch(Uri.parse(origin), usable);
      if (found == null) {
        _without[origin] = DateTime.now();
        return saved;
      }
      await directory.create(recursive: true);
      await file.writeAsBytes(found);
      return found;
    } catch (_) {
      if (saved != null) return saved;
      rethrow;
    }
  }

  Future<Uint8List?> _fetch(Uri site, Future<bool> Function(Uint8List) usable) async {
    final http = client();
    try {
      final (:body, :from, ok: _) = await _get(http, site.resolve('/'), _maxPage);
      final page = utf8.decode(body, allowMalformed: true);
      for (final icon in iconLinks(page, from).take(_maxTries)) {
        try {
          final (:body, from: _, :ok) = await _get(http, icon, _maxIcon);
          if (ok && body.isNotEmpty && await usable(body)) return body;
        } catch (_) {
          // The next one may work.
        }
      }
      return null;
    } finally {
      http.close(force: true);
    }
  }

  static Future<({Uint8List body, Uri from, bool ok})> _get(HttpClient http, Uri url, int limit) => () async {
        final response = await (await http.getUrl(url)).close();
        final bytes = BytesBuilder(copy: false);
        await for (final part in response) {
          bytes.add(part);
          if (bytes.length > limit) break; // Links are at the top, and half a picture is refused later.
        }
        final from = response.redirects.fold(url, (at, r) => at.resolveUri(r.location));
        return (body: bytes.takeBytes(), from: from, ok: response.statusCode == HttpStatus.ok);
      }()
          .timeout(_patience);
}

/// The icons named in a page and those at the usual places, the best first.
List<Uri> iconLinks(String html, Uri page) {
  final found = [
    // Often there without being named. Better than a small one that is.
    (url: page.resolve('/apple-touch-icon.png'), score: 99),
    (url: page.resolve('/favicon.ico'), score: 1),
  ];
  for (final tag in RegExp('<link\\b[^>]*>', caseSensitive: false).allMatches(html)) {
    final attributes = {
      for (final a in RegExp('([a-z-]+)\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))', caseSensitive: false).allMatches(tag[0]!))
        a[1]!.toLowerCase(): (a[2] ?? a[3] ?? a[4]!).replaceAll('&amp;', '&'),
    };
    final rel = (attributes['rel'] ?? '').toLowerCase().split(RegExp(r'\s+'));
    final touch = rel.any((r) => r.startsWith('apple-touch-icon'));
    final href = attributes['href'];
    if (href == null || !touch && !rel.contains('icon')) continue;
    final url = Uri.tryParse(href);
    if (url == null) continue;
    final resolved = page.resolveUri(url);
    if (!resolved.isScheme('http') && !resolved.isScheme('https')) continue;
    final sizes = [for (final m in RegExp(r'(\d+)x\d+').allMatches(attributes['sizes']?.toLowerCase() ?? '')) int.parse(m[1]!)];
    final size = sizes.isEmpty ? (touch ? 180 : resolved.path.endsWith('.svg') ? 128 : 32) : sizes.reduce(max);
    // Made to be a tile, unlike a picture for a tab.
    found.add((url: resolved, score: min(size, 256) + (touch && size >= 100 ? 1000 : 0)));
  }
  found.sort((a, b) => b.score.compareTo(a.score));
  return {for (final f in found) f.url}.toList();
}
