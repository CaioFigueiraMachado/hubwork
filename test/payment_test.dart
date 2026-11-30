import 'package:flutter_test/flutter_test.dart';
import 'package:hubwork/booking_flow.dart';

void main() {
  test('bandeiras do cartão', () {
    expect(cardBrand('4242424242424242'), 'Visa');
    expect(cardBrand('5555555555554444'), 'Mastercard');
    expect(cardBrand('2223003122003222'), 'Mastercard');
    expect(cardBrand('378282246310005'), 'Amex');
    expect(cardBrand('6362970000457013'), 'Elo');
    expect(cardBrand('9999'), isNull);
  });
  test('número do cartão e validade', () {
    expect(luhnValid('4242424242424242'), isTrue);
    expect(luhnValid('4242424242424241'), isFalse);
    final now = DateTime(2026, 11, 6);
    expect(expiryValid('11/26', now), isTrue);
    expect(expiryValid('10/26', now), isFalse);
    expect(expiryValid('13/27', now), isFalse);
    expect(expiryValid('1227', now), isFalse);
  });
  test('parcelas sem juros', () {
    expect(maxInstallments(1500), 1);
    expect(maxInstallments(10000), 5);
    expect(maxInstallments(90000), 6);
  });
}
