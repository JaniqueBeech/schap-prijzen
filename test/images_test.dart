import 'package:test/test.dart';

import '../tool/build_images.dart';

void main() {
  test('photos from promotion pages replace older ones', () {
    final img = {'dirk:1': 'd:old.png', 'ah:2': 'a:keep'};
    final n = mergeDealPhotos(img, {
      'img': {
        'dirk:1': 'd:new.png',
        'dekamarkt:3': 'k:three.png',
        'plus:6': 'p:349259_M/ac5f/349259.png',
        'plus:7': 'p:../x.png',
        'plus:4': 'https://elsewhere.example/x.png',
        'dirk:5': 'a:not-theirs',
      },
    });
    expect(n, 3);
    expect(img, {
      'dirk:1': 'd:new.png',
      'ah:2': 'a:keep',
      'dekamarkt:3': 'k:three.png',
      'plus:6': 'p:349259_M/ac5f/349259.png',
    });
  });

  test('photos of products on offer are looked up first', () {
    final everywhere = [
      ('ah', 'a1', 'Melk'),
      ('jumbo', 'j1', 'Melk'),
      ('plus', 'p1', 'Melk'),
    ];
    final jumboDeal = [('jumbo', 'j2', 'Chips')];
    final plain = [('jumbo', 'j3', 'Zout'), ('ah', 'a3', 'Zout')];
    final todo = [plain, everywhere, jumboDeal]
      ..sort(lookupOrder({'jumbo:j2'}));
    expect(todo, [jumboDeal, everywhere, plain]);
    // Without promotions: the most chains first, as before.
    final none = [plain, jumboDeal, everywhere]..sort(lookupOrder(const {}));
    expect(none.first, everywhere);
    expect(none.last, jumboDeal);
  });
}
