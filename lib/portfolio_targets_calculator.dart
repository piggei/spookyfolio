import 'dart:math' as math;

import 'portfolio_client.dart';

/// Financial comparison ported from Ghostfolio-NG:
/// 076f63a4ad43fbe1600d903963fd93defaecb32d
/// libs/common/src/lib/portfolio-targets/portfolio-targets-calculator.ts
const targetAssetClasses = <String>[
  'ALTERNATIVE_INVESTMENT',
  'COMMODITY',
  'EQUITY',
  'FIXED_INCOME',
  'LIQUIDITY',
  'REAL_ESTATE',
];

enum TargetAllocationStatus {
  ready,
  empty,
  unavailable,
  inconsistent,
  unsupported,
}

class TargetAllocationRow {
  const TargetAllocationRow({
    required this.assetClass,
    required this.actual,
    required this.target,
    required this.drift,
    required this.outOfTolerance,
  });

  final String assetClass;
  final double actual;
  final double target;
  final double drift;
  final bool outOfTolerance;
}

class TargetAllocationResult {
  const TargetAllocationResult({
    required this.status,
    this.rows = const [],
    this.totalValue = 0,
    this.accountCashValue = 0,
    this.totalDrift = 0,
    this.maxDrift = 0,
    this.outOfToleranceCount = 0,
    this.unclassifiedValue = 0,
  });

  final TargetAllocationStatus status;
  final List<TargetAllocationRow> rows;
  final double totalValue;
  final double accountCashValue;
  final double totalDrift;
  final double maxDrift;
  final int outOfToleranceCount;
  final double unclassifiedValue;
}

const _epsilon = 2.220446049250313e-16;

double _roundoffBudget(double magnitude, int operations) {
  final error = operations * _epsilon;
  return error / (1 - error) * magnitude.abs();
}

bool _finite(double? value) => value != null && value.isFinite;

bool isValidPortfolioTarget(Map<String, double> allocations, double tolerance) {
  if (!tolerance.isFinite || tolerance < 0 || tolerance > 1) {
    return false;
  }

  if (allocations.keys.any((key) => !targetAssetClasses.contains(key))) {
    return false;
  }

  var total = 0.0;

  for (final assetClass in targetAssetClasses) {
    final value = allocations[assetClass] ?? 0.0;

    if (!value.isFinite || value < 0 || value > 1) {
      return false;
    }

    total += value;
  }

  return (total - 1).abs() < 1e-8;
}

TargetAllocationResult calculatePortfolioTargets({
  required PortfolioSnapshot details,
  required Map<String, double> targets,
  required double tolerance,
}) {
  TargetAllocationResult empty(TargetAllocationStatus status) =>
      TargetAllocationResult(status: status);

  if (!isValidPortfolioTarget(targets, tolerance)) {
    return empty(TargetAllocationStatus.inconsistent);
  }

  final values = <String, double>{
    for (final assetClass in targetAssetClasses) assetClass: 0,
  };

  var holdingsValue = 0.0;
  var cashHoldingsValue = 0.0;
  var cashHoldingsCount = 0;

  for (final holding in details.holdings) {
    final value = holding.value;

    if (value == null || !value.isFinite) {
      return empty(TargetAllocationStatus.unavailable);
    }

    final quantity = holding.quantity;

    if (value < 0 || (quantity != null && quantity < 0)) {
      return empty(TargetAllocationStatus.unsupported);
    }

    if (quantity == null || !quantity.isFinite) {
      return empty(TargetAllocationStatus.unavailable);
    }

    holdingsValue += value;

    final profile = holding.assetProfile;

    if (profile?.assetClass == 'LIQUIDITY' &&
        profile?.assetSubClass == 'CASH' &&
        profile?.currency != null &&
        holding.symbol == profile?.currency) {
      cashHoldingsCount++;
      cashHoldingsValue += value;
    }

    final assetClass = profile?.assetClass;

    final key = targetAssetClasses.contains(assetClass)
        ? assetClass!
        : 'UNKNOWN';

    values[key] = (values[key] ?? 0) + value;
  }

  final accounts = details.accounts;

  if (accounts == null) {
    return empty(TargetAllocationStatus.unavailable);
  }

  final accountValues = accounts.values;

  for (final account in accountValues) {
    if (!_finite(account.valueInBaseCurrency) ||
        !_finite(account.balance) ||
        ((account.hasCashValueProjection ||
                account.cashValueInBaseCurrency != null) &&
            !_finite(account.cashValueInBaseCurrency))) {
      return empty(TargetAllocationStatus.unavailable);
    }
  }

  for (final account in accountValues) {
    final includedCash = account.cashValueInBaseCurrency ?? account.balance!;

    if (includedCash < 0 || account.valueInBaseCurrency! < 0) {
      return empty(TargetAllocationStatus.unsupported);
    }
  }

  final accountsTotal = accountValues.fold<double>(
    0,
    (sum, account) => sum + account.valueInBaseCurrency!,
  );

  if (accountValues.isEmpty && holdingsValue > 0) {
    return empty(TargetAllocationStatus.unavailable);
  }

  final summary = details.summary;
  final snapshotValue = summary?.filteredValueInBaseCurrency;
  final accountCashValue = summary?.accountCashInBaseCurrency;
  final liabilities = summary?.liabilitiesInBaseCurrency;

  if (snapshotValue == null ||
      !snapshotValue.isFinite ||
      accountCashValue == null ||
      !accountCashValue.isFinite ||
      liabilities == null ||
      !liabilities.isFinite) {
    return empty(TargetAllocationStatus.unavailable);
  }

  if (accountCashValue < 0 || liabilities != 0) {
    return empty(TargetAllocationStatus.unsupported);
  }

  final hasCashHoldings = cashHoldingsCount > 0;
  final cashNotInHoldings = hasCashHoldings ? 0.0 : accountCashValue;
  final totalValue = holdingsValue + cashNotInHoldings;

  if ([
    holdingsValue,
    accountsTotal,
    accountCashValue,
    totalValue,
  ].any((value) => !value.isFinite)) {
    return empty(TargetAllocationStatus.unavailable);
  }

  final holdingsError = _roundoffBudget(holdingsValue, details.holdings.length);

  final snapshotError = _roundoffBudget(snapshotValue, 1);

  final accountsError = _roundoffBudget(
    accountsTotal,
    accountValues.length + 2,
  );

  final cashError = _roundoffBudget(accountCashValue, 3);

  final cashHoldingsError = _roundoffBudget(
    cashHoldingsValue,
    cashHoldingsCount,
  );

  final totalError = hasCashHoldings
      ? holdingsError
      : holdingsError + cashError + _roundoffBudget(totalValue, 1);

  if ([
    holdingsError,
    snapshotError,
    accountsError,
    cashError,
    totalError,
  ].any((value) => !value.isFinite)) {
    return empty(TargetAllocationStatus.unavailable);
  }

  if ((holdingsValue - snapshotValue).abs() > holdingsError + snapshotError ||
      (accountsTotal - totalValue).abs() > accountsError + totalError ||
      (hasCashHoldings &&
          (cashHoldingsValue - accountCashValue).abs() >
              cashHoldingsError + cashError)) {
    return empty(TargetAllocationStatus.inconsistent);
  }

  if (totalValue == 0) {
    return empty(TargetAllocationStatus.empty);
  }

  values['LIQUIDITY'] = (values['LIQUIDITY'] ?? 0) + cashNotInHoldings;

  TargetAllocationRow row(String assetClass) {
    final actual = (values[assetClass] ?? 0) / totalValue;
    final target = targets[assetClass] ?? 0.0;
    final drift = actual - target;

    return TargetAllocationRow(
      assetClass: assetClass,
      actual: actual,
      target: target,
      drift: drift,
      outOfTolerance: drift.abs() > tolerance + 1e-10,
    );
  }

  final unclassifiedValue = values['UNKNOWN'] ?? 0.0;

  final rows = [
    for (final assetClass in targetAssetClasses) row(assetClass),
    if (unclassifiedValue > 0) row('UNKNOWN'),
  ];

  final drifts = rows.map((row) => row.drift.abs());

  return TargetAllocationResult(
    status: TargetAllocationStatus.ready,
    rows: List.unmodifiable(rows),
    totalValue: totalValue,
    accountCashValue: accountCashValue,
    totalDrift: drifts.fold<double>(0, (sum, value) => sum + value) / 2,
    maxDrift: drifts.reduce(math.max),
    outOfToleranceCount: rows.where((row) => row.outOfTolerance).length,
    unclassifiedValue: unclassifiedValue,
  );
}
