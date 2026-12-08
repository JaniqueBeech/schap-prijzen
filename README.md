# Schap prijzen

Every morning a GitHub Action collects shelf prices for the Schap app and
publishes them on the `data` branch:

- `prices.json`: per supermarket, per product: price, name, pack size,
  product page, photo and (Albert Heijn) the current promotion.
- `price_history.json`: one price per store, product and day, 120 days.
- `catalog.json`: every product of AH, Jumbo, PLUS, Dirk, Hoogvliet,
  DekaMarkt and SPAR (~80,000), for search in the app. The same product at
  several chains is one entry: exact matches (brand, name and pack size), and
  store brands of the same product and size marked `"a": 1` (the app shows
  them as "vergelijkbaar"). Prices more than 2.2× apart are not grouped
  (usually a multipack without a count). Built by `tool/build_catalog.dart`.
  `deals` holds the promotions per offer (`"store:slug": [label, price per
  item, last day]`), now Albert Heijn's whole Bonus. Multi-buys ("2 voor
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
search, and product pages of jumbo.com and hoogvliet.com for photos. None of
the supermarkets offers this officially; it can break or be blocked.

Run it yourself: `dart pub get && dart run tool/sync_prices.dart`.
