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

  test('the promotions page gives each product\'s photo', () {
    final data = [
      {'offers': 1},
      [2],
      {'offerId': 3, 'disclaimerEndDate': 4, 'articles': 5},
      7,
      '2026-12-15',
      [6, 12],
      {
        'productId': 8,
        'normalPrice': 9,
        'offerPrice': 10,
        'productInformation': 11,
      },
      0,
      112872,
      1.45,
      0.79,
      {'headerText': 13, 'packaging': 14, 'image': 15},
      {
        'productId': 16,
        'normalPrice': 9,
        'offerPrice': 10,
        'productInformation': 17,
      },
      'Hak Bonenmix',
      '380 g',
      'artikelen/462686_2026-12-13_03-05-50-471_9ad7a6fa.png',
      4465,
      {'headerText': 18, 'packaging': 14, 'image': 19},
      'Hak Kapucijners',
      'https://elsewhere.example/x.png',
    ];
    final html =
        '<script type="application/json" id="__NUXT_DATA__">'
        '${jsonEncode(data)}</script>';
    final photos = <String, String>{};
    final got = parseDetailresultOffers(html, '2026-12-14', photos: photos);
    expect(got['112872'], ('Voor 0,79', 0.79, '2026-12-15'));
    expect(photos['112872'], '462686_2026-12-13_03-05-50-471_9ad7a6fa.png');
    // Also under the name, for DekaMarkt's differing ids.
    expect(photos[sizedKey('Hak Bonenmix', '380 g')], photos['112872']);
    // Only a file on the shop's own image server counts.
    expect(got.containsKey('4465'), isTrue);
    expect(photos.containsKey('4465'), isFalse);
    expect(detailresultPhoto('artikelen/../x.png'), isNull);
    expect(detailresultPhoto(null), isNull);
  });

  test('PLUS promotions give each product\'s photo', () {
    const host = 'https://images.ctfassets.net/s0lodsnpsezb';
    final photos = <String, String>{};
    final single = plusOfferProducts(
      {
        'IsSingleProduct': true,
        'Product_SKU': '828703',
        'PriceOriginal_Product': '3.99',
        'NewPrice': '2.49',
        'EndDate': '2026-12-15',
        'DisplayInfo_Label': '',
        'ImageURL': '$host/828703_M/82fcae04/828703.png',
      },
      const [],
      photos: photos,
    );
    expect(single.containsKey('828703'), isTrue);
    expect(photos['828703'], '828703_M/82fcae04/828703.png');
    // In a group each product has its own; the group's picture is not used.
    final group = plusOfferProducts(
      {
        'IsSingleProduct': false,
        'Product_SKU': '828703',
        'NewPrice': '5.99',
        'EndDate': '2026-12-15',
        'DisplayInfo_Label': '2 VOOR 5.99',
        'ImageURL': '$host/4459_163_M/baf4/4459_163.png',
      },
      [
        {
          'PLP_Str': {
            'SKU': '141401',
            'ImageURL': '$host/141401_M/9f72/141401.png',
          },
          'Price_Original': '3.99',
        },
        {
          'PLP_Str': {
            'SKU': '141402',
            'ImageURL': 'https://elsewhere.example/a.png',
          },
          'Price_Original': '3.99',
        },
      ],
      photos: photos,
    );
    expect(group.keys, containsAll(['141401', '141402']));
    expect(photos['141401'], '141401_M/9f72/141401.png');
    expect(photos.containsKey('141402'), isFalse);
    expect(photos.length, 2);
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

  test('a fixed amount off', () {
    expect(unitPrice('5.00 korting', 22.49), 17.49);
    expect(unitPrice('€ 1 korting', 3.0), 2.0);
  });

  group('PLUS', () {
    Map offer(Map<String, Object> o) => {
      'IsFreeDeliveryOffer': false,
      'IsSingleProduct': false,
      'StartDate': '2026-12-02',
      'EndDate': '2026-12-08',
      'DisplayInfo_Label': '',
      'NewPrice': '0.0',
      ...o,
    };
    Map product(String sku, String price) => {
      'PLP_Str': {'SKU': sku},
      'Price_Original': price,
    };

    test('only the offers running today, without free delivery', () {
      final data = {
        'PromotionOfferList': {
          'List': [
            {
              'Category': {
                'Offers': {
                  'List': [
                    offer({'Slug': 'a'}),
                    offer({'Slug': 'b', 'IsFreeDeliveryOffer': true}),
                    offer({
                      'Slug': 'c',
                      'StartDate': '2026-12-09',
                      'EndDate': '2026-12-15',
                    }),
                  ],
                },
              },
            },
          ],
        },
      };
      expect(
        [for (final o in plusOffers(data, '2026-12-08')) o['Slug']],
        ['a'],
      );
      expect(
        [for (final o in plusOffers(data, '2026-12-09')) o['Slug']],
        ['c'],
      );
    });

    test('wording as the app shows it', () {
      expect(
        plusLabel(offer({'DisplayInfo_Label': '1+1 GRATIS'})),
        '1+1 gratis',
      );
      expect(
        plusLabel(offer({'DisplayInfo_Label': '25 % KORTING'})),
        '25% korting',
      );
      expect(
        plusLabel(offer({'DisplayInfo_Label': '2 VOOR 7.50'})),
        '2 voor 7,50',
      );
      expect(plusLabel(offer({'DisplayInfo_Label': '500 GRAM 0.99'})), '');
    });

    test('a group offer prices each product by its own shelf price', () {
      final got = plusOfferProducts(
        offer({'DisplayInfo_Label': '1+1 GRATIS', 'NewPrice': '2.79'}),
        [product('160743', '2.79'), product('346940', '2.99')],
      );
      expect(got['160743'], ('1+1 gratis', 1.4, '2026-12-08'));
      expect(got['346940'], ('1+1 gratis', 1.5, '2026-12-08'));
    });

    test('a new price without wording', () {
      final got = plusOfferProducts(offer({'NewPrice': '4.99'}), [
        product('1', '5.49'),
        product('2', '12.99'), // far below this one's price: not its deal
      ]);
      expect(got['1'], ('Voor 4,99', 4.99, '2026-12-08'));
      expect(got.containsKey('2'), isFalse);
    });

    test('a single product uses its own new price', () {
      final got = plusOfferProducts(
        offer({
          'IsSingleProduct': true,
          'Product_SKU': '850911',
          'DisplayInfo_Label': '5.00 KORTING',
          'NewPrice': '17.49',
          'PriceOriginal_Product': '22.49',
        }),
        const [],
      );
      expect(got['850911'], ('5,00 korting', 17.49, '2026-12-08'));
    });

    test('per-weight offers are left out', () {
      final got = plusOfferProducts(
        offer({
          'IsSingleProduct': true,
          'Product_SKU': '114122',
          'DisplayInfo_Label': '500 GRAM 0.99',
          'NewPrice': '0.99',
          'PriceOriginal_Product': '1.35',
        }),
        const [],
      );
      expect(got, isEmpty);
    });
  });
}
