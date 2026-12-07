import 'activity_models.dart';
import 'activity_write_models.dart';

// Presentation-only decimal arithmetic in the transaction's original unit.
// This does not project Cash, perform FX, or establish that a movement exists.
class _Decimal {
  const _Decimal(this.value, this.scale);
  final BigInt value;
  final int scale;
  factory _Decimal.parse(Object raw) {
    final text = raw is num ? formatActivityNumber(raw) : raw.toString();
    final m = RegExp(r'^(-?)([0-9]+)(?:\.([0-9]+))?$').firstMatch(text);
    if (m == null) throw const FormatException('Invalid financial amount');
    final fraction = m.group(3) ?? '';
    return _Decimal(
      BigInt.parse('${m.group(1)}${m.group(2)}$fraction'),
      fraction.length,
    );
  }
  _Decimal plus(_Decimal other) {
    final s = scale > other.scale ? scale : other.scale;
    return _Decimal(
      value * BigInt.from(10).pow(s - scale) +
          other.value * BigInt.from(10).pow(s - other.scale),
      s,
    );
  }

  _Decimal neg() => _Decimal(-value, scale);
  _Decimal times(_Decimal other) =>
      _Decimal(value * other.value, scale + other.scale);
  @override
  String toString() {
    final digits = value.abs().toString().padLeft(scale + 1, '0');
    final sign = value.isNegative ? '-' : '';
    if (scale == 0) return '$sign$digits';
    final fraction = digits
        .substring(digits.length - scale)
        .replaceFirst(RegExp(r'0+$'), '');
    return '$sign${digits.substring(0, digits.length - scale)}${fraction.isEmpty ? '' : '.$fraction'}';
  }
}

enum ActivityFinancialKind { totalCost, netProceeds, netDividend, netInterest }

class ActivityFinancialSummary {
  const ActivityFinancialSummary(
    this.label,
    this.amount,
    this.currency,
    this.grossValue, {
    this.kind = ActivityFinancialKind.totalCost,
  });
  final ActivityFinancialKind kind;
  final String label, amount, currency, grossValue;
  String get display => '$label: $amount $currency';
  static ActivityFinancialSummary? fromPayload(Map<String, dynamic> p) {
    final type = p['type'], currency = p['customCurrency'] ?? p['currency'];
    if (!const ['BUY', 'SELL', 'DIVIDEND', 'INTEREST', 'FEE'].contains(type) ||
        currency is! String ||
        currency.isEmpty ||
        p['quantity'] == null ||
        p['unitPrice'] == null ||
        p['fee'] == null) {
      return null;
    }
    try {
      final gross = _Decimal.parse(p['quantity'])
          .times(_Decimal.parse(p['unitPrice']));
      final charges = _Decimal.parse(p['fee'])
          .plus(_Decimal.parse(p['tax'] ?? 0));
      final cost = type == 'BUY' || type == 'FEE';
      return ActivityFinancialSummary(
        cost
            ? 'Total cost'
            : type == 'SELL'
            ? 'Net proceeds'
            : type == 'DIVIDEND'
            ? 'Net dividend'
            : 'Net interest',
        (cost ? gross.plus(charges) : gross.plus(charges.neg())).toString(),
        currency,
        gross.toString(),
        kind: cost
            ? ActivityFinancialKind.totalCost
            : type == 'SELL'
            ? ActivityFinancialKind.netProceeds
            : type == 'DIVIDEND'
            ? ActivityFinancialKind.netDividend
            : ActivityFinancialKind.netInterest,
      );
    } on FormatException {
      return null;
    }
  }

  static ActivityFinancialSummary? fromActivity(PortfolioActivity a) =>
      fromPayload({
        'type': a.type,
        'currency': a.currency ?? a.assetCurrency,
        'quantity': a.quantity,
        'unitPrice': a.unitPrice,
        'fee': a.fee,
        'tax': a.tax,
      });
}
