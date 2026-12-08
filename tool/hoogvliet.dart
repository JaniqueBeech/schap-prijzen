// Hoogvliet product links.
//
// The dataset gives the old hoogvliet.com slugs, some with HTML entities
// spelled out ("ben-amp-jerry-apos-s-...", or a literal "&apos;").
// www.hoogvliet.com answers every /product/<slug> with a 301 to hoogvliet.nl:
// for a slug it knows, the target ends in the 9-digit article number
// ("...-chunky-monkey-699281000"); for an unknown slug it only swaps the host,
// and that page is a 404. hoogvliet.nl itself shows scripts a bot check, so
// this redirect is the only thing we look at: one small request per link.
import 'net.dart';

final _article = RegExp(r'-\d{9}$');
final _named = {
  '&apos;': "'", '&#39;': "'", '&#x27;': "'", '&quot;': '"', //
  '&#34;': '"', '&amp;': '&', '&#38;': '&', '&lt;': '<', '&gt;': '>',
  '&nbsp;': ' ',
};

/// HTML entities in names, such as "Lay&apos;s" → "Lay's".
String decodeEntities(String s) {
  var out = s;
  for (final e in _named.entries) {
    out = out.replaceAll(e.key, e.value);
  }
  return out.replaceAllMapped(
    RegExp(r'&#(\d+);'),
    (m) => String.fromCharCode(int.parse(m[1]!)),
  );
}

String slugify(String s) => decodeEntities(s)
    .toLowerCase()
    .replaceAll(RegExp('[àáâä]'), 'a')
    .replaceAll(RegExp('[èéêë]'), 'e')
    .replaceAll(RegExp('[ìíîï]'), 'i')
    .replaceAll(RegExp('[òóôö]'), 'o')
    .replaceAll(RegExp('[ùúûü]'), 'u')
    .replaceAll(RegExp('[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// The slug with entities decoded: literal ones ("&apos;"), percent-encoded
/// ones ("%26") and spelled-out ones ("-apos-", "-amp-").
String decodeSlug(String slug) {
  var s = slug;
  try {
    s = Uri.decodeComponent(s);
  } catch (_) {}
  s = decodeEntities(s);
  s = s.replaceAllMapped(
    RegExp(r'(^|-)(apos|amp|quot|39|x27|nbsp)(?=-|$)'),
    (m) => m[1]!,
  );
  return slugify(s);
}

/// Search page for a product, used when its own page stays dead.
String searchUrl(String name) {
  final term = decodeEntities(name)
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s\x27-]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
  return 'https://www.hoogvliet.com/search/${Uri.encodeComponent(term)}';
}

enum LinkState { alive, dead, unknown }

/// What www.hoogvliet.com says about one slug, plus the canonical URL.
Future<(LinkState, String?)> probe(PoliteClient http, String slug) async {
  final r = await http.get(
    'https://www.hoogvliet.com/product/$slug',
    follow: false,
    head: true,
  );
  final to = r.location;
  if (r.status == 301 || r.status == 302 || r.status == 308) {
    if (to == null) return (LinkState.unknown, null);
    final path = Uri.tryParse(to)?.path ?? '';
    return _article.hasMatch(path)
        ? (LinkState.alive, to)
        : (LinkState.dead, null);
  }
  if (r.status == 404 || r.status == 410) return (LinkState.dead, null);
  return (LinkState.unknown, null);
}

/// Candidate slugs in order: as given (the redirect table is keyed on the
/// old slugs, entities included), then decoded, then built from the name.
List<String> candidates(String slug, String name) =>
    {slug, decodeSlug(slug), slugify(name)}.where((s) => s.isNotEmpty).toList();

class LinkReport {
  int alive = 0, repaired = 0, searched = 0, unknown = 0;
  @override
  String toString() =>
      '$alive alive, $repaired repaired, $searched to search, $unknown unchecked';
}

/// Sets every hit's `u` to a working Hoogvliet page: the canonical
/// hoogvliet.nl URL when the slug (or its decoded form) is known, the search
/// page when it stays dead after a second try, unchanged when Hoogvliet could
/// not be asked. [slugs] maps product id → dataset slug.
Future<LinkReport> fixLinks(
  PoliteClient http,
  Map<String, dynamic> hits,
  Map<String, String> slugs,
) async {
  final rep = LinkReport();
  final dead = <String>[];
  for (final MapEntry(key: id, value: hit) in hits.entries) {
    final slug = slugs[id];
    if (slug == null || slug.isEmpty) continue;
    final name = hit['n'] as String;
    var state = LinkState.dead;
    var i = 0;
    for (final c in candidates(slug, name)) {
      final (s, url) = await probe(http, c);
      if (s == LinkState.alive) {
        hit['u'] = url;
        i == 0 ? rep.alive++ : rep.repaired++;
        state = s;
        break;
      }
      if (s == LinkState.unknown) state = s;
      i++;
    }
    if (state == LinkState.unknown) rep.unknown++;
    if (state == LinkState.dead) dead.add(id);
  }
  // Second look after a pause, so a hiccup does not turn into a search link.
  if (dead.isNotEmpty) await Future<void>.delayed(const Duration(seconds: 20));
  for (final id in dead) {
    final hit = hits[id] as Map<String, dynamic>;
    final (s, url) = await probe(http, slugs[id]!);
    if (s == LinkState.alive) {
      hit['u'] = url;
      rep.alive++;
    } else if (s == LinkState.dead) {
      hit['u'] = searchUrl(hit['n'] as String);
      rep.searched++;
    } else {
      rep.unknown++;
    }
  }
  return rep;
}
