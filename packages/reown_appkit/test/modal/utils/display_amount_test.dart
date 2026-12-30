import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:reown_appkit/modal/utils/display_amount.dart';

void main() {
  group('fiat', () {
    for (final (value, expected) in [
      (30.384, r'$30.38'),
      (27.98, r'$27.98'),
      (0.716, r'$0.72'),
      (30384.0, r'$30,384.00'),
      (1234567.891, r'$1,234,567.89'),
      (999.0, r'$999.00'),
      (1000.0, r'$1,000.00'),
      (0.0, r'$0.00'),
      (0.01, r'$0.01'),
      (0.0099, r'<$0.01'),
      (1e-18, r'<$0.01'),
      (1e21, r'$1,000,000,000,000,000,000,000.00'),
      (null, r'$_.__'),
      (double.nan, r'$_.__'),
      (double.infinity, r'$_.__'),
    ]) {
      test('$value is $expected', () {
        expect(DisplayAmount.fiat(value), expected);
      });
    }
  });

  group('tokenBalance', () {
    for (final (value, expected) in [
      ('27.984251', '27.98'),
      ('1.189999', '1.18'),
      ('0.716', '0.716'),
      ('0.71609', '0.716'),
      ('0.000280591234567890', '0.0002805'),
      ('30384.000000', '30,384'),
      ('30384.5', '30,384.5'),
      ('1.009', '1'),
      ('0.99999', '0.9999'),
      ('100', '100'),
      ('1.10', '1.1'),
      // Very small
      ('0.000000000000000001', '0.000000000000000001'),
      ('1e-18', '0.000000000000000001'),
      ('2.80591e-4', '0.0002805'),
      // Very large, beyond the precision of a double
      ('123456789012345678901234.567', '123,456,789,012,345,678,901,234.56'),
      ('1.5e+21', '1,500,000,000,000,000,000,000'),
      // Zero, empty and invalid
      ('0', '0'),
      ('0.0', '0'),
      ('0.000000', '0'),
      ('', '0'),
      ('.', '0'),
      ('abc', '0'),
      ('1e999999999', '0'),
      (null, '0'),
    ]) {
      test('$value is $expected', () {
        expect(DisplayAmount.tokenBalance(value), expected);
      });
    }
  });

  group('exact', () {
    for (final (value, expected) in [
      ('0.01000000', '0.01'),
      ('1.999999', '1.999999'),
      ('0.123456789012345678', '0.123456789012345678'),
      ('30384.123456', '30,384.123456'),
      ('5', '5'),
      ('5.', '5'),
      ('.5', '0.5'),
      ('007.10', '7.1'),
      ('1e-7', '0.0000001'),
      ('0', '0'),
      ('', '0'),
      (null, '0'),
    ]) {
      test('$value is $expected', () {
        expect(DisplayAmount.exact(value), expected);
      });
    }

    test('leaves out the digits after the decimals of the token', () {
      expect(DisplayAmount.exact('1.23456789', decimals: 6), '1.234567');
      expect(DisplayAmount.exact('1.2', decimals: 6), '1.2');
      expect(DisplayAmount.exact('5.9', decimals: 0), '5');
    });
  });

  test('does not depend on the locale', () {
    final locale = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = locale);
    Intl.defaultLocale = 'es_AR';
    expect(DisplayAmount.fiat(30384), r'$30,384.00');
    expect(DisplayAmount.tokenBalance('30384.5'), '30,384.5');
    expect(DisplayAmount.exact('30384.5'), '30,384.5');
  });
}
