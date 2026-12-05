import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_financial_summary.dart';

void main() {
  for (final type in ['BUY', 'SELL', 'DIVIDEND', 'INTEREST', 'FEE']) {
    test(
      'financial $type summary keeps unit price gross charges and GBp unit distinct',
      () {
        final s = ActivityFinancialSummary.fromPayload({
          'type': type,
          'currency': 'GBp',
          'quantity': 1,
          'unitPrice': 99,
          'fee': 1,
          'tax': 5,
        })!;
        expect(s.currency, 'GBp');
        expect(s.amount, type == 'BUY' || type == 'FEE' ? '105' : '93');
      },
    );
  }
  test('financial fractional/tiny arithmetic is exact and unsupported types have no guessed formula', () {
    expect(
      ActivityFinancialSummary.fromPayload({
        'type': 'BUY',
        'currency': 'GBP',
        'quantity': '0.0000001',
        'unitPrice': '0.0000001',
        'fee': '0.000000000000001',
      })!.amount,
      '0.000000000000011',
    );
    expect(
      ActivityFinancialSummary.fromPayload({
        'type': 'LIABILITY',
        'currency': 'GBP',
        'quantity': 1,
        'unitPrice': 99,
        'fee': 1,
      }),
      isNull,
    );
  });
  test('custom transaction currency wins over instrument currency without rescaling', () {
    final summary = ActivityFinancialSummary.fromPayload({
      'type': 'BUY',
      'currency': 'GBP',
      'customCurrency': 'GBp',
      'quantity': 1,
      'unitPrice': 99,
      'fee': 1,
    })!;
    expect(summary.amount, '100');
    expect(summary.currency, 'GBp');
  });
}
