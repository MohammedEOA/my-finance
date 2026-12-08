import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/mishwar/models.dart';

void main() {
  test('a specialist takes their category price unless the service is an exception', () {
    final sp = Specialist(id: 'a', male: false, later: true, prices: {'m': 100, 'h': 80}, own: {'h'});
    expect(sp.category, 'rf');
    expect(specCategories[sp.category], 'مختصة على الراتب');
    const cat = {'m': 150, 'h': 120, 'x': 90};
    expect(sp.priceOf('m', cat), 150); // category
    expect(sp.priceOf('h', cat), 80); // exception
    expect(sp.priceOf('x', cat), isNull); // not given
    expect(sp.priceOf('m', const {}), 100); // no category price yet
    expect(sp.amountFor(['m', 'h'], cat), 230);
    final back = Specialist.fromJson(sp.toJson());
    expect(back.own, {'h'});
    expect(Specialist(id: 'b', male: true).category, 'fm');
  });
}
