// Writes assets/catalog.json: every product of every chain in the catalogue,
// grouped (see tool/catalog.dart). Published next to prices.json.
//
//   dart run tool/build_catalog.dart                   # download the dataset
//   dart run tool/build_catalog.dart supermarkets.json # use a local copy
import 'dart:convert';
import 'dart:io';

import 'catalog.dart';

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
  final out = File('assets/catalog.json');
  await out.create(recursive: true);
  await out.writeAsString(
    jsonEncode({
      'updated': DateTime.now().toUtc().toIso8601String(),
      'source': 'Checkjebon open data (MIT)',
      'stores': catalogStores,
      'groups': groups,
    }),
  );
  stdout.writeln(
    'Catalogue: $offers products in ${groups.length} entries, '
    '$multi at more than one chain ($alike look-alikes), '
    '${(await out.length()) ~/ 1024} kB',
  );
}
