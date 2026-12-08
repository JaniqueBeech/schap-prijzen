# Supermarkets in the feed

Checked on 8 December 2026. A store is published only when at least 60% of
the 31 staples (melk, eieren, aardappelen, …) can be matched honestly; a
missing product is better than a wrong one.

| Store | In the feed | Source | Why |
|---|---|---|---|
| Albert Heijn | yes | Checkjebon + AH app catalogue | |
| Jumbo | yes | Checkjebon + product pages (photos) | |
| PLUS | yes | Checkjebon | |
| Dirk | yes (unchanged) | Checkjebon only | dirk.nl's terms forbid spidering and scraping ("spideren, scrapen"), so this job never fetches anything from dirk.nl, not even to check links. The prices come from the Checkjebon dataset (MIT). Risk: if Dirk objects to that dataset, Dirk will disappear from it. |
| Hoogvliet | yes | Checkjebon + redirect check (links) | hoogvliet.nl shows scripts a bot check; we do not try to get past it. Links are checked through the public 301 redirect of www.hoogvliet.com (see README). |
| DekaMarkt | yes (unchanged) | Checkjebon only | No product links in the dataset. |
| SPAR | yes (unchanged) | Checkjebon only | No product links in the dataset. |
| **ALDI** | **new** (19 of 31 staples) | aldi.nl category pages | Not in Checkjebon. aldi.nl lists products with price and pack size on public category pages; robots.txt allows `/producten/`, and the site rules (aldi.nl/informatie/huisregels.html) say nothing against reading them. One request every 1.5 s, about 60 pages a day, no search API. |
| Lidl | no | — | Lidl has no online assortment. Checkjebon's README lists Lidl as not included; the Lidl rows in its file come from boodschaapje.nl, which publishes no terms or source, and the rows hold placeholder prices (€0.01) and wrong pack sizes. Not trustworthy enough to show as shelf prices. With the wider matching Lidl would pass the 60% threshold, so it is excluded explicitly (`skipStores` in `tool/sync_prices.dart`). |
| Vomar | no | — | Checkjebon has only 887 Vomar products (6 of 31 staples). vomar.nl publishes no terms of use; its prices are only reachable through an undocumented API, which we do not use without permission. |
| Coop | no | — | coop.nl redirects to plus.nl: Coop stores have become PLUS, which is already in the feed. |
| Poiesz | no | — | Checkjebon has 1,736 products (8 of 31 staples): below the threshold. |
| Picnic | no (in the app) | — | Not in Checkjebon; the app reads Picnic prices from the user's own Picnic connection. |
