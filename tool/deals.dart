// Promotions for the whole catalogue: what a promotion costs per item,
// read from the shop's own wording, and Albert Heijn's full Bonus list.
import 'dart:convert';
import 'dart:io';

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
