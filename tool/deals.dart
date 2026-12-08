// Promotions for the whole catalogue: what a promotion costs per item,
// read from the shop's own wording, and Albert Heijn's full Bonus list.
import 'dart:convert';
import 'dart:io';

import 'catalog.dart' show packFor;
import 'net.dart';
import 'promotions.dart';

/// Price per item under a promotion, or null when it cannot be told
/// honestly. "Volume voordeel" (a bigger pack) and per-weight offers are not
/// a lower price for the same item, so they are left out.
double? unitPrice(String mechanism, double price, {double? now}) {
  if (now != null && now > 0 && now < price) return now;
  final m = mechanism.toLowerCase().replaceAll(',', '.').trim();
  if (m.contains('volume') || m.contains('gram') || m.contains('kilo')) {
    return null;
  }
  double? out;
  RegExpMatch? r;
  if ((r = RegExp(
        r'^(\d+)\s*(?:stuks?\s*)?(?:stapelen\s*)?voor\s*(?:€\s*)?(\d+(?:\.\d+)?)',
      ).firstMatch(m)) !=
      null) {
    out = double.parse(r![2]!) / int.parse(r[1]!);
  } else if ((r = RegExp(r'^voor\s*(?:€\s*)?(\d+(?:\.\d+)?)').firstMatch(m)) !=
      null) {
    out = double.parse(r![1]!);
  } else if ((r = RegExp(r'^(\d+)\s*\+\s*(\d+)\s*gratis').firstMatch(m)) !=
      null) {
    final a = int.parse(r![1]!), b = int.parse(r[2]!);
    out = price * a / (a + b);
  } else if (RegExp(r'2e\s*halve\s*prijs').hasMatch(m)) {
    out = price * .75;
  } else if (RegExp(r'2e\s*gratis').hasMatch(m)) {
    out = price * .5;
  } else if ((r = RegExp(r'(\d+(?:\.\d+)?)\s*%\s*korting').firstMatch(m)) !=
      null) {
    out = price * (1 - double.parse(r![1]!) / 100);
  } else if ((r = RegExp(r'(\d+(?:\.\d+)?)\s*euro\s*korting').firstMatch(m)) !=
      null) {
    out = price - double.parse(r![1]!);
  }
  if (out == null || out <= 0 || out >= price - .005) return null;
  return (out * 100).round() / 100;
}

/// Albert Heijn's Bonus, by webshop id: (label, price per item, last day).
/// Read from the product search its own app uses, 10 000 products in ten
/// pages. Unofficial: an empty map when it fails.
Future<Map<String, (String, double, String)>> ahBonus() async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  final out = <String, (String, double, String)>{};
  try {
    final req = await http.postUrl(
      Uri.parse('https://api.ah.nl/mobile-auth/v1/auth/token/anonymous'),
    );
    req.headers.set('content-type', 'application/json');
    req.headers.set('user-agent', 'Appie/8.22.3');
    req.write(jsonEncode({'clientId': 'appie'}));
    final token = jsonDecode(
      await (await req.close()).transform(utf8.decoder).join(),
    )['access_token'];
    for (var page = 0; page < 10; page++) {
      final r = await http.getUrl(
        Uri.parse(
          'https://api.ah.nl/mobile-services/product/search/v2'
          '?query=&size=1000&page=$page&sortOn=RELEVANCE',
        ),
      );
      r.headers
        ..set('authorization', 'Bearer $token')
        ..set('user-agent', 'Appie/8.22.3')
        ..set('x-application', 'AHWEBSHOP');
      final res = await r.close();
      if (res.statusCode != 200) break;
      final list =
          (jsonDecode(await res.transform(utf8.decoder).join())['products']
              as List? ??
          []);
      if (list.isEmpty) break;
      for (final p in list) {
        if (p['isBonus'] != true) continue;
        final before = (p['priceBeforeBonus'] as num?)?.toDouble();
        if (before == null) continue;
        final label = '${p['bonusMechanism'] ?? ''}'.trim();
        final unit = unitPrice(
          label,
          before,
          now: (p['currentPrice'] as num?)?.toDouble(),
        );
        final end = '${p['bonusEndDate'] ?? ''}';
        // "Infinite" bonus (end 2999) is a permanent price, not a promotion.
        if (unit == null || end.isEmpty || end.startsWith('2999')) continue;
        out['${p['webshopId']}'] = (label.isEmpty ? 'Bonus' : label, unit, end);
      }
    }
  } catch (e) {
    stderr.writeln('AH Bonus: $e');
  } finally {
    http.close(force: true);
  }
  return out;
}

/// Jumbo's promotions of this week, by SKU: (label, price per item, last
/// day). The overview page lists every promotion; each promotion's own page
/// lists its products with shelf price and (often) Jumbo's own promo price.
/// One page at a time with a pause. Unofficial: empty when it fails.
Future<Map<String, (String, double, String)>> jumboPromotions({
  PoliteClient? client,
  DateTime? now,
}) async {
  final http = client ?? PoliteClient();
  final at = now ?? DateTime.now().toUtc();
  final out = <String, (String, double, String)>{};
  try {
    final overview = await http.get('https://www.jumbo.com/aanbiedingen/nu');
    if (overview.status != 200 || isChallenge(overview.body)) return out;
    final urls = <String, String>{}; // id → page
    for (final p in nuxtObjects(overview.body, 'Promotion')) {
      final url = p['url'], id = p['id'];
      if (url is String && id != null && url.startsWith('/aanbiedingen/')) {
        urls['$id'] = url;
      }
    }
    var pages = 0;
    for (final MapEntry(key: id, value: url) in urls.entries) {
      final r = await http.get('https://www.jumbo.com$url');
      if (isChallenge(r.body)) break; // not ours to get past
      if (r.status != 200) continue;
      pages++;
      final promo = parseJumboPromotion(r.body, id);
      if (promo == null || !promo.live) continue;
      if (at.isBefore(promo.start) || at.isAfter(promo.end)) continue;
      final end = promo.endIso.substring(0, 10);
      for (final p in nuxtObjects(r.body, 'Product')) {
        final sku = p['id'], price = p['price'];
        if (sku is! String || price is! Map || price['price'] is! num) {
          continue;
        }
        String? label;
        for (final pr in (p['promotions'] as List? ?? const [])) {
          if (pr is! Map || '${pr['id']}' != id) continue;
          if ((pr['volumeDiscounts'] as List? ?? const []).isNotEmpty) break;
          final tags = [
            for (final t in (pr['tags'] as List? ?? const []))
              if (t is Map && t['inverse'] != true && t['text'] is String)
                (t['text'] as String).trim(),
          ];
          if (tags.isNotEmpty) label = tags.first;
        }
        if (label == null) continue;
        final shelf = (price['price'] as num) / 100;
        final promoCents = price['promoPrice'];
        final unit = unitPrice(
          label,
          shelf,
          now: promoCents is num ? promoCents / 100 : null,
        );
        if (unit == null || unit < shelf * .25) continue;
        out[sku] = (label, unit, end);
      }
    }
    stdout.writeln(
      'Jumbo: ${urls.length} promotions, $pages pages read, '
      '${out.length} products',
    );
  } catch (e) {
    stderr.writeln('Jumbo promotions: $e');
  }
  if (client == null) http.close();
  return out;
}

/// Dirk and DekaMarkt (same group, same site): every product on the
/// promotions page, by product id: (label, price per item, last day).
Future<Map<String, (String, double, String)>> detailresultPromotions(
  String store, {
  PoliteClient? client,
  DateTime? now,
}) async {
  final http = client ?? PoliteClient();
  final today = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
  final out = <String, (String, double, String)>{};
  final site = store == 'dirk' ? 'www.dirk.nl' : 'www.dekamarkt.nl';
  try {
    final r = await http.get('https://$site/aanbiedingen');
    if (r.status == 200 && !isChallenge(r.body)) {
      out.addAll(parseDetailresultOffers(r.body, today));
    }
    stdout.writeln('$store: ${out.length} products on offer');
  } catch (e) {
    stderr.writeln('$store promotions: $e');
  }
  if (client == null) http.close();
  return out;
}

/// The products on a Dirk/DekaMarkt promotions page that are on offer
/// on [today] (yyyy-mm-dd): product id → (label, price per item, last day).
Map<String, (String, double, String)> parseDetailresultOffers(
  String html,
  String today,
) {
  final out = <String, (String, double, String)>{};
  {
    // An offer holds its products under "articles" (Dirk) or "products"
    // (DekaMarkt), each with its own normal and offer price.
    final offers = nuxtWhere(
      html,
      (m) =>
          m.containsKey('offerId') &&
          (m.containsKey('articles') || m.containsKey('products')),
    );
    for (final o in offers) {
      final end = '${o['disclaimerEndDate'] ?? o['endDate'] ?? ''}';
      final last = end.length >= 10 ? end.substring(0, 10) : '';
      if (last.isEmpty || last.compareTo(today) < 0) continue;
      final start = '${o['disclaimerStartDate'] ?? o['startDate'] ?? ''}';
      if (start.length >= 10 && start.substring(0, 10).compareTo(today) > 0) {
        continue; // next week's folder
      }
      final sign = '${o['textPriceSign'] ?? o['bannerText'] ?? ''}'.trim();
      for (final a in [
        ...(o['articles'] as List? ?? const []),
        ...(o['products'] as List? ?? const []),
      ]) {
        if (a is! Map || a['productId'] == null) continue;
        final normal = (a['normalPrice'] as num?)?.toDouble();
        if (normal == null || normal <= 0) continue;
        final offer = (a['offerPrice'] as num?)?.toDouble() ?? 0;
        final own = '${(a['productOffer'] as Map?)?['textPriceSign'] ?? ''}';
        var label = own.isNotEmpty ? own : sign;
        // "500 gram 2,49" is a price sign, not a deal mechanism.
        final perWeight = RegExp(
          r'\b(gram|kilo|kg|liter|ml|cl)\b',
          caseSensitive: false,
        ).hasMatch(label);
        // "12-pack 8,49" prices the pack, not one of what is in it.
        final pack = RegExp(r'\d+\s*-?\s*pack', caseSensitive: false);
        if ((perWeight || pack.hasMatch(label)) && offer <= 0) continue;
        label = label.replaceFirst(
          RegExp(r'^per stuk\s+', caseSensitive: false),
          'Voor ',
        );
        if (label.isEmpty || perWeight) {
          label = 'Voor ${offer.toStringAsFixed(2).replaceAll('.', ',')}';
        }
        // The shop's own price for this item, else what its wording works
        // out to (multi-buys); per-weight wording gives nothing.
        final unit = offer > 0
            ? unitPrice('', normal, now: offer)
            : unitPrice(label, normal);
        if (unit == null || unit < normal * .25) continue;
        out['${a['productId']}'] = (label, unit, last);
        // DekaMarkt's ids differ from the price feed's, so also by name.
        final info = a['productInformation'];
        if (info is Map && info['headerText'] != null) {
          final key = sizedKey(
            '${info['headerText']}',
            '${info['packaging'] ?? ''}',
          );
          final had = out[key];
          out[key] = had == null || had == (label, unit, last)
              ? (label, unit, last)
              : ('', 0, ''); // two products, one name: no match
        }
      }
    }
  }
  return out;
}

/// Words of a product name, lowercased and sorted, so "Cadillacs
/// bosvruchtrode" and "Bosvruchtrode Cadillacs" meet.
String nameKey(String name) => (RegExp(
  r'[a-z0-9]+',
).allMatches(name.toLowerCase()).map((m) => m[0]!).toList()..sort()).join(' ');

/// [nameKey] plus the pack size, for matching a promotion by name.
String sizedKey(String name, String size) =>
    'n:${nameKey(name)}|${(packFor(name, size))?.key ?? ''}';
