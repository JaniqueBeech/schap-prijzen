// Writes assets/catalog.json: every product of every chain in the catalogue,
// grouped (see tool/catalog.dart). Published next to prices.json.
//
//   dart run tool/build_catalog.dart                   # download the dataset
//   dart run tool/build_catalog.dart supermarkets.json # use a local copy
import 'dart:convert';
import 'dart:io';

import 'catalog.dart';
import 'deals.dart';
import 'promotions.dart' show jumboSku;

const source =
    'https://raw.githubusercontent.com/supermarkt/checkjebon/main/data/supermarkets.json';

Future<void> main(List<String> args) async {
  final local = args.where((a) => !a.startsWith('-')).firstOrNull;
  final String body;
  if (local != null) {
    body = await File(local).readAsString();
  } else {
    final res = await (await HttpClient().getUrl(Uri.parse(source))).close();
    if (res.statusCode != 200) {
      stderr.writeln('Download failed: HTTP ${res.statusCode}');
      exit(1);
    }
    body = await res.transform(utf8.decoder).join();
  }
  final data = {
    for (final s in jsonDecode(body) as List) s['n'] as String: s['d'] as List,
  };
  final groups = buildGroups(data);
  final multi = groups.where((g) => (g['o'] as List).length > 1).length;
  final alike = groups.where((g) => g['a'] == 1).length;
  final offers = groups.fold<int>(0, (n, g) => n + (g['o'] as List).length);
  if (offers < 20000) {
    // A broken download must not replace yesterday's catalogue.
    stderr.writeln('Only $offers products: not writing the catalogue');
    exit(1);
  }
  // Promotions, per offer ("store:slug" → [label, price per item, last day]).
  final deals = <String, List<Object>>{};
  // Photos that came with the promotions, for tool/build_images.dart.
  final dealPhotos = <String, String>{};
  if (!args.contains('--no-deals')) {
    final bonus = await ahBonus();
    final ah = catalogStores.indexOf('ah');
    for (final g in groups) {
      for (final o in g['o'] as List) {
        if (o[0] != ah) continue;
        final id = RegExp(r'wi(\d+)').firstMatch('${o[2]}')?[1];
        final b = id == null ? null : bonus[id];
        if (b == null || b.$2 >= (o[1] as num)) continue;
        deals['ah:${o[2]}'] = [b.$1, b.$2, b.$3];
      }
    }
    stdout.writeln(
      'AH Bonus: ${bonus.length} promotions, ${deals.length} in the catalogue',
    );
    final jumbo = await jumboPromotions();
    final j = catalogStores.indexOf('jumbo');
    var n = 0;
    for (final g in groups) {
      for (final o in g['o'] as List) {
        if (o[0] != j) continue;
        final sku = jumboSku('${o[2]}');
        final d = sku == null ? null : jumbo[sku];
        if (d == null || d.$2 >= (o[1] as num)) continue;
        deals['jumbo:${o[2]}'] = [d.$1, d.$2, d.$3];
        n++;
      }
    }
    stdout.writeln('Jumbo: $n promotions in the catalogue');
    for (final store in ['dirk', 'dekamarkt']) {
      final photos = <String, String>{};
      final promos = await detailresultPromotions(store, photos: photos);
      final idx = catalogStores.indexOf(store);
      var k = 0;
      for (final g in groups) {
        for (final o in g['o'] as List) {
          if (o[0] != idx) continue;
          final shelf = (o[1] as num).toDouble();
          final name = o.length > 3 ? '${o[3]}' : '${g['n']}';
          final key = [
            '${o[2]}',
            sizedKey(name, '${g['s'] ?? ''}'),
            sizedKey('${g['n']}', '${g['s'] ?? ''}'),
          ].where(promos.containsKey).firstOrNull;
          final d = promos[key];
          // A name match must still look like the same item's price.
          if (d == null || d.$1.isEmpty || d.$2 >= shelf) continue;
          if (d.$2 < shelf * .3) continue;
          deals['$store:${o[2]}'] = [d.$1, d.$2, d.$3];
          k++;
          // The shop's own photo of it: "d:" Dirk, "k:" DekaMarkt ("p:" PLUS).
          final pic = photos[key];
          if (pic != null) {
            dealPhotos['$store:${o[2]}'] =
                '${store == 'dirk' ? 'd' : 'k'}:$pic';
          }
        }
      }
      stdout.writeln('$store: $k promotions in the catalogue');
    }
    // PLUS slugs end in the article number the promotions use.
    final plusPhotos = <String, String>{};
    final plus = await plusPromotions(photos: plusPhotos);
    final pi = catalogStores.indexOf('plus');
    var p = 0;
    for (final g in groups) {
      for (final o in g['o'] as List) {
        if (o[0] != pi) continue;
        final sku = RegExp(r'-(\d+)$').firstMatch('${o[2]}')?[1];
        final d = sku == null ? null : plus[sku];
        final shelf = (o[1] as num).toDouble();
        if (d == null || d.$2 >= shelf || d.$2 < shelf * .3) continue;
        deals['plus:${o[2]}'] = [d.$1, d.$2, d.$3];
        final pic = plusPhotos[sku];
        if (pic != null) dealPhotos['plus:${o[2]}'] = 'p:$pic';
        p++;
      }
    }
    stdout.writeln('plus: $p promotions in the catalogue');
  }
  final out = File('assets/catalog.json');
  await out.create(recursive: true);
  await out.writeAsString(
    jsonEncode({
      'updated': DateTime.now().toUtc().toIso8601String(),
      'source': 'Checkjebon open data (MIT)',
      'stores': catalogStores,
      'groups': groups,
      'deals': deals,
    }),
  );
  await File(
    'assets/deal_photos.json',
  ).writeAsString(jsonEncode({'img': dealPhotos}));
  stdout.writeln('${dealPhotos.length} photos from promotion pages');
  stdout.writeln(
    'Catalogue: $offers products in ${groups.length} entries, '
    '$multi at more than one chain ($alike look-alikes), '
    '${(await out.length()) ~/ 1024} kB',
  );
}
