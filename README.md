# Schap prijzen

Every morning a GitHub Action collects shelf prices for the Schap app and
publishes them on the `data` branch:

- `prices.json`: per supermarket, per product: price, name, pack size,
  product page, photo and (Albert Heijn, Jumbo, Hoogvliet, ALDI) the
  current promotion as `deal: {label, p, end}`.
- `price_history.json`: one price per store, product and day, 120 days.
- `catalog.json`: every product of AH, Jumbo, PLUS, Dirk, Hoogvliet,
  DekaMarkt and SPAR (~80,000), for search in the app. The same product at
  several chains is one entry: exact matches (brand, name and pack size), and
  store brands of the same product and size marked `"a": 1` (the app shows
  them as "vergelijkbaar"). Prices more than 2.2× apart are not grouped
  (usually a multipack without a count). Built by `tool/build_catalog.dart`.
  `deals` holds the promotions per offer (`"store:slug": [label, price per
  item, last day]`): Albert Heijn's whole Bonus, every Jumbo promotion
  page, the Dirk and DekaMarkt folders, and PLUS's offers with their
  products (the data calls of plus.nl's own promotions pages; Hoogvliet
  answers scripts with a bot check, so not Hoogvliet). Multi-buys ("2 voor
  3.50", "2 + 1 gratis", "2e halve prijs") are converted to a price per
  item; "volume voordeel" and per-weight offers are left out
  (`tool/deals.dart`).
- `images.json`: a photo per catalogue entry, `"store:slug": "a:…"`
  (`a:` AH, `j:` Jumbo, `s:` SPAR image host). `tool/build_images.dart`
  adds up to 6,000 a day: AH's product list first, then Jumbo and SPAR
  product pages, then the AH catalogue by exact name for products sold only
  at PLUS, Dirk, Hoogvliet or DekaMarkt. Misses are retried after 30 days.

The app reads them with
`--dart-define=PRICES_BASE=https://raw.githubusercontent.com/<owner>/<repo>/data`.

Sources: the open Checkjebon dataset (MIT), the Albert Heijn app's product
search, ALDI's public category pages, and the product pages of jumbo.com and
hoogvliet.nl (shelf price, photo, promotion). None of the supermarkets offers
this officially; it can break or be blocked. Which stores are in the feed and
why the others are not: [STORES.md](STORES.md).

Promotions are only published when the store states a price for buying one
item, valid today, in the shop: `p` stays the regular shelf price and
`deal.p` is the promotion price. Multi-buys ("2 voor 3,49", "1+1 gratis"),
per-weight prices, mix-and-match and online-only offers are skipped. The
rules are in `tool/promotions.dart`. PLUS is not covered yet: plus.nl renders
its products in the browser, so the page HTML has no prices.

Run it yourself:

```bash
dart pub get
dart run tool/sync_prices.dart          # full run, about 20 minutes
dart test                               # matching and link rules
dart run tool/validate_feed.dart assets # format of both files
dart run tool/validate_feed.dart assets --links --json=links.json
```

## Being a polite visitor

All requests go one at a time per site with a pause (1.5 s for web pages,
1 s for the Hoogvliet redirect, 0.4 s for the AH catalogue), with an ordinary
browser User-Agent and no personal details, cookies, accounts or logins. A
bot check is never bypassed: the page counts as "unknown" and the job moves
on.

## Matching

`lib/data/match_rules.dart` holds one rule per staple. A product matches only
when its name and pack size fit; no match is better than a wrong one. Besides
the pack size range a rule can allow:

- `bare`: an unsized product whose name, without a store brand, is exactly
  the staple ("Jumbo Komkommer") counts as one piece;
- `minPieces`: packs counted in pieces (5 bananas) next to `minSize` in grams;
- `altMin`/`altMax`: the same product in another pack (1 kg instead of 3 kg
  potatoes), only when the store has nothing in the normal range. The app
  then shows "Groter/Kleiner pak" and the price per kilo.

Prices under €0.10 are placeholders in the sources and are skipped.

## Hoogvliet links

The dataset has the old hoogvliet.com slugs, some with HTML entities spelled
out (`ben-amp-jerry-apos-s-…`). www.hoogvliet.com answers each
`/product/<slug>` with a 301: a slug it knows goes to
`hoogvliet.nl/product/<slug>-<9-digit article number>`, an unknown one only
changes host and ends on a 404. For every link the job tries the slug as
given, then with entities decoded, then built from the name, and stores the
first article-number URL. A slug that is still unknown after a second try
20 seconds later becomes `https://www.hoogvliet.com/search/<name>`. When
Hoogvliet does not answer, the link is left as it was.

Note: the slugs *with* entities are usually the ones Hoogvliet knows;
decoding them blindly would break working links, which is why the original
is tried first.
