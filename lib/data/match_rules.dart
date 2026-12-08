/// How Schap recognises its products in a supermarket's assortment. Shared
/// by tool/sync_prices.dart (Checkjebon data) and the Picnic link (search
/// results), so every store is matched by the same rules.
library;

import 'brand_catalog.dart';

/// How one Schap product is recognised in a supermarket's assortment.
class Rule {
  final String id;

  /// Every word must occur in the product name.
  final List<String> all;

  /// At least one must occur (empty = no constraint).
  final List<String> any;

  /// None may occur.
  final List<String> not;

  /// Pack size in base units (ml, g or pieces) and the allowed deviation.
  /// Size 0 accepts any pack (loose produce, bread).
  final double size, tol;
  const Rule(
    this.id,
    this.all,
    this.size, {
    this.any = const [],
    this.not = const [],
    this.tol = .12,
    this.exact,
    this.minSize = 0,
    this.minPieces = 0,
    this.bare = const [],
    this.altMin = 0,
    this.altMax = 0,
    this.wordsInSize = false,
  });

  /// The words of [all], [any] and [not] may also stand in the size field
  /// (ALDI: "Fijn volkoren", size "Heel").
  final bool wordsInSize;

  /// Smallest acceptable count when the pack is sold in pieces (5 bananas),
  /// next to [minSize] for packs sold by weight.
  final double minPieces;

  /// Names that, without a pack size, mean exactly one piece once a store
  /// brand of at most two words is stripped ("Jumbo Komkommer"). Compared
  /// with [normName].
  final List<String> bare;

  /// A second, wider pack range (same unit as [size]) tried only when no
  /// pack within [tol] exists at that store: the same product in another
  /// pack, e.g. 1 kg instead of 3 kg potatoes. The app shows such a match
  /// with a "Groter/Kleiner pak" warning and a price per kilo.
  final double altMin, altMax;

  /// Smallest acceptable pack when [size] is 0 (loose produce): keeps a
  /// single banana from passing as a bunch.
  final double minSize;

  /// For brand products: the normalised name (see [normName]) that must
  /// match exactly. Sold under the same name and size at every chain.
  final String? exact;
}

const _flavours = [
  'bio', 'lactosevrij', 'lactose', 'houdbaar', 'houdbare', 'mini', 'light', //
  'vanille', 'honing', 'aardbei', 'kokos', 'chocola', 'geit', 'baby', 'kind',
];

/// Hand-written rules for staples, whose names differ per chain.
const handRules = <Rule>[
  Rule(
    'melk',
    ['halfvolle', 'melk'],
    1000,
    not: [
      ..._flavours,
      'melkunie',
      'yoghurt',
      'kwark',
      'koffiemelk',
      'karne',
      'poeder',
      'drink',
      'x',
      'choco',
      'calcium',
    ],
  ),
  Rule('havermelk', ['oatly', 'barista'], 1000, not: ['x ']),
  Rule(
    'eieren',
    ['scharrel', 'eier'],
    10,
    tol: .25,
    not: [
      'advocaat',
      'bio',
      'gekookt',
      'salade',
      'kwartel',
      'koek',
      'banket',
      'cake',
    ],
  ),
  Rule(
    'yoghurt',
    ['griekse', 'yoghurt'],
    1000,
    not: [
      'vanille',
      'aardbei',
      'perzik',
      'honing',
      'kokos',
      '0%',
      '0,1%',
      '2%',
      'drink',
      'bio',
    ],
  ),
  Rule(
    'kaas',
    ['jong', 'belegen', 'plak'],
    400,
    tol: .4,
    not: ['bio', '30+', '35+', 'geit', 'komijn', 'light', 'extra'],
  ),
  Rule(
    'boter',
    ['roomboter'],
    250,
    any: ['ongezouten'],
    not: ['plantaardige', 'bio', 'halfvol'],
  ),
  Rule(
    'brood',
    ['volkoren', 'heel'],
    0,
    wordsInSize: true,
    not: ['bio', 'spelt', 'half'],
  ),
  Rule(
    'bananen',
    ['bananen'],
    0,
    minSize: 500,
    minPieces: 4,
    not: [
      'bio',
      'pudding',
      'brood',
      'mix',
      'smaak',
      'chips',
      'gedroogd',
      'bak',
      'mini',
      'kind',
      'later',
      'ready',
      'pancake',
      'knijp',
      'vries',
      'gesuikerd',
      'aardbei',
      '200 g',
    ],
  ),
  Rule('appels', ['elstar'], 1500, tol: .4, not: ['bio', 'sap', 'moes']),
  Rule(
    'tomaten',
    ['tros', 'toma'],
    500,
    altMin: 250,
    altMax: 1000,
    not: [
      'bio',
      'cocktail',
      'cherry',
      'snoep',
      'soep',
      'honing',
      'mini',
      'finest',
    ],
  ),
  Rule(
    'komkommer',
    ['komkommer'],
    1,
    tol: .01,
    bare: ['komkommer'],
    not: [
      'bio',
      'snack',
      'mini',
      'salade',
      'zuur',
      'schijf',
      'half',
      'water',
      'spa',
      'augurk',
      'drink',
      'tonic',
      'limonade',
    ],
  ),
  Rule(
    'paprika',
    ['paprika'],
    3,
    any: ['mix', 'rood geel groen', 'stoplicht', 'trio'],
    tol: .01,
    not: [
      'bio',
      'chips',
      'poeder',
      'puntpaprika',
      'snack',
      'gegrild',
      'saus',
      'spread',
    ],
  ),
  Rule(
    'spinazie',
    ['spinazie'],
    400,
    tol: .15,
    not: [
      'bio',
      'blad',
      'room',
      'creme',
      'crème',
      'gehakt',
      'hak ',
      'knorr',
      'pasta',
      'tortell',
      'lasagne',
      'penne',
      'kip',
    ],
  ),
  Rule(
    'aardappel',
    ['aardappel', 'kruimig'],
    3000,
    altMin: 1000,
    altMax: 5000,
    not: [
      'bio',
      'zoete',
      'puree',
      'iets',
      'stamppot',
      'rood',
      'gekookt',
      'geschild',
      'partjes',
      'schijf',
      'kriel',
    ],
  ),
  Rule(
    'ui',
    ['uien'],
    1000,
    tol: .01,
    not: [
      'bio',
      'rode',
      'gebakken',
      'zilver',
      'bos',
      'lente',
      'gesneden',
      'zoete',
      'ringen',
      'sjalot',
      'amsterdam',
      'witte',
    ],
  ),
  Rule(
    'kip',
    ['kipfilet'],
    475,
    tol: .2,
    not: [
      'bio',
      'gerookt',
      'plak',
      'gegrild',
      'reepjes',
      'haas',
      'gemarineerd',
      'beleg',
      'salade',
      'schnitzel',
      'kat',
      'hond',
      'saus',
      'spies',
      'gekruid',
      'dun',
      'wortel',
      'erwt',
      'iglo',
      'krokant',
      'ovenschotel',
      'meal',
      'spinazie',
      'gepaneerd',
      'chili',
      'provence',
    ],
  ),
  Rule(
    'gehakt',
    ['rundergehakt'],
    500,
    tol: .01,
    not: ['bio', 'mager', 'minder', 'half', 'gekruid', 'bal', 'burger'],
  ),
  Rule(
    'zalm',
    ['zalmfilet'],
    250,
    tol: .15,
    not: [
      'bio',
      'gerookt',
      'diepvries',
      'wilde',
      'kat',
      'hond',
      'gemarineerd',
      'salade',
      'moot',
      'pesto',
      'kruiden',
      'pasta',
      'plantaardig',
      'vivera',
      'limoen',
      'knoflook',
      'bbq',
      'minute',
    ],
  ),
  Rule(
    'tofu',
    ['tofu'],
    420,
    tol: .15,
    not: [
      'gerookt',
      'blokjes',
      'gemarineerd',
      'gyoza',
      'maaltijd',
      'teriyaki',
      'reepjes',
      'roerbak',
    ],
  ),
  Rule(
    'kikkererwten',
    ['kikkererwten'],
    400,
    tol: .15,
    not: [
      'bio',
      'curry',
      'chips',
      'pasta',
      'salade',
      'gedroogd',
      'meel',
      'geroosterd',
      'saus',
      'x',
      'pot',
      'snack',
      'burger',
    ],
  ),
  Rule('pasta', ['penne', 'volkoren'], 500, not: ['bio', 'glutenvrij']),
  Rule(
    'rijst',
    ['basmati'],
    1000,
    not: [
      'bio',
      'tilda',
      'zilvervlies',
      'meergranen',
      'builtjes',
      'kook',
      'x',
      'voorgekookt',
      'magnetron',
      'minuten',
    ],
  ),
  Rule(
    'passata',
    ['passata'],
    500,
    tol: .25,
    not: ['bio', 'basilicum', 'knoflook', 'x', 'kruiden', 'mutti'],
  ),
  Rule(
    'havermout',
    ['havermout'],
    500,
    not: [
      'bio',
      'brinta',
      'quaker',
      'glutenvrij',
      'pap',
      'koek',
      'reep',
      'drink',
      'x',
      'fijn',
      'banaan',
      'appel',
      'instant',
    ],
  ),
  Rule(
    'koffie',
    ['douwe egberts', 'aroma rood'],
    500,
    any: ['filterkoffie', 'snelfiltermaling'],
    not: [
      'bonen',
      'pads',
      'cups',
      'grove',
      'donker',
      'x',
      'cafeinevrij',
      'cafeïnevrij',
      'decaf',
      'dubbelpak',
    ],
  ),
  Rule(
    'pindakaas',
    ['calv', 'pindakaas'],
    650,
    tol: .1,
    not: ['stukjes', 'light', '100%', 'naturel', 'kids', 'grof', 'knijp', 'x'],
  ),
  Rule(
    'olijfolie',
    ['bertolli', 'olijfolie'],
    500,
    any: ['extra vierge', 'extra vergine', 'originale'],
    not: ['spray', 'robusto', 'fruttato', 'gentile', 'bio', 'mild', 'knijp'],
  ),
  Rule(
    'cola',
    ['coca', 'cola', 'zero'],
    1500,
    tol: .01,
    not: ['cherry', 'lime', 'vanilla', 'caffe', 'cafe', 'lemon'],
  ),
  Rule(
    'wcpapier',
    ['page'],
    16,
    any: ['toiletpapier', 'wc-papier', 'wc papier', 'voordeelpak'],
    tol: .01,
    not: ['vochtig'],
  ),
  Rule('wasmiddel', ['ariel', 'pods'], 15, tol: .01, not: ['vaatwas']),
  Rule(
    'vaatwas',
    ['finish'],
    40,
    any: ['tabs', 'tabletten', 'capsules'],
    tol: .25,
    not: ['machinereiniger', 'zout', 'spoelglans', 'verfrisser'],
  ),
];

/// Schap store id → dataset code.
final _mult = RegExp(
  r'(\d+)\s*x\s*(\d+(?:[.,]\d+)?)\s*(kg|kilo|gram|gr|g|liter|ltr|lt|l|ml|cl|stuks|stuk|st|rollen|tabs|pods)\b',
);
final _single = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(kg|kilo|gram|gr|g|liter|ltr|lt|l|ml|cl|stuks|stuk|st|rollen|rol|tabs|tabletten|pods|wasbeurten|capsules)\b',
);

double unitFactor(String u) => switch (u) {
  'kg' || 'kilo' || 'liter' || 'ltr' || 'lt' || 'l' => 1000,
  'cl' => 10,
  _ => 1,
};

/// Pack size in ml, g or pieces; null when the text names none.
double? packSize(String text) {
  final t = text.toLowerCase();
  final m = _mult.firstMatch(t);
  if (m != null) {
    return int.parse(m[1]!) *
        double.parse(m[2]!.replaceAll(',', '.')) *
        unitFactor(m[3]!);
  }
  if (t.contains('per stuk')) return 1;
  final s = _single.firstMatch(t);
  if (s == null) return null;
  return double.parse(s[1]!.replaceAll(',', '.')) * unitFactor(s[2]!);
}

/// Prices below this are placeholders in the sources (0.01), never shelf
/// prices.
const minPrice = .10;

/// [term] occurs in [name]; a term that starts with a digit must not be the
/// tail of a longer number, so '0%' does not hit '10% vet'.
bool has(String name, String term) {
  if (term.isEmpty || !RegExp(r'^\d').hasMatch(term)) {
    return name.contains(term);
  }
  var i = name.indexOf(term);
  while (i >= 0) {
    if (i == 0 || !RegExp(r'[\d.,]').hasMatch(name[i - 1])) return true;
    i = name.indexOf(term, i + 1);
  }
  return false;
}

final _pieces = RegExp(r'\b(stuks|stuk|st)\b|\d\s*st\b');
final _perPiece = RegExp(r'^\s*(per stuk|1 stuks?|per stuks)\s*$');

/// Whether a pack text counts pieces rather than weight or volume.
bool countsPieces(String text) => _pieces.hasMatch(text.toLowerCase());

/// Pack size of a product: from its size field, unless that only says
/// "per stuk" while the name names a real pack ("Toiletpapier 18 rollen").
double? sizeOf(String name, String sizeText) {
  final fromName = packSize(name);
  if (_perPiece.hasMatch(sizeText.toLowerCase()) && fromName != null) {
    return fromName;
  }
  return packSize(sizeText) ?? fromName;
}

bool _bareName(Rule r, String name) {
  final n = normName(name);
  for (final b in r.bare) {
    if (n == b) return true;
    if (n.endsWith(' $b') && n.split(' ').length <= b.split(' ').length + 2) {
      return true;
    }
  }
  return false;
}

Map<String, dynamic>? match(Rule r, List products) =>
    _match(r, products, alt: false) ??
    (r.altMax > 0 ? _match(r, products, alt: true) : null);

Map<String, dynamic>? _match(Rule r, List products, {required bool alt}) {
  Map<String, dynamic>? best;
  double bestGap = double.infinity;
  for (final raw in products) {
    final p = raw as Map<String, dynamic>;
    final name = (p['n'] as String).toLowerCase();
    if (r.exact != null && normName(p['n'] as String) != r.exact) continue;
    final words = r.wordsInSize
        ? '$name ${'${p['s'] ?? ''}'.toLowerCase()}'
        : name;
    if (!r.all.every((t) => has(words, t))) continue;
    if (r.any.isNotEmpty && !r.any.any((t) => has(words, t))) continue;
    if (r.not.any((t) => has(words, t))) continue;
    final price = (p['p'] as num?)?.toDouble();
    if (price == null || price < minPrice) continue;
    final sizeText = '${p['s'] ?? ''}';
    var size = sizeOf(name, sizeText);
    if (size == null && r.bare.isNotEmpty && _bareName(r, p['n'] as String)) {
      size = 1;
    }
    if (size != null && size > 0) {
      final pcs = countsPieces(sizeText.isEmpty ? name : sizeText);
      if (pcs && r.minPieces > 0 && size < r.minPieces) continue;
      if (!pcs && r.minSize > 0 && size < r.minSize) continue;
    }
    if (r.size > 0) {
      if (size == null) continue;
      if (alt) {
        if (size < r.altMin - 1e-9 || size > r.altMax + 1e-9) continue;
      } else if ((size - r.size).abs() > r.size * r.tol + 1e-9) {
        continue;
      }
    }
    // Primary: cheapest pack in range. Fallback: the pack closest to the
    // wanted size, then the cheapest, so a tiny pack never wins on price.
    final gap = alt ? (size! - r.size).abs() : 0.0;
    if (best == null ||
        gap < bestGap - 1e-9 ||
        ((gap - bestGap).abs() < 1e-9 && price < (best['p'] as num))) {
      best = {'p': price, 'n': p['n'], 's': p['s'] ?? '', 'l': p['l'] ?? ''};
      bestGap = gap;
    }
  }
  return best;
}

/// Every rule: the staples plus the brand catalogue.
final rules = <Rule>[
  ...handRules,
  for (final b in brandItems)
    Rule(b.id, const [], b.size, tol: .02, exact: b.key),
];

final _sizeText = RegExp(
  r'(?:(\d+)\s*x\s*)?(\d+(?:[.,]\d+)?)\s*(kg|kilo|gram|gr|g|liter|ltr|lt|l|ml|cl|stuks|stuk|st|rollen|rol|tabs|tabletten|pods|capsules|wasbeurten)\b',
);
final _notWord = RegExp(r"[^a-z0-9éèëïöüç' ]");

/// Lower case, pack size removed, punctuation to spaces. Must stay identical
/// to `norm` in tool/gen_brand_catalog.py.
String normName(String name) => name
    .toLowerCase()
    .replaceAll(_sizeText, ' ')
    .replaceAll(_notWord, ' ')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .join(' ');
