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
}
