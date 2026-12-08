// Checks prices.json and price_history.json before they are published.
//
//   dart run tool/validate_feed.dart [dir]              # format only
//   dart run tool/validate_feed.dart [dir] --links      # + dead links
//     --max-dead=0.05     fail when a checked store has more dead links
//     --sample=N          check at most N links per store (default: all)
//     --json=out.json     write the per-store numbers
//     --compare=old.json  print a before/after table against such a file
//
// [dir] holds both files (default: assets). Exit code 1 on any format error
// or too many dead links, so the daily job publishes nothing broken.
//
// Which links can be checked honestly, and how:
//   hoogvliet  www.hoogvliet.com/product/<slug> answers with a 301; a known
//              slug redirects to a URL with a 9-digit article number. URLs
//              that already carry the article number came from that redirect
//              and count as resolved; search pages count as fallbacks.
//   jumbo      HEAD request: 404/410 is dead.
//   aldi       HEAD request: 404/410 is dead.
//   ah         not checked: ah.nl blocks scripts (403).
//   plus       not checked: the site answers 200 for every URL.
//   dirk       not checked: dirk.nl's terms forbid spidering.
import 'dart:convert';
import 'dart:io';
import 'hoogvliet.dart' as hoogvliet;
import 'net.dart';

final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _store = RegExp(r'^[a-z][a-z0-9]*$');
const _itemKeys = {'p', 'n', 's', 'u', 'img', 'deal'};
const _dealKeys = {'label', 'p', 'end'};
const _checkable = {'hoogvliet', 'jumbo', 'aldi'};
final _article = RegExp(r'/product/[^/]+-\d{9}$');

final errors = <String>[];
final warnings = <String>[];
void err(String m) => errors.length < 200 ? errors.add(m) : null;

String? _arg(List<String> args, String name) => args
    .where((a) => a.startsWith('--$name='))
    .map((a) => a.substring(name.length + 3))
    .firstOrNull;

bool _url(Object? v) {
  if (v is! String) return false;
  final u = Uri.tryParse(v);
  return u != null && u.scheme == 'https' && u.host.isNotEmpty;
}

void checkPrices(Object? j) {
  if (j is! Map) return err('prices.json: not an object');
  final extra = j.keys.toSet().difference({'updated', 'source', 'stores'});
  if (extra.isNotEmpty) err('prices.json: unexpected keys $extra');
  if (j['updated'] is! String || DateTime.tryParse(j['updated']) == null) {
    err('prices.json: "updated" is not an ISO time');
  }
  if (j['source'] is! String || (j['source'] as String).isEmpty) {
    err('prices.json: "source" missing');
  }
  final stores = j['stores'];
  if (stores is! Map || stores.isEmpty) return err('prices.json: no stores');
  for (final MapEntry(key: store, value: items) in stores.entries) {
    if (store is! String || !_store.hasMatch(store)) {
      err('store id "$store" is not lower-case letters');
    }
    if (items is! Map || items.isEmpty) {
      err('$store: no products');
      continue;
    }
    for (final MapEntry(key: id, value: v) in items.entries) {
      final at = '$store/$id';
      if (v is! Map) {
        err('$at: not an object');
        continue;
      }
      final bad = v.keys.toSet().difference(_itemKeys);
      if (bad.isNotEmpty) err('$at: unexpected keys $bad');
      final p = v['p'];
      if (p is! num || p <= 0) err('$at: price "p" must be > 0');
      if (p is num && p < .10) err('$at: price $p looks like a placeholder');
      if (v['n'] is! String || (v['n'] as String).trim().isEmpty) {
        err('$at: name "n" missing');
      }
      if (v['s'] is! String) err('$at: size "s" must be a string');
      if (v.containsKey('u')) {
        if (!_url(v['u'])) {
          err('$at: link "u" is not an https URL');
        } else if (RegExp(r'&[a-z]+;|&#\d+;|%26').hasMatch(v['u'])) {
          err('$at: link still holds an HTML entity: ${v['u']}');
        }
      }
      if (v.containsKey('img') && !_url(v['img'])) {
        warnings.add('$at: photo is not an https URL');
      }
      if (v.containsKey('deal')) {
        final d = v['deal'];
        if (d is! Map) {
          err('$at: deal is not an object');
        } else {
          final bad = d.keys.toSet().difference(_dealKeys);
          if (bad.isNotEmpty) err('$at: deal has unexpected keys $bad');
          if (d['label'] is! String) err('$at: deal label missing');
          final dp = d['p'];
          if (dp is! num || dp <= 0) err('$at: deal price must be > 0');
          if (dp is num && p is num && dp >= p) {
            err('$at: deal price $dp is not below the shelf price $p');
          }
          final end = d['end'];
          if (end != null && (end is! String || !_day.hasMatch(end))) {
            err('$at: deal end "$end" is not YYYY-MM-DD');
          }
        }
      }
    }
  }
}

void checkHistory(Object? j, Map prices) {
  if (j is! Map) return err('price_history.json: not an object');
  if (j.isEmpty) return err('price_history.json: empty');
  if (j.length > 121) err('price_history.json: ${j.length} days (max 120)');
  for (final MapEntry(key: day, value: stores) in j.entries) {
    if (day is! String ||
        !_day.hasMatch(day) ||
        DateTime.tryParse(day) == null) {
      err('history: key "$day" is not a date');
      continue;
    }
    if (stores is! Map) {
      err('history $day: not an object');
      continue;
    }
    for (final MapEntry(key: s, value: items) in stores.entries) {
      if (items is! Map) {
        err('history $day/$s: not an object');
        continue;
      }
      for (final MapEntry(key: id, value: p) in items.entries) {
        if (p is! num || p <= 0) err('history $day/$s/$id: "$p" is no price');
      }
    }
  }
  final last = (j.keys.cast<String>().toList()..sort()).last;
  final today = j[last] as Map? ?? {};
  for (final MapEntry(key: s, value: items)
      in (prices['stores'] as Map).entries) {
    for (final MapEntry(key: id, value: v) in (items as Map).entries) {
      final h = (today[s] as Map?)?[id];
      if (h != null && h != (v as Map)['p']) {
        warnings.add('history $last/$s/$id is $h, prices.json says ${v['p']}');
      }
    }
  }
}

class Stats {
  int products = 0, links = 0, checked = 0, dead = 0, search = 0;
  int resolved = 0, unknown = 0;
  Map<String, int> toJson() => {
    'products': products, 'links': links, 'checked': checked, //
    'dead': dead, 'search': search, 'resolved': resolved, 'unknown': unknown,
  };
  static Stats from(Map j) => Stats()
    ..products = j['products'] ?? 0
    ..links = j['links'] ?? 0
    ..checked = j['checked'] ?? 0
    ..dead = j['dead'] ?? 0
    ..search = j['search'] ?? 0
    ..resolved = j['resolved'] ?? 0
    ..unknown = j['unknown'] ?? 0;
  String get deadShare =>
      checked == 0 ? 'n/a' : '${(dead * 100 / checked).toStringAsFixed(1)}%';
}

Future<Map<String, Stats>> checkLinks(Map prices, {int? sample}) async {
  final http = PoliteClient(
    perHost: const {'www.hoogvliet.com': Duration(milliseconds: 1000)},
  );
  final out = <String, Stats>{};
  for (final MapEntry(key: store, value: items)
      in (prices['stores'] as Map).entries) {
    final st = out[store as String] = Stats();
    final list = (items as Map).values.cast<Map>().toList();
    st.products = list.length;
    final urls = [
      for (final v in list)
        if (v['u'] is String) v['u'] as String,
    ];
    st.links = urls.length;
    if (!_checkable.contains(store)) continue;
    var n = 0;
    for (final u in urls) {
      if (sample != null && n >= sample) break;
      if (store == 'hoogvliet') {
        if (u.contains('/search/')) {
          st.search++;
          continue;
        }
        final path = Uri.parse(u).path;
        if (_article.hasMatch(path)) {
          st.resolved++;
          continue;
        }
        n++;
        final slug = path.replaceFirst('/product/', '');
        final (s, _) = await hoogvliet.probe(http, slug);
        _count(st, s);
      } else {
        n++;
        final r = await http.get(u, head: true);
        _count(
          st,
          r.status == 404 || r.status == 410
              ? hoogvliet.LinkState.dead
              : r.status >= 200 && r.status < 400 && !isChallenge(r.body)
              ? hoogvliet.LinkState.alive
              : hoogvliet.LinkState.unknown,
        );
      }
    }
    stdout.writeln('  $store: ${st.toJson()}');
  }
  http.close();
  return out;
}

void _count(Stats st, hoogvliet.LinkState s) {
  switch (s) {
    case hoogvliet.LinkState.alive:
      st.checked++;
    case hoogvliet.LinkState.dead:
      st.checked++;
      st.dead++;
    case hoogvliet.LinkState.unknown:
      st.unknown++;
  }
}

String _cell(Stats? s) {
  if (s == null) return '—';
  if (s.links == 0) return '${s.products} · no links';
  final how = s.checked == 0 && s.resolved == 0 && s.search == 0
      ? 'not checked'
      : '${s.dead} dead of ${s.checked} checked (${s.deadShare})'
            '${s.resolved > 0 ? ', ${s.resolved} via article no.' : ''}'
            '${s.search > 0 ? ', ${s.search} → search' : ''}';
  return '${s.products} · $how';
}

Future<void> main(List<String> args) async {
  final dir = args.where((a) => !a.startsWith('--')).firstOrNull ?? 'assets';
  final pf = File('$dir/prices.json'), hf = File('$dir/price_history.json');
  Object? prices, history;
  try {
    prices = jsonDecode(await pf.readAsString());
  } catch (e) {
    err('${pf.path}: $e');
  }
  try {
    history = jsonDecode(await hf.readAsString());
  } catch (e) {
    err('${hf.path}: $e');
  }
  if (prices != null) checkPrices(prices);
  if (history != null && prices is Map && prices['stores'] is Map) {
    checkHistory(history, prices);
  }
  if (prices is Map && prices['stores'] is Map) {
    final stores = prices['stores'] as Map;
    stdout.writeln(
      'Format: ${stores.length} stores, '
      '${stores.values.fold<int>(0, (a, b) => a + (b as Map).length)} prices, '
      '${(history as Map?)?.length ?? 0} days of history',
    );
  }

  var failed = errors.isNotEmpty;
  if (args.contains('--links') && prices is Map && prices['stores'] is Map) {
    stdout.writeln('Checking links (slowly)');
    final sample = int.tryParse(_arg(args, 'sample') ?? '');
    final stats = await checkLinks(prices, sample: sample);
    final max = double.tryParse(_arg(args, 'max-dead') ?? '') ?? .05;
    for (final MapEntry(key: s, value: st) in stats.entries) {
      if (st.checked > 0 && st.dead / st.checked > max) {
        err('$s: ${st.deadShare} dead links (max ${(max * 100).round()}%)');
        failed = true;
      }
    }
    final jsonOut = _arg(args, 'json');
    if (jsonOut != null) {
      await File(jsonOut).writeAsString(
        const JsonEncoder.withIndent(
          ' ',
        ).convert({for (final e in stats.entries) e.key: e.value.toJson()}),
      );
    }
    final cmp = _arg(args, 'compare');
    final before = cmp == null
        ? <String, Stats>{}
        : {
            for (final e
                in (jsonDecode(await File(cmp).readAsString()) as Map).entries)
              e.key as String: Stats.from(e.value as Map),
          };
    stdout.writeln();
    stdout.writeln(
      cmp == null
          ? '| Store | Products · links |\n|---|---|'
          : '| Store | Before: products · links | After: products · links |\n|---|---|---|',
    );
    for (final s in {...before.keys, ...stats.keys}) {
      stdout.writeln(
        cmp == null
            ? '| $s | ${_cell(stats[s])} |'
            : '| $s | ${_cell(before[s])} | ${_cell(stats[s])} |',
      );
    }
  }

  for (final w in warnings.take(20)) {
    stdout.writeln('warning: $w');
  }
  if (warnings.length > 20)
    stdout.writeln('… ${warnings.length - 20} more warnings');
  for (final e in errors) {
    stderr.writeln('error: $e');
  }
  if (failed || errors.isNotEmpty) {
    stderr.writeln('Feed is NOT valid (${errors.length} errors)');
    exit(1);
  }
  stdout.writeln('Feed is valid');
}
