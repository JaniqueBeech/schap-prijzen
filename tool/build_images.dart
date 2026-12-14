// Finds a product photo for every catalogue entry, a few thousand per run,
// and keeps what it found in images.json so the next run continues where
// this one stopped.
//
//   dart run tool/build_images.dart [catalog.json] [images.json] [--max=4000]
//
// Sources, per offer in the entry, first that works:
//   Albert Heijn  the catalogue search its own app uses (matched on product id)
//   Jumbo         og:image on the product page
//   SPAR          the JSON-LD "image" on the product page
// Entries sold only elsewhere (PLUS, Dirk, Hoogvliet, DekaMarkt) are looked
// up by exact name in the AH catalogue: A-brands usually are there too.
//
// images.json: {"updated", "img": {"store:slug": "a:…|j:…|s:…"},
//               "miss": {"store:slug": "yyyy-mm-dd"}}
// The short prefixes stand for the stores' image hosts (see the app's
// full_catalog.dart). A miss is retried after 30 days.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

final _http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
const _browser =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Safari/537.36';

Future<String?> _get(String url, Map<String, String> headers) async {
  try {
    final req = await _http.getUrl(Uri.parse(url));
    headers.forEach(req.headers.set);
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join();
    return res.statusCode == 200 ? body : null;
  } catch (_) {
    return null;
  }
}

String? _ahToken;
Future<String?> ahToken() async {
  if (_ahToken != null) return _ahToken;
  try {
    final req = await _http.postUrl(
      Uri.parse('https://api.ah.nl/mobile-auth/v1/auth/token/anonymous'),
    );
    req.headers.set('content-type', 'application/json');
    req.headers.set('user-agent', 'Appie/8.22.3');
    req.write(jsonEncode({'clientId': 'appie'}));
    final res = await req.close();
    _ahToken =
        jsonDecode(await res.transform(utf8.decoder).join())['access_token']
            as String?;
  } catch (_) {}
  return _ahToken;
}

final _ahImage = RegExp(r'/dam/product/AHI_([0-9a-f]+)');

/// AH products for a search, as (webshop id, lower-case title, short image).
Future<List<(String, String, String)>> ahSearch(String query) async {
  final token = await ahToken();
  if (token == null) return const [];
  final body = await _get(
    'https://api.ah.nl/mobile-services/product/search/v2'
    '?query=${Uri.encodeQueryComponent(query)}&sortOn=RELEVANCE&size=12',
    {
      'authorization': 'Bearer $token',
      'user-agent': 'Appie/8.22.3',
      'x-application': 'AHWEBSHOP',
    },
  );
  if (body == null) return const [];
  final out = <(String, String, String)>[];
  for (final p in (jsonDecode(body)['products'] as List? ?? [])) {
    final m = _ahImage.firstMatch(jsonEncode(p['images'] ?? []));
    if (m == null) continue;
    out.add(('${p['webshopId']}', '${p['title']}'.toLowerCase(), 'a:${m[1]}'));
  }
  return out;
}

/// Albert Heijn's first 10 000 products in ten pages: photo by webshop id
/// and by lower-case title.
Future<(Map<String, String>, Map<String, String>)> ahBulk() async {
  final byId = <String, String>{}, byTitle = <String, String>{};
  final token = await ahToken();
  if (token == null) return (byId, byTitle);
  for (var page = 0; page < 10; page++) {
    final body = await _get(
      'https://api.ah.nl/mobile-services/product/search/v2'
      '?query=&size=1000&page=$page&sortOn=RELEVANCE',
      {
        'authorization': 'Bearer $token',
        'user-agent': 'Appie/8.22.3',
        'x-application': 'AHWEBSHOP',
      },
    );
    if (body == null) break;
    final list = jsonDecode(body)['products'] as List? ?? [];
    if (list.isEmpty) break;
    for (final p in list) {
      final m = _ahImage.firstMatch(jsonEncode(p['images'] ?? []));
      if (m == null) continue;
      byId['${p['webshopId']}'] = 'a:${m[1]}';
      byTitle.putIfAbsent(_fold('${p['title']}'), () => 'a:${m[1]}');
    }
  }
  return (byId, byTitle);
}

final _og = RegExp(
  r'''<meta[^>]*(?:content="([^"]+)"[^>]*property="og:image"|property="og:image"[^>]*content="([^"]+)")''',
);
const _jumboHost = 'https://www.jumbo.com/dam-images/fit-in/360x360/Products/';
final _sparImage = RegExp(
  r'"image":\s*"https://media\.spar\.nl/productdetail/([^"]+)"',
);

/// One offer's photo, short form, or null.
Future<String?> photo(String store, String slug, String name) async {
  switch (store) {
    case 'ah':
      final id = RegExp(r'wi(\d+)').firstMatch(slug)?[1];
      if (id == null) return null;
      for (final (wid, _, img) in await ahSearch(name)) {
        if (wid == id) return img;
      }
      return null;
    case 'jumbo':
      final html = await _get('https://www.jumbo.com/producten/$slug', {
        'user-agent': _browser,
      });
      final m = html == null ? null : _og.firstMatch(html);
      final url = m?[1] ?? m?[2];
      return url != null && url.startsWith(_jumboHost)
          ? 'j:${url.substring(_jumboHost.length)}'
          : null;
    case 'spar':
      final html = await _get('https://www.spar.nl/$slug', {
        'user-agent': _browser,
      });
      final m = html == null ? null : _sparImage.firstMatch(html);
      return m == null ? null : 's:${m[1]}';
  }
  return null;
}

/// The order photos are looked up in: entries with an offer in [deals]
/// ("store:slug") first, then those sold at the most chains.
int Function(List<(String, String, String)>, List<(String, String, String)>)
lookupOrder(Set<Object?> deals) {
  bool onOffer(List<(String, String, String)> offers) =>
      offers.any((o) => deals.contains('${o.$1}:${o.$2}'));
  return (a, b) {
    final d = (onOffer(b) ? 1 : 0) - (onOffer(a) ? 1 : 0);
    return d != 0 ? d : b.length - a.length;
  };
}

/// Puts the photos of a deal_photos.json ({"img": {"store:slug": "d:…"}})
/// into [img] and returns how many there were.
int mergeDealPhotos(Map<String, String> img, Map<String, dynamic> file) {
  var n = 0;
  for (final MapEntry(:key, :value) in ((file['img'] as Map?) ?? {}).entries) {
    if (key is! String || value is! String) continue;
    if (!RegExp(
      r'^([dk]:|p:[A-Za-z0-9_-]+/[a-f0-9]+/)[A-Za-z0-9_.-]+$',
    ).hasMatch(value)) {
      continue;
    }
    img[key] = value;
    n++;
  }
  return n;
}

String _fold(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

Future<void> main(List<String> args) async {
  final paths = args.where((a) => !a.startsWith('--')).toList();
  final catalogPath = paths.isNotEmpty ? paths[0] : 'assets/catalog.json';
  final imagesPath = paths.length > 1 ? paths[1] : 'assets/images.json';
  final max = int.parse(
    args
            .where((a) => a.startsWith('--max='))
            .map((a) => a.substring(6))
            .firstOrNull ??
        '4000',
  );

  final cat = jsonDecode(await File(catalogPath).readAsString());
  final stores = (cat['stores'] as List).cast<String>();
  final file = File(imagesPath);
  final saved = file.existsSync()
      ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
      : <String, dynamic>{};
  final img = <String, String>{
    ...((saved['img'] as Map?) ?? {}).cast<String, String>(),
  };
  final miss = <String, String>{
    ...((saved['miss'] as Map?) ?? {}).cast<String, String>(),
  };
  // Photos the promotion pages gave (tool/build_catalog.dart). Theirs win:
  // the shops rename these files, so today's name replaces an older one.
  final extra = File('${File(catalogPath).parent.path}/deal_photos.json');
  if (extra.existsSync()) {
    final found = mergeDealPhotos(
      img,
      jsonDecode(await extra.readAsString()) as Map<String, dynamic>,
    );
    stdout.writeln('$found photos from promotion pages');
  }
  final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  final retry = DateTime.now().subtract(const Duration(days: 30));
  bool fresh(String key) {
    final d = DateTime.tryParse(miss[key] ?? '');
    return d == null || d.isBefore(retry);
  }

  // Entries without a photo yet. Products on offer first: the app shows
  // those on its promotions page, where a card without a photo stands out.
  // Then those at the most chains: they are the ones people look for.
  final deals = ((cat['deals'] as Map?) ?? const {}).keys.toSet();
  final todo = <List<(String, String, String)>>[];
  for (final g in cat['groups'] as List) {
    final offers = [
      for (final o in g['o'] as List)
        (
          stores[o[0] as int],
          '${o[2]}',
          o.length > 3 ? '${o[3]}' : '${g['n']}',
        ),
    ];
    if (offers.any((o) => img.containsKey('${o.$1}:${o.$2}'))) continue;
    todo.add(offers);
  }
  // Not the ones every lookup already failed for this month: they would
  // fill the run's quota without a single request, day after day.
  final before = todo.length;
  todo.removeWhere(
    (offers) =>
        !fresh('n:${offers.first.$1}:${offers.first.$2}') &&
        offers
            .where((o) => const {'ah', 'jumbo', 'spar'}.contains(o.$1))
            .every((o) => !fresh('${o.$1}:${o.$2}')),
  );
  stdout.writeln('${before - todo.length} tried recently, skipped');
  todo.sort(lookupOrder(deals));

  // The bulk list first: most AH products and many A-brands in one go.
  final (ahById, ahByTitle) = await ahBulk();
  var bulk = 0;
  todo.removeWhere((offers) {
    String? hit;
    for (final o in offers) {
      final wid = o.$1 == 'ah'
          ? (RegExp(r'wi(\d+)').firstMatch(o.$2)?[1])
          : null;
      hit = (wid == null ? null : ahById[wid]) ?? ahByTitle[_fold(o.$3)];
      if (hit != null) break;
    }
    if (hit == null) return false;
    img['${offers.first.$1}:${offers.first.$2}'] = hit;
    bulk++;
    return true;
  });
  stdout.writeln('$bulk photos from the AH list (${ahById.length} products)');
  stdout.writeln('${todo.length} entries without a photo, up to $max now');

  Future<void> save() async {
    // Forget offers that left the catalogue, so the file does not grow forever.
    final live = <String>{
      for (final g in cat['groups'] as List)
        for (final o in g['o'] as List) '${stores[o[0] as int]}:${o[2]}',
    };
    img.removeWhere((k, _) => !live.contains(k));
    // One photo per entry is enough: the app checks every offer.
    for (final g in cat['groups'] as List) {
      final keys = [
        for (final o in g['o'] as List)
          if (img.containsKey('${stores[o[0] as int]}:${o[2]}'))
            '${stores[o[0] as int]}:${o[2]}',
      ];
      for (final k in keys.skip(1)) {
        img.remove(k);
      }
    }
    miss.removeWhere(
      (k, _) => !live.contains(k.startsWith('n:') ? k.substring(2) : k),
    );
    await file.writeAsString(
      jsonEncode({
        'updated': DateTime.now().toUtc().toIso8601String(),
        'img': img,
        'miss': miss,
      }),
    );
  }

  var done = 0, found = 0;
  // Taken from the end, so the first in line go last in the list.
  final queue = todo.take(max).toList().reversed.toList();
  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final offers = queue.removeLast();
      done++;
      String? hit;
      // The chains' own photos first.
      for (final s in ['ah', 'jumbo', 'spar']) {
        for (final o in offers.where((o) => o.$1 == s)) {
          final key = '${o.$1}:${o.$2}';
          if (!fresh(key)) continue;
          hit = await photo(o.$1, o.$2, o.$3);
          if (hit == null) miss[key] = today;
          if (hit != null) break;
        }
        if (hit != null) break;
      }
      // Sold only elsewhere: the same name in the AH catalogue.
      final first = offers.first;
      final key = '${first.$1}:${first.$2}';
      if (hit == null && fresh('n:$key')) {
        final want = _fold(first.$3);
        for (final (_, title, image) in await ahSearch(first.$3)) {
          if (_fold(title) == want) {
            hit = image;
            break;
          }
        }
        if (hit == null) miss['n:$key'] = today;
      }
      if (hit != null) {
        found++;
        img['${offers.first.$1}:${offers.first.$2}'] = hit;
      }
      if (done % 1000 == 0) {
        stdout.writeln('  $done looked up, $found found');
        await save();
      }
      // Gentle on the shops: six lookups at a time, with a breather.
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  await Future.wait([for (var i = 0; i < 6; i++) worker()]);
  await save();
  final covered = (cat['groups'] as List).where((g) {
    return (g['o'] as List).any(
      (o) => img.containsKey('${stores[o[0] as int]}:${o[2]}'),
    );
  }).length;
  stdout.writeln(
    '$found new photos; ${img.length} offers, $covered of '
    '${(cat['groups'] as List).length} entries have one',
  );
  _http.close(force: true);
}
