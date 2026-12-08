import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/mishwar/ui/trip_screen.dart';

void main() {
  test('a place shared from Google Maps goes to the location, an order to the message', () {
    const maps = 'مطعم البيك فرع الروضة\nشارع الأمير سلطان، حي الروضة، جدة 23434\nhttps://maps.app.goo.gl/AbC123xyz';
    expect(placeOnly(maps), isTrue);
    expect(placeOnly('دبوس مثبت https://maps.app.goo.gl/AbC123xyz'), isTrue);
    const order = 'السلام عليكم\nمساج ساعة ونصف\nالموعد 9:30\nالسعر 450\nالحي الروضة\nhttps://maps.app.goo.gl/AbC123xyz';
    expect(placeOnly(order), isFalse);
    expect(placeOnly('مساج ساعة الساعة 9 مساء بسعر 400 في حي الروضة قريب من الدوار'), isFalse);
    OrderDraft.message.clear();
    OrderDraft.location.clear();
    OrderDraft.fill(maps);
    expect(OrderDraft.location.text, 'https://maps.app.goo.gl/AbC123xyz');
    expect(OrderDraft.message.text, '');
  });
}
