import 'package:schap/data/match_rules.dart';
import 'package:test/test.dart';

import '../tool/hoogvliet.dart';

Rule rule(String id) => handRules.firstWhere((r) => r.id == id);
Map<String, dynamic> p(String n, num price, [String s = '']) => {
  'n': n,
  'p': price,
  's': s,
  'l': n.toLowerCase().replaceAll(' ', '-'),
};

void main() {
  group('term matching', () {
    test("'0%' does not hit '10% vet'", () {
      expect(has('yoghurt griekse stijl 10% vet', '0%'), isFalse);
      expect(has('yoghurt griekse stijl 0% vet', '0%'), isTrue);
      expect(has('yoghurt 0,1% vet', '0,1%'), isTrue);
      expect(has('yoghurt 10,1% vet', '0,1%'), isFalse);
    });
  });

  group('staples', () {
    test('full-fat Greek yoghurt matches, 0% does not', () {
      final m = match(rule('yoghurt'), [
        p('Jumbo Yoghurt Griekse Stijl 0% Vet 1 kg', 1.49, '1 kg'),
        p('Jumbo Yoghurt Griekse Stijl Naturel 10% Vet 1KG', 1.55, '1000 g'),
      ]);
      expect(m?['n'], contains('10%'));
    });

    test('an unsized "Jumbo Komkommer" is one cucumber', () {
      final r = rule('komkommer');
      expect(match(r, [p('Jumbo Komkommer', .79)])?['p'], .79);
      expect(match(r, [p('Komkommer', .67)])?['p'], .67);
      // Other unsized cucumber products stay out.
      expect(match(r, [p('Veldkomkommers', 1.49)]), isNull);
      expect(match(r, [p('Jumbo Komkommer en Snacktomaatjes', 3.29)]), isNull);
      expect(match(r, [p('Komkommerblokjes', 1.99)]), isNull);
    });

    test('bananas counted in pieces need at least 4', () {
      final r = rule('bananen');
      expect(match(r, [p('Jumbo Dole Bananen 5 Stuks', 1.69)]), isNotNull);
      expect(match(r, [p('Bananen 2 stuks', .69)]), isNull);
      expect(match(r, [p('Haver bananenbrood mix', 1.99)]), isNull);
    });

    test('potatoes: other pack only when no 3 kg bag exists', () {
      final r = rule('aardappel');
      final oneKg = p('AH Kruimige aardappelen', 1.65, '1 kg');
      final m1 = match(r, [
        oneKg,
        p('AH Iets kruimige aardappel', 3.99, '3 kg'),
      ]);
      expect(m1?['n'], 'AH Kruimige aardappelen');
      final m2 = match(r, [oneKg, p('Kruimige aardappelen', 3.49, '3 kg')]);
      expect(m2?['s'], '3 kg');
      // Prepared potatoes are never a bag of potatoes.
      expect(
        match(r, [p('Gekookte aardappelen kruimig', .89, '500 g')]),
        isNull,
      );
      // The fallback prefers the pack closest to 3 kg, not the cheapest.
      final m3 = match(r, [
        p('Aardappelen kruimig', 1.25, '1 kg'),
        p('Aardappelen kruimig', 3.79, '4 kg'),
      ]);
      expect(m3?['s'], '4 kg');
    });

    test('egg biscuits are not eggs', () {
      final m = match(rule('eieren'), [
        p(
          'Heerlijck Banket Scharreleierkoeken',
          1.45,
          'Inhoud: 12 stuks, 360 g',
        ),
        p('Scharreleieren', 3.29, '12 stuks'),
      ]);
      expect(m?['n'], 'Scharreleieren');
    });

    test('bread: "heel" may stand in the size field, "half" never', () {
      final r = rule('brood');
      expect(match(r, [p('Fijn volkoren', .93, 'Heel')])?['p'], .93);
      expect(match(r, [p('Fijn volkoren', .69, 'Half')]), isNull);
      expect(match(r, [p('Volkoren heel', .99, 'Half')]), isNull);
    });

    test('placeholder prices are ignored', () {
      expect(match(rule('komkommer'), [p('Komkommer', .01)]), isNull);
    });

    test('"per stuk" does not hide a pack size in the name', () {
      expect(sizeOf('page toiletpapier 18 rollen', 'Per stuk'), 18);
      expect(sizeOf('komkommer', 'Per stuk'), 1);
    });
  });

  group('hoogvliet links', () {
    test('entities are decoded', () {
      expect(
        decodeSlug('ben-amp-jerry-apos-s-chunky-monkey'),
        'ben-jerry-s-chunky-monkey',
      );
      expect(decodeSlug("lay&apos;s-naturel"), 'lay-s-naturel');
      expect(decodeSlug('lay%26apos%3Bs-naturel'), 'lay-s-naturel');
      expect(decodeSlug('champignons-amp'), 'champignons');
      expect(decodeSlug('hak-witte-bonen'), 'hak-witte-bonen');
      // "amp" inside a word is left alone.
      expect(decodeSlug('campina-halfvolle-melk'), 'campina-halfvolle-melk');
    });

    test('names lose their entities too', () {
      expect(decodeEntities('Lay&apos;s Naturel'), "Lay's Naturel");
      expect(decodeEntities('Ben &amp; Jerry&#39;s'), "Ben & Jerry's");
    });

    test('candidates try the original slug first', () {
      final c = candidates(
        "ben-amp-jerry-apos-s-chunky-monkey",
        "Ben & Jerry's Chunky monkey",
      );
      expect(c.first, 'ben-amp-jerry-apos-s-chunky-monkey');
      expect(c, contains('ben-jerry-s-chunky-monkey'));
    });

    test('search URL', () {
      expect(
        searchUrl("Ben &amp; Jerry&apos;s Chunky monkey"),
        "https://www.hoogvliet.com/search/ben%20jerry's%20chunky%20monkey",
      );
    });
  });
}
