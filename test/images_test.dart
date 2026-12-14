import 'package:test/test.dart';

import '../tool/build_images.dart';

void main() {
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
