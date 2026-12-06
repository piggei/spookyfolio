import 'package:flutter_test/flutter_test.dart';

import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_targets_calculator.dart';

const targets = <String, double>{'EQUITY': 0.6, 'FIXED_INCOME': 0.4};

Map<String, dynamic> details({
  double equity = 0,
  double bonds = 0,
  double cash = 0,
}) => <String, dynamic>{
  'holdings': <Map<String, dynamic>>[
    if (equity != 0)
      <String, dynamic>{
        'assetProfile': <String, dynamic>{
          'symbol': 'STOCK',
          'assetClass': 'EQUITY',
        },
        'valueInBaseCurrency': equity,
        'quantity': equity,
      },
    if (bonds != 0)
      <String, dynamic>{
        'assetProfile': <String, dynamic>{
          'symbol': 'BOND',
          'assetClass': 'FIXED_INCOME',
        },
        'valueInBaseCurrency': bonds,
        'quantity': bonds,
      },
  ],
  'accounts': <String, dynamic>{
    'example': <String, dynamic>{
      'balance': cash,
      'currency': 'EUR',
      'valueInBaseCurrency': equity + bonds + cash,
    },
  },
  'summary': <String, dynamic>{
    'accountCashInBaseCurrency': cash,
    'filteredValueInBaseCurrency': equity + bonds,
    'liabilitiesInBaseCurrency': 0,
  },
};

Map<String, dynamic> account(Map<String, dynamic> data) =>
    data['accounts']['example'] as Map<String, dynamic>;

Map<String, dynamic> summary(Map<String, dynamic> data) =>
    data['summary'] as Map<String, dynamic>;

void includeCash(
  Map<String, dynamic> data,
  double cash, {
  String currency = 'EUR',
}) {
  (data['holdings'] as List).add({
    'assetProfile': {
      'symbol': currency,
      'currency': currency,
      'assetClass': 'LIQUIDITY',
      'assetSubClass': 'CASH',
    },
    'quantity': cash,
    'valueInBaseCurrency': cash,
  });

  summary(data)['filteredValueInBaseCurrency'] =
      (summary(data)['filteredValueInBaseCurrency'] as num) + cash;
}

TargetAllocationResult calculate(
  Map<String, dynamic> data, {
  double tolerance = 0.05,
}) => calculatePortfolioTargets(
  details: PortfolioSnapshot.fromJson(data),
  targets: targets,
  tolerance: tolerance,
);

void main() {
  test('missing holding quantity is unavailable', () {
    final data = details(equity: 100);
    data['holdings'][0].remove('quantity');

    final result = calculate(data);

    expect(result.status, TargetAllocationStatus.unavailable);
    expect(result.rows, isEmpty);
  });

  test('null holding quantity is unavailable', () {
    final data = details(equity: 100);
    data['holdings'][0]['quantity'] = null;

    final result = calculate(data);

    expect(result.status, TargetAllocationStatus.unavailable);
    expect(result.rows, isEmpty);
  });

  test('explicit zero quantity remains valid', () {
    final data = details(equity: 100);
    data['holdings'][0]['quantity'] = 0;

    expect(calculate(data).status, TargetAllocationStatus.ready);
  });

  group('additional NG parity regressions', () {
    for (final invalid in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      test('rejects nonfinite cash projection $invalid', () {
        final data = details(equity: 100);
        account(data)['cashValueInBaseCurrency'] = invalid;

        expect(() => PortfolioSnapshot.fromJson(data), throwsFormatException);
      });

      test('rejects nonfinite independent cash $invalid', () {
        final data = details(cash: 100);
        summary(data)['accountCashInBaseCurrency'] = invalid;

        expect(() => PortfolioSnapshot.fromJson(data), throwsFormatException);
      });
    }

    test('null independent cash is unavailable', () {
      final data = details(cash: 100);
      summary(data)['accountCashInBaseCurrency'] = null;

      expect(calculate(data).status, TargetAllocationStatus.unavailable);
    });

    test('missing summary is unavailable', () {
      final data = details(equity: 100);
      data.remove('summary');

      expect(calculate(data).status, TargetAllocationStatus.unavailable);
    });

    test('missing snapshot total is unavailable', () {
      final data = details(equity: 100);
      summary(data).remove('filteredValueInBaseCurrency');

      expect(calculate(data).status, TargetAllocationStatus.unavailable);
    });

    test('redacted account value is unavailable', () {
      final data = details(cash: 100);
      account(data).remove('valueInBaseCurrency');

      expect(calculate(data).status, TargetAllocationStatus.unavailable);
    });

    test('negative account residual is inconsistent', () {
      final data = details(equity: 100);
      account(data)['valueInBaseCurrency'] = 50;

      expect(calculate(data).status, TargetAllocationStatus.inconsistent);
    });

    for (final cash in [-100.0, -1e-10]) {
      test('negative native cash $cash is unsupported', () {
        final result = calculate(details(equity: 200, cash: cash));

        expect(result.status, TargetAllocationStatus.unsupported);
        expect(result.rows, isEmpty);
      });
    }

    test('another account cannot hide a negative balance', () {
      final data = details(equity: 200, cash: 100);

      account(data)['balance'] = -10;
      account(data)['valueInBaseCurrency'] = 190;

      data['accounts']['other'] = <String, dynamic>{
        'balance': 110,
        'valueInBaseCurrency': 110,
      };

      expect(calculate(data).status, TargetAllocationStatus.unsupported);
    });

    test('negative holding value is unsupported', () {
      final result = calculate(details(equity: -100, cash: 200));

      expect(result.status, TargetAllocationStatus.unsupported);
      expect(result.rows, isEmpty);
    });

    test('negative independent cash is unsupported', () {
      final data = details(equity: 100);
      summary(data)['accountCashInBaseCurrency'] = -1;

      expect(calculate(data).status, TargetAllocationStatus.unsupported);
    });

    test('securities without assigned account reconcile', () {
      final data = details(equity: 600, bonds: 400);

      data['accounts'] = <String, dynamic>{
        'UNKNOWN': <String, dynamic>{'balance': 0, 'valueInBaseCurrency': 1000},
      };

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.ready);
      expect(result.accountCashValue, 0);
      expect(result.unclassifiedValue, 0);
      expect(result.totalDrift, 0);
    });

    test('uses converted cash rather than native balances', () {
      final data = details(equity: 600, bonds: 300, cash: 100);

      data['accounts'] = <String, dynamic>{
        'euro': <String, dynamic>{
          'balance': 20,
          'currency': 'EUR',
          'valueInBaseCurrency': 620,
        },
        'dollar': <String, dynamic>{
          'balance': 100,
          'currency': 'USD',
          'valueInBaseCurrency': 380,
        },
      };

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.ready);
      expect(result.accountCashValue, 100);
      expect(result.totalValue, 1000);
    });

    test('emergency fund does not reduce included cash', () {
      final data = details(cash: 100);

      summary(data)['cash'] = 40;
      summary(data)['emergencyFund'] = {'cash': 60};

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.ready);
      expect(result.accountCashValue, 100);
      expect(result.totalValue, 100);
    });

    for (final synthetic in [false, true]) {
      test('summary cancellation with synthetic cash $synthetic', () {
        final data = details(cash: 0.01);

        summary(data)['cash'] = -9999.99;
        summary(data)['emergencyFund'] = {'cash': 10000};

        if (synthetic) includeCash(data, 0.01);

        final result = calculate(data);

        expect(result.status, TargetAllocationStatus.ready);
        expect(result.accountCashValue, 0.01);
        expect(result.totalValue, 0.01);
      });
    }

    for (final difference in [0.0, 1.0]) {
      test('independent FX cash difference $difference', () {
        final data = details(equity: 600, cash: 100);

        data['accounts'] = <String, dynamic>{
          'euro': <String, dynamic>{
            'balance': 20,
            'currency': 'EUR',
            'valueInBaseCurrency': 640,
          },
          'dollar': <String, dynamic>{
            'balance': 60,
            'currency': 'USD',
            'valueInBaseCurrency': 60,
          },
        };

        includeCash(data, 40 + difference);
        includeCash(data, 60, currency: 'USD');

        expect(
          calculate(data).status,
          difference == 0
              ? TargetAllocationStatus.ready
              : TargetAllocationStatus.inconsistent,
        );
      });
    }

    for (final index in [0, 1]) {
      test('duplicated holding at index $index is rejected', () {
        final data = details(equity: 100, cash: 50);

        includeCash(data, 50);

        final holdings = data['holdings'] as List<Map<String, dynamic>>;

        holdings.add(Map<String, dynamic>.of(holdings[index]));

        expect(calculate(data).status, TargetAllocationStatus.inconsistent);
      });
    }

    test('cash instrument coexists with synthetic cash', () {
      final data = details(equity: 20, cash: 10);

      includeCash(data, 10);

      data['holdings'][0]['assetProfile'] = <String, dynamic>{
        'symbol': 'CASH-INSTRUMENT',
        'currency': 'EUR',
        'assetClass': 'LIQUIDITY',
        'assetSubClass': 'CASH',
      };

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.ready);
      expect(result.accountCashValue, 10);
      expect(result.totalValue, 30);
    });

    test('large emergency fund cannot hide missing securities', () {
      final data = details(equity: 1, cash: 0.01);

      includeCash(data, 0.01);

      summary(data)['cash'] = -999999999999.99;
      summary(data)['emergencyFund'] = {'cash': 1e12};

      data['holdings'][0]['valueInBaseCurrency'] = 0.9999;

      expect(calculate(data).status, TargetAllocationStatus.inconsistent);
    });

    test('cash-only queue snapshot reconciles', () {
      final data = details(cash: 250);

      includeCash(data, 250);

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.ready);
      expect(result.totalValue, 250);
      expect(result.accountCashValue, 250);

      expect(
        result.rows.firstWhere((row) => row.assetClass == 'LIQUIDITY').actual,
        1,
      );
    });

    test('incomplete synthetic cash cannot be hidden by securities', () {
      final data = details(equity: 600, cash: 100);

      includeCash(data, 50);

      data['holdings'][0]['valueInBaseCurrency'] = 650;
      summary(data)['filteredValueInBaseCurrency'] = 700;

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.inconsistent);
      expect(result.rows, isEmpty);
    });

    test('missing securities remain detectable with synthetic cash', () {
      final data = details(equity: 600, cash: 100);

      includeCash(data, 100);
      data['holdings'].removeAt(0);

      expect(calculate(data).status, TargetAllocationStatus.inconsistent);
    });
  });

  test('validates target allocations and tolerance', () {
    expect(isValidPortfolioTarget(targets, 0.05), isTrue);
    expect(isValidPortfolioTarget({'EQUITY': 0.5}, 0.05), isFalse);
    expect(isValidPortfolioTarget(targets, -0.01), isFalse);
    expect(isValidPortfolioTarget({'UNKNOWN': 1}, 0.05), isFalse);
  });

  for (final balance in [100.0, -100.0]) {
    test('excluded NG cash $balance does not affect securities', () {
      final data = details(equity: 100);
      account(data)['balance'] = balance;
      account(data)['cashValueInBaseCurrency'] = 0;

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.ready);
      expect(result.totalValue, 100);
      expect(result.accountCashValue, 0);
    });

    test('excluded NG cash-only portfolio $balance is empty', () {
      final data = details();
      account(data)['balance'] = balance;
      account(data)['cashValueInBaseCurrency'] = 0;

      expect(calculate(data).status, TargetAllocationStatus.empty);
    });
  }

  test('explicit null cash projection is unavailable', () {
    final data = details(equity: 100);
    account(data)['cashValueInBaseCurrency'] = null;

    expect(calculate(data).status, TargetAllocationStatus.unavailable);
  });

  for (final syntheticCash in [false, true]) {
    test('account cash counted once: synthetic=$syntheticCash', () {
      final data = details(equity: 600, bonds: 300, cash: 100);

      if (syntheticCash) includeCash(data, 100);

      final result = calculate(data);

      expect(result.status, TargetAllocationStatus.ready);
      expect(result.totalValue, 1000);
      expect(result.accountCashValue, 100);
      expect(result.totalDrift, closeTo(0.1, 1e-12));
      expect(result.maxDrift, closeTo(0.1, 1e-12));
      expect(result.outOfToleranceCount, 2);

      expect(
        result.rows.firstWhere((row) => row.assetClass == 'LIQUIDITY').actual,
        closeTo(0.1, 1e-12),
      );
    });
  }

  test('cash-only portfolio', () {
    final result = calculate(details(cash: 100));
    expect(result.status, TargetAllocationStatus.ready);
    expect(result.totalValue, 100);
  });

  test('empty portfolio', () {
    expect(calculate(details()).status, TargetAllocationStatus.empty);
  });

  test('small positive portfolio is not empty', () {
    expect(
      calculate(details(cash: 1e-12)).status,
      TargetAllocationStatus.ready,
    );
  });

  test('negative included cash is unsupported', () {
    final data = details(equity: 200, cash: -100);
    account(data)['cashValueInBaseCurrency'] = -100;

    expect(calculate(data).status, TargetAllocationStatus.unsupported);
  });

  test('liabilities are unsupported', () {
    final data = details(equity: 100);
    summary(data)['liabilitiesInBaseCurrency'] = 10;

    expect(calculate(data).status, TargetAllocationStatus.unsupported);
  });

  test('negative quantity is unsupported', () {
    final data = details(equity: 100);
    data['holdings'][0]['quantity'] = -1;

    expect(calculate(data).status, TargetAllocationStatus.unsupported);
  });

  test('missing independent cash is unavailable', () {
    final data = details(cash: 100);
    summary(data).remove('accountCashInBaseCurrency');

    expect(calculate(data).status, TargetAllocationStatus.unavailable);
  });

  test('missing holding value is unavailable', () {
    final data = details(equity: 100);
    data['holdings'][0].remove('valueInBaseCurrency');

    expect(calculate(data).status, TargetAllocationStatus.unavailable);
  });

  test('missing securities are not classified as cash', () {
    final data = details(equity: 100, cash: 25);
    data['holdings'] = [];

    expect(calculate(data).status, TargetAllocationStatus.inconsistent);
  });

  test('floating-point summation noise is accepted', () {
    final data = details(equity: 0.1, bonds: 0.2);
    account(data)['valueInBaseCurrency'] = 0.3;

    expect(calculate(data).status, TargetAllocationStatus.ready);

    account(data)['valueInBaseCurrency'] = 0.3 - 1e-10;

    expect(calculate(data).status, TargetAllocationStatus.inconsistent);
  });

  test('tolerance boundary is inclusive', () {
    final result = calculate(details(equity: 650, bonds: 350));

    expect(result.status, TargetAllocationStatus.ready);
    expect(result.outOfToleranceCount, 0);
  });

  for (final fund in [1e4, 1e15, 3e15, 1e16]) {
    for (final cash in [99.0, 100.0]) {
      test('independent cash budget: fund=$fund cash=$cash', () {
        final data = details(equity: 1e15, cash: 100);

        includeCash(data, cash);

        data['accounts'] = {
          'securities': {'balance': 0, 'valueInBaseCurrency': 1e15},
          'cash': {'balance': 100, 'valueInBaseCurrency': 100},
        };

        summary(data)['cash'] = 100 - fund;
        summary(data)['emergencyFund'] = {'cash': fund};

        expect(
          calculate(data).status,
          cash == 100
              ? TargetAllocationStatus.ready
              : TargetAllocationStatus.inconsistent,
        );
      });
    }
  }

  test('multiple synthetic currency holdings reconcile', () {
    final data = details(equity: 600, cash: 100);

    includeCash(data, 40);
    includeCash(data, 60, currency: 'USD');

    final result = calculate(data);

    expect(result.status, TargetAllocationStatus.ready);
    expect(result.totalValue, 700);
    expect(result.accountCashValue, 100);
  });

  test('ordinary cash instrument is not synthetic account cash', () {
    final data = details(equity: 100, cash: 50);

    data['holdings'][0]['assetProfile'] = {
      'symbol': 'MONEY-MARKET',
      'currency': 'EUR',
      'assetClass': 'LIQUIDITY',
      'assetSubClass': 'CASH',
    };

    final result = calculate(data);

    expect(result.status, TargetAllocationStatus.ready);
    expect(result.totalValue, 150);

    expect(
      result.rows.firstWhere((row) => row.assetClass == 'LIQUIDITY').actual,
      1,
    );
  });

  test('unclassified assets remain a separate category', () {
    final data = details(equity: 95, cash: 5);
    data['holdings'][0]['assetProfile'].remove('assetClass');

    final result = calculate(data, tolerance: 1);

    expect(result.status, TargetAllocationStatus.ready);
    expect(result.unclassifiedValue, 95);
    expect(result.totalDrift, closeTo(1, 1e-12));
    expect(result.outOfToleranceCount, 0);

    expect(
      result.rows.firstWhere((row) => row.assetClass == 'UNKNOWN').actual,
      closeTo(0.95, 1e-12),
    );
  });
}
