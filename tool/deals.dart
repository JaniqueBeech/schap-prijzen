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
  } else if ((r = RegExp(
        r'^(?:€\s*)?(\d+(?:\.\d+)?)\s*(?:euro\s*)?korting',
      ).firstMatch(m)) !=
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
  Map<String, String>? photos,
}) async {
  final http = client ?? PoliteClient();
  final today = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
  final out = <String, (String, double, String)>{};
  final site = store == 'dirk' ? 'www.dirk.nl' : 'www.dekamarkt.nl';
  try {
    final r = await http.get('https://$site/aanbiedingen');
    if (r.status == 200 && !isChallenge(r.body)) {
      out.addAll(parseDetailresultOffers(r.body, today, photos: photos));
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
/// [photos] gets the shop's own photo of each of them, under the same keys:
/// the file name on the shop's image server (see [detailresultPhoto]).
Map<String, (String, double, String)> parseDetailresultOffers(
  String html,
  String today, {
  Map<String, String>? photos,
}) {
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
        final pic = info is Map ? detailresultPhoto(info['image']) : null;
        if (pic != null) photos?['${a['productId']}'] = pic;
        if (info is Map && info['headerText'] != null) {
          final key = sizedKey(
            '${info['headerText']}',
            '${info['packaging'] ?? ''}',
          );
          final had = out[key];
          out[key] = had == null || had == (label, unit, last)
              ? (label, unit, last)
              : ('', 0, ''); // two products, one name: no match
          if (pic != null) photos?.putIfAbsent(key, () => pic);
        }
      }
    }
  }
  return out;
}

/// The file name of a product photo on Dirk's or DekaMarkt's image server,
/// from the "artikelen/…png" the promotions page gives. Null for anything
/// that is not plainly such a file.
String? detailresultPhoto(Object? image) {
  if (image is! String) return null;
  return RegExp(
    r'^artikelen/([A-Za-z0-9_.-]+\.(?:png|jpe?g|webp))$',
  ).firstMatch(image)?[1];
}

/// Words of a product name, lowercased and sorted, so "Cadillacs
/// bosvruchtrode" and "Bosvruchtrode Cadillacs" meet.
String nameKey(String name) => (RegExp(
  r'[a-z0-9]+',
).allMatches(name.toLowerCase()).map((m) => m[0]!).toList()..sort()).join(' ');

/// [nameKey] plus the pack size, for matching a promotion by name.
String sizedKey(String name, String size) =>
    'n:${nameKey(name)}|${(packFor(name, size))?.key ?? ''}';

/// PLUS's promotions of today, by article number (the digits that end a
/// PLUS product slug): (label, price per item, last day).
///
/// Read from the two data calls plus.nl's own promotions pages make: the
/// list of this week's and next week's offers, then each offer's products.
/// These are not a published API; the version tags they need are read from
/// the site's own scripts so a site update does not silently break them.
/// One request at a time with a pause. Empty when anything fails.
Future<Map<String, (String, double, String)>> plusPromotions({
  PoliteClient? client,
  DateTime? now,
  Map<String, String>? photos,
}) async {
  final http = client ?? PoliteClient();
  final today = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
  final out = <String, (String, double, String)>{};
  const site = 'https://www.plus.nl';
  const list =
      'ECP_Composition_CW/Promotions/Promotion_LP_Content_TF_OptimizationECOP9566'
      '/DataActionGetPromotionList_Optimization';
  const detail =
      'ECP_Promotion_CW/PromotionDetailsFlow/PromotionOffer_DP_Content'
      '/DataActionPromotionOfferDetail_Get';
  try {
    final module = RegExp(r'"versionToken"\s*:\s*"([^"]+)"').firstMatch(
      (await http.get('$site/moduleservices/moduleversioninfo')).body,
    )?[1];
    if (module == null) {
      stderr.writeln('PLUS promotions: no module version');
      return out;
    }
    // OutSystems' fixed token for visitors who are not logged in.
    final csrf =
        RegExp(r'AnonymousCSRFToken="([^"]+)"').firstMatch(
          (await http.get('$site/scripts/OutSystems.js')).body,
        )?[1] ??
        'T6C+9iB49TLra4jEsMeSckDMNhQ=';
    Future<String?> apiOf(String action) async {
      final script = action.split('/').take(3).join('.');
      final js = await http.get('$site/ECOP/scripts/$script.mvc.js');
      return RegExp(
        '"screenservices/${RegExp.escape(action)}", "([^"]+)"',
      ).firstMatch(js.body)?[1];
    }

    final listApi = await apiOf(list), detailApi = await apiOf(detail);
    if (listApi == null || detailApi == null) {
      stderr.writeln('PLUS promotions: site scripts changed');
      return out;
    }
    Future<Map?> call(String action, String api, Map vars) async {
      final r = await http.postJson(
        '$site/screenservices/$action',
        {
          'versionInfo': {'moduleVersion': module, 'apiVersion': api},
          'viewName': 'MainFlow.Promotions',
          'screenData': {'variables': vars},
        },
        headers: {'x-csrftoken': csrf, 'outsystems-locale': 'nl-NL'},
      );
      if (r.status != 200) return null;
      final j = jsonDecode(r.body);
      return j is Map && j['data'] is Map ? j['data'] as Map : null;
    }

    final offers = <Map>[];
    for (final period in [1, 2]) {
      final data = await call(list, listApi, {
        'PromotionPeriodId': period,
        'StoreNumber': 0,
      });
      if (data != null) offers.addAll(plusOffers(data, today));
    }
    var pages = 0;
    for (final o in offers) {
      if (o['IsSingleProduct'] == true) {
        out.addAll(plusOfferProducts(o, const [], photos: photos));
        continue;
      }
      if (plusLabel(o).isEmpty && _num(o['NewPrice']) <= 0) continue;
      final d = await call(detail, detailApi, {
        'StoreNumber': 0,
        'PromotionOfferId': '${o['Slug']}',
      });
      final products = (d?['PromotionOfferDetail']?['ProductList']?['List']);
      if (products is! List) continue;
      pages++;
      out.addAll(plusOfferProducts(o, products, photos: photos));
    }
    stdout.writeln(
      'PLUS: ${offers.length} offers today, $pages read, '
      '${out.length} products',
    );
  } catch (e) {
    stderr.writeln('PLUS promotions: $e');
  }
  if (client == null) http.close();
  return out;
}

/// The path of a PLUS product photo on PLUS's image host, from the address
/// the promotions give. Null for anything else.
String? plusPhoto(Object? url) {
  if (url is! String) return null;
  return RegExp(
    r'^https://images\.ctfassets\.net/s0lodsnpsezb/'
    r'([A-Za-z0-9_-]+/[a-f0-9]+/[A-Za-z0-9_.-]+\.(?:png|jpe?g|webp))$',
  ).firstMatch(url)?[1];
}

double _num(Object? v) => double.tryParse('$v') ?? 0;

/// The offers in a PLUS promotion list that run on [today], without the
/// "free delivery above X euro" ones (no lower price for anything).
List<Map> plusOffers(Map data, String today) {
  final out = <Map>[];
  for (final c in (data['PromotionOfferList']?['List'] as List? ?? const [])) {
    if (c is! Map) continue;
    for (final o in (c['Category']?['Offers']?['List'] as List? ?? const [])) {
      if (o is Map &&
          o['IsFreeDeliveryOffer'] != true &&
          '${o['StartDate']}'.compareTo(today) <= 0 &&
          '${o['EndDate']}'.compareTo(today) >= 0) {
        out.add(o);
      }
    }
  }
  return out;
}

/// PLUS's wording ("1+1 GRATIS", "2 VOOR 7.50") the way the app shows the
/// other chains': "1+1 gratis", "2 voor 7,50". Empty when the offer names
/// only a new price, or prices by weight (another size than the shelf's).
String plusLabel(Map offer) {
  final raw = '${offer['DisplayInfo_Label'] ?? ''}'.trim().toLowerCase();
  if (RegExp(r'\b(gram|kilo|kg|liter)\b').hasMatch(raw)) return '';
  return raw
      .replaceAll(RegExp(r'\s+%'), '%')
      .replaceAllMapped(RegExp(r'(\d)\.(\d\d)\b'), (m) => '${m[1]},${m[2]}');
}

/// The products of one PLUS offer with their price under it: article
/// number → (label, price per item, last day). A single-product offer
/// carries its own product; otherwise [products] is the offer's product
/// list from its detail call.
Map<String, (String, double, String)> plusOfferProducts(
  Map offer,
  List products, {
  Map<String, String>? photos,
}) {
  final out = <String, (String, double, String)>{};
  final raw = '${offer['DisplayInfo_Label'] ?? ''}'.toLowerCase();
  if (RegExp(r'\b(gram|kilo|kg|liter)\b').hasMatch(raw)) return out;
  final label = plusLabel(offer);
  final last = '${offer['EndDate']}';
  final now = _num(offer['NewPrice']);
  void add(String sku, double normal, {required bool single, Object? image}) {
    if (sku.isEmpty || normal <= 0) return;
    // A group's "new price" is often for the example (two packs for 1+1),
    // so it only counts on its own when the wording says nothing.
    final unit = label.isEmpty
        ? unitPrice('', normal, now: now)
        : single && now > 0
        ? unitPrice('', normal, now: now) ?? unitPrice(label, normal)
        : unitPrice(label, normal);
    if (unit == null || unit < normal * .25) return;
    if (label.isEmpty && unit < normal * .5) return; // not this item's price
    final shown = label.isEmpty
        ? 'Voor ${now.toStringAsFixed(2).replaceAll('.', ',')}'
        : label;
    out[sku] = (shown, unit, last);
    final pic = plusPhoto(image);
    if (pic != null) photos?[sku] = pic;
  }

  if (offer['IsSingleProduct'] == true) {
    add(
      '${offer['Product_SKU'] ?? ''}',
      _num(offer['PriceOriginal_Product']),
      single: true,
      image: offer['ImageURL'],
    );
  }
  for (final p in products) {
    if (p is! Map || p['PLP_Str'] is! Map) continue;
    add(
      '${p['PLP_Str']['SKU'] ?? ''}',
      _num(p['Price_Original']),
      single: false,
      image: p['PLP_Str']['ImageURL'],
    );
  }
  return out;
}
