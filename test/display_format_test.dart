import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/display_format.dart';

void main() {
  test('decimal rounding is presentation only, exact reviews and subunits retain units', () {
    final f = DisplayFormat(const Locale('en', 'US'));
    expect(f.money('999.995', 'EUR'), '1,000.00 EUR');
    expect(f.money('-1.235', 'EUR'), '-1.24 EUR');
    expect(f.money('1.23456', 'KWD'), '1.235 KWD');
    expect(f.money('1.2', 'CLF'), '1.2000 CLF');
    expect(
      f.money('12345678901234567890.12', 'EUR'),
      '12,345,678,901,234,567,890.12 EUR',
    );
    expect(f.price(1e-20, 'GBp'), '0.00000000000000000001 GBp');
    expect(f.money('99', 'GBp'), '99.00 GBp');
    expect(f.money('99', 'GBP'), '99.00 GBP');
  });

  test('device locale resolution preserves region and preferred supported language', () {
    expect(
      DisplayFormat.resolveLocale(
        const [Locale('en', 'GB')],
        const [Locale('en')],
      ),
      const Locale('en', 'GB'),
    );
    expect(
      DisplayFormat.resolveLocale(
        const [Locale('xx'), Locale('it', 'IT')],
        const [Locale('en')],
      ),
      const Locale('it', 'IT'),
    );
    expect(
      DisplayFormat.resolveLocale(const [Locale('xx')], const [Locale('en')]),
      const Locale('en', 'US'),
    );
  });

  for (final region in ['it_IT', 'en_GB', 'en_US', 'de_DE']) {
    final parts = region.split('_');
    final f = DisplayFormat(Locale(parts[0], parts[1]));
    test('$region civil dates retain the accounting day', () {
      final expected = switch (region) {
        'en_US' => '12/2/2026',
        'de_DE' => '02.12.2026',
        _ => '02/12/2026',
      };
      expect(f.date('2026-12-02T23:59:00-11:00'), expected);
      expect(f.date(DateTime.utc(2026, 12, 2)), expected);
      expect(f.date('2026-02-31'), '—');
    });
    test('$region quantities retain significant digits', () {
      final comma = region == 'it_IT' || region == 'de_DE';
      expect(f.quantity('3.2000'), comma ? '3,2' : '3.2');
      expect(f.quantity('1.0000'), '1');
      expect(
        f.quantity('0.000000123456789'),
        comma ? '0,000000123456789' : '0.000000123456789',
      );
      expect(
        f.quantity('12345678901234567890'),
        comma ? '12.345.678.901.234.567.890' : '12,345,678,901,234,567,890',
      );
    });
    test('$region currency precision and small prices', () {
      final comma = region == 'it_IT' || region == 'de_DE';
      expect(f.money('275.7', 'EUR'), comma ? '275,70 EUR' : '275.70 EUR');
      expect(f.money('-1', 'USD'), comma ? '-1,00 USD' : '-1.00 USD');
      expect(f.money('0', 'EUR'), comma ? '0,00 EUR' : '0.00 EUR');
      expect(f.money('123', 'JPY'), '123 JPY');
      expect(f.money('1.2', 'KWD'), comma ? '1,200 KWD' : '1.200 KWD');
      expect(
        f.price('0.000000013', 'EUR'),
        comma ? '0,000000013 EUR' : '0.000000013 EUR',
      );
      expect(f.money('0.00001', 'EUR'), comma ? '0,00001 EUR' : '0.00001 EUR');
      expect(
        f.money('1.125', 'EUR', detailed: true),
        comma ? '1,125 EUR' : '1.125 EUR',
      );
      expect(f.money(null, 'EUR'), '—');
      expect(f.price('99', 'GBp').endsWith(' GBp'), isTrue);
    });
  }
}
