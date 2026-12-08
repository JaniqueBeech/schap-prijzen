// ALDI Nederland: shelf prices from its public category pages.
//
// aldi.nl has no web shop, but every category page under /producten/ lists
// its products with price and pack size in the page itself (Next.js
// __NEXT_DATA__). robots.txt allows these pages and the site terms
// (aldi.nl/informatie/huisregels.html, checked 8 Dec 2026) say nothing
// against reading them. We read each category page once per run, slowly, and
// never call the search service behind it.
import 'dart:convert';
import 'net.dart';

const _root = 'https://www.aldi.nl/producten.html';
final _category = RegExp(
  r'href="(https://www\.aldi\.nl/producten/[a-z0-9-]+/[a-z0-9-]+\.html)"',
);
final _nextData = RegExp(
  r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
  dotAll: true,
);

String productUrl(String slug) => 'https://www.aldi.nl/product/$slug.html';

String _brand(String b) => b
    .split(' ')
    .map(
      (w) => w.length <= 3 && w == w.toUpperCase()
          ? w
          : w.isEmpty
          ? w
          : w[0].toUpperCase() + w.substring(1).toLowerCase(),
    )
    .join(' ');

void _hits(Object? node, List<Map<String, dynamic>> out) {
  if (node is Map) {
    final hits = node['hits'];
    if (hits is List) {
      for (final h in hits) {
        if (h is Map<String, dynamic> && h['currentPrice'] is Map) out.add(h);
      }
    }
    for (final v in node.values) {
      _hits(v, out);
    }
  } else if (node is List) {
    for (final v in node) {
      _hits(v, out);
    }
  }
}

double? _strike(Map? price) =>
    ((price?['strikePrice'] as Map?)?['strikePriceValue'] as num?)?.toDouble();

String? _day(Object? epoch) {
  if (epoch is! num || epoch > 4000000000) return null; // "until 2099"
  return DateTime.fromMillisecondsSinceEpoch(
    (epoch * 1000).round(),
    isUtc: true,
  ).toIso8601String().substring(0, 10);
}

/// Products in the dataset's shape ({n, l, p, s}) plus `img` and `deal`.
/// `p` is always the regular shelf price; a strike-through price means the
/// lower one is a promotion and goes into `deal`.
Future<List<Map<String, dynamic>>> fetchAldi(PoliteClient http) async {
  final root = await http.get(_root);
  if (root.status != 200 || isChallenge(root.body)) {
    return const [];
  }
  final pages = {
    for (final m in _category.allMatches(root.body))
      if (!m[1]!.contains('/aldi-merken/')) m[1]!,
  };
  final now = DateTime.now().millisecondsSinceEpoch / 1000;
  final seen = <String, Map<String, dynamic>>{};
  for (final page in pages) {
    final r = await http.get(page);
    if (r.status != 200 || isChallenge(r.body)) continue;
    final m = _nextData.firstMatch(r.body);
    if (m == null) continue;
    final hits = <Map<String, dynamic>>[];
    try {
      _hits(jsonDecode(m[1]!), hits);
    } catch (_) {
      continue;
    }
    for (final h in hits) {
      final id = '${h['objectID']}';
      if (seen.containsKey(id) || h['isAvailable'] == false) continue;
      final cp = h['currentPrice'] as Map;
      final cur = (cp['priceValue'] as num?)?.toDouble();
      final from = cp['validFrom'] as num?;
      if (cur == null || (from != null && from > now)) continue;
      final strike = _strike(cp);
      // A running promotion, from the promotion list or a struck-through
      // current price. The regular price is what was struck through.
      Map? promo;
      for (final pp in (h['promotionPrices'] as List? ?? []).whereType<Map>()) {
        final f = pp['validFrom'] as num?, u = pp['validUntil'] as num?;
        if ((f == null || f <= now) && (u == null || u >= now)) promo = pp;
      }
      final regular = strike ?? _strike(promo) ?? cur;
      final dealPrice = promo != null
          ? (promo['priceValue'] as num?)?.toDouble()
          : (strike != null ? cur : null);
      final name = '${h['name'] ?? ''}'.trim();
      final slug = '${h['productSlug'] ?? ''}';
      if (name.isEmpty || slug.isEmpty) continue;
      final brand = '${h['brandName'] ?? ''}'.trim();
      final assets = (h['assets'] as List? ?? []).whereType<Map>();
      final img = assets
          .where((a) => a['type'] == 'primary')
          .map((a) => a['url'])
          .firstOrNull;
      final label = (promo?['priceTagLabels'] as Map?)?['promoText1'];
      seen[id] = {
        'n': brand.isEmpty ? name : '${_brand(brand)} $name',
        'l': slug,
        'p': regular,
        's': '${h['salesUnit'] ?? ''}',
        if (img != null) 'img': img,
        if (dealPrice != null && dealPrice < regular)
          'deal': {
            'label': label is String && label.isNotEmpty ? label : 'Aanbieding',
            'p': dealPrice,
            'end':
                promo?['validUntilLocalDate'] ??
                _day(promo?['validUntil'] ?? cp['validUntil']),
          },
      };
    }
  }
  return seen.values.toList();
}
