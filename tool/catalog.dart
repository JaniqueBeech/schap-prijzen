// Builds the full product catalogue for Schap: every product of every chain
// in the Checkjebon dataset, grouped so the same product at several chains is
// one entry.
//
//   dart run tool/build_catalog.dart                 # download, write assets/catalog.json
//   dart run tool/build_catalog.dart supermarkets.json
//
// Two kinds of group:
// - "same": brand, name and pack size match exactly after normalising
//   (Calvé Pindakaas 350 g at AH, Jumbo and PLUS).
// - "alike": store brands of the same product and pack size once the chain's
//   own label is taken off the name (AH Pindakaas 600 g and Jumbo Pindakaas
//   600 g). The app labels these "vergelijkbaar".
// Products without a readable pack size are never grouped: "Bananen" per
// piece and per kilo are not the same thing.
import 'package:schap/data/match_rules.dart' show normName;

/// Chains in the catalogue. Lidl's dataset is unreliable (see the price
/// job), Vomar and Poiesz carry too little to compare.
const catalogStores = [
  'ah',
  'jumbo',
  'plus',
  'dirk',
  'hoogvliet',
  'dekamarkt',
  'spar',
];

/// Labels a chain sells its own products under, as they start a product
/// name. Longest first, so "ah biologisch" is taken off before "ah".
/// Only the chain's name is taken off: "AH Biologisch Tarwebloem" becomes
/// "biologisch tarwebloem", so organic is only compared with organic.
const storeBrands = [
  'ah', 'jumbo', 'plus', 'dirk', '1 de beste', 'hoogvliet', 'g woon', //
  'dekamarkt', 'spar', 'budget huismerk',
];

/// A pack size with its kind, so 500 g never equals 500 ml.
class Pack {
  final String kind; // g, ml, st
  final double amount;
  const Pack(this.kind, this.amount);

  /// Rounded so 1,5 liter and 1500 ml give the same key.
  String get key => '$kind${amount.round()}';
}

final _mult = RegExp(
  r'(\d+)\s*x\s*(\d+(?:[.,]\d+)?)\s*(kilogram|kg|kilo|gram|gr|g|liter|ltr|lt|l|ml|cl|stuks|stuk|st)\b',
);
final _single = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(kilogram|kg|kilo|gram|gr|g|liter|ltr|lt|l|ml|cl|milliliter|stuks|stuk|st|rollen|rol|tabletten|tabs|capsules|pads|zakjes)\b',
);

Pack? _unit(double n, String u) => switch (u) {
  'kilogram' || 'kg' || 'kilo' => Pack('g', n * 1000),
  'gram' || 'gr' || 'g' => Pack('g', n),
  'liter' || 'ltr' || 'lt' || 'l' => Pack('ml', n * 1000),
  'cl' => Pack('ml', n * 10),
  'ml' || 'milliliter' => Pack('ml', n),
  _ => Pack('st', n),
};

double _num(String s) => double.parse(s.replaceAll(',', '.'));

/// Pack size from a size text or a name; null when neither names one.
Pack? packOf(String text) {
  final t = text.toLowerCase();
  final m = _mult.firstMatch(t);
  if (m != null) {
    final p = _unit(_num(m[2]!), m[3]!)!;
    return Pack(p.kind, p.amount * int.parse(m[1]!));
  }
  final s = _single.firstMatch(t);
  if (s == null) return null;
  return _unit(_num(s[1]!), s[2]!);
}

/// The size field first, the name when the field names none.
Pack? packFor(String name, String size) => packOf(size) ?? packOf(name);

/// [normName] without the chain's own label at the start, or null when the
/// name does not start with one.
String? withoutStoreBrand(String norm) {
  for (final b in storeBrands) {
    if (norm.startsWith('$b ')) {
      final rest = norm.substring(b.length + 1).trim();
      return rest.length >= 3 ? rest : null;
    }
  }
  return null;
}

/// One product at one chain.
class Offer {
  final String store, name, size, slug;
  final double price;
  final Pack? pack;
  Offer(this.store, this.name, this.size, this.slug, this.price)
    : pack = packFor(name, size);

  /// [chain index, price, link slug, own name when it differs from the
  /// entry's]. The app builds the product page from the slug.
  List<Object?> toJson(String title) => [
    catalogStores.indexOf(store),
    price,
    slug,
    if (name != title) name,
  ];
}

/// Groups every offer: exact matches first, then store-brand look-alikes,
/// the rest alone. One offer per chain per group, the cheapest.
List<Map<String, Object?>> buildGroups(Map<String, List> data) {
  final offers = <Offer>[];
  for (final store in catalogStores) {
    for (final raw in data[store] ?? const []) {
      final r = raw as Map<String, dynamic>;
      final p = (r['p'] as num?)?.toDouble();
      final n = '${r['n'] ?? ''}'.trim();
      if (p == null || p < .10 || n.isEmpty) continue;
      offers.add(
        Offer(store, n, '${r['s'] ?? ''}'.trim(), '${r['l'] ?? ''}', p),
      );
    }
  }

  final exact = <String, List<Offer>>{};
  final alone = <Offer>[];
  for (final o in offers) {
    if (o.pack == null) {
      alone.add(o);
      continue;
    }
    exact.putIfAbsent('${normName(o.name)}|${o.pack!.key}', () => []).add(o);
  }

  final groups = <Map<String, Object?>>[];
  final alikePool = <String, List<List<Offer>>>{};
  exact.forEach((key, list) {
    final stores = list.map((o) => o.store).toSet();
    final norm = key.split('|').first;
    final bare = withoutStoreBrand(norm);
    // A single-chain store brand may have a look-alike at another chain.
    if (stores.length == 1 && bare != null) {
      alikePool
          .putIfAbsent('$bare|${list.first.pack!.key}', () => [])
          .add(list);
      return;
    }
    for (final part in _clean(list)) {
      groups.add(_group(part, alike: false));
    }
  });
  alikePool.forEach((key, lists) {
    final stores = {for (final l in lists) ...l.map((o) => o.store)};
    if (stores.length > 1) {
      for (final part in _clean([for (final l in lists) ...l])) {
        groups.add(_group(part, alike: true));
      }
    } else {
      for (final l in lists) {
        groups.add(_group(_clean(l).first, alike: false));
      }
    }
  });
  for (final o in alone) {
    groups.add(_group([o], alike: false));
  }
  groups.sort(
    (a, b) => (b['o'] as List).length.compareTo((a['o'] as List).length),
  );
  return groups;
}

/// How far a chain's price may sit from the others in one entry. Beyond it
/// the "same" product is almost always a multipack without a count in the
/// data (Jumbo: "HiPRO 300ml" for €14,79 is a tray of six) or a placeholder.
const maxSpread = 2.2;

/// One offer per chain (the cheapest), without prices that cannot be the
/// same pack. A pair too far apart is split instead.
List<List<Offer>> _clean(List<Offer> list) {
  final best = <String, Offer>{};
  for (final o in list) {
    final cur = best[o.store];
    if (cur == null || o.price < cur.price) best[o.store] = o;
  }
  final kept = best.values.toList()..sort((a, b) => a.price.compareTo(b.price));
  if (kept.length < 2) return [kept];
  if (kept.length == 2) {
    return kept.last.price / kept.first.price > maxSpread
        ? [
            [kept.first],
            [kept.last],
          ]
        : [kept];
  }
  final median = kept[kept.length ~/ 2].price;
  final inside = kept
      .where(
        (o) => o.price <= median * maxSpread && o.price >= median / maxSpread,
      )
      .toList();
  return [
    inside,
    for (final o in kept)
      if (!inside.contains(o)) [o],
  ];
}

Map<String, Object?> _group(List<Offer> kept, {required bool alike}) {
  final names = kept.map((o) => o.name).toList()
    ..sort((a, b) => a.length.compareTo(b.length));
  final norm = normName(names.first);
  final title = alike ? (withoutStoreBrand(norm) ?? norm) : names.first;
  final size = kept
      .map((o) => o.size)
      .firstWhere((s) => s.isNotEmpty, orElse: () => '');
  final shown = alike ? title[0].toUpperCase() + title.substring(1) : title;
  return {
    'n': shown,
    's': size.replaceFirst(RegExp(r'^Per ', caseSensitive: false), ''),
    if (alike && kept.length > 1) 'a': 1,
    'o': [for (final o in kept) o.toJson(shown)],
  };
}
