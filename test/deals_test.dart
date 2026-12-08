import 'dart:convert';

import 'package:test/test.dart';

import '../tool/deals.dart';

void main() {
  test('price per item for the usual promotions', () {
    expect(unitPrice('2 voor 3.50', 2.19), 1.75);
    expect(unitPrice('2 + 2 gratis', 3.0), 1.5);
    expect(unitPrice('2 + 1 gratis', 2.4), 1.6);
    expect(unitPrice('2e Halve Prijs', 2.0), 1.5);
    expect(unitPrice('25% korting', 4.0), 3.0);
    expect(unitPrice('1 euro korting', 3.49), 2.49);
    expect(unitPrice('VOOR 1.69', 2.25), 1.69);
    expect(unitPrice('2 stapelen voor 4.49', 2.99), 2.25);
    expect(unitPrice('3 voor 2,75', 1.19), .92);
  });

  test('the shop\'s own sale price wins', () {
    expect(unitPrice('whatever', 2.0, now: 1.49), 1.49);
  });

  test('no made-up discounts', () {
    expect(unitPrice('10% volume voordeel', 4.0), isNull);
    expect(unitPrice('100 GRAM VOOR 1.69', 3.0), isNull);
    expect(unitPrice('Bonus', 2.0), isNull);
    expect(unitPrice('2 voor 5.00', 2.29), isNull); // dearer than one
  });

  test('Dirk and DekaMarkt offers from the Nuxt payload', () {
    // Devalue payload: numbers in objects point at other array slots.
    const data = [
      [1, 9], // root
      {
        'offerId': 2,
        'disclaimerStartDate': 3,
        'disclaimerEndDate': 4,
        'articles': 5,
      },
      77, '2026-12-02', '2026-12-08', [6],
      {'productId': 7, 'normalPrice': 8, 'offerPrice': 15},
      113449, 1.35,
      {'offerId': 10, 'startDate': 3, 'endDate': 11, 'products': 12},
      78, '2026-12-14', [13, 16],
      {'productId': 14, 'normalPrice': 8, 'offerPrice': 17, 'productOffer': 18},
      4429, 0.99, // 15: Dirk's offer price
      {'productId': 20, 'normalPrice': 8, 'offerPrice': 17, 'productOffer': 18},
      0, // 17: no own price
      {'textPriceSign': 19},
      '500 gram 2,49', 5555,
    ];
    final html =
        '<script type="application/json" id="__NUXT_DATA__">'
        '${jsonEncode(data)}</script>';
    final got = parseDetailresultOffers(html, '2026-12-05');
    expect(got['113449'], ('Voor 0,99', 0.99, '2026-12-08'));
    // A per-weight sign without a price of its own is not a deal.
    expect(got.containsKey('4429'), isFalse);
    expect(got.containsKey('5555'), isFalse);
    // After the last day nothing is on offer.
    expect(parseDetailresultOffers(html, '2026-12-15'), isEmpty);
  });

  test('promotions found by name need the same pack size', () {
    expect(
      sizedKey('Autodrop Cadillacs bosvruchtrode', '500 g'),
      sizedKey('Autodrop Bosvruchtrode Cadillacs', '500 gram'),
    );
    expect(
      sizedKey('Fanta Orange', '1,5 liter'),
      isNot(sizedKey('Fanta Orange', '500 ml')),
    );
  });
}
