import 'dart:collection';

import 'activity_write_models.dart';
import 'activity_financial_summary.dart';

import 'package:material_ui/material_ui.dart';

/// Read-only review of an already validated CREATE or EDIT payload.
///
/// No HTTP client, credentials or mutation callbacks are available.
class ActivityCreateReviewPage extends StatelessWidget {
  ActivityCreateReviewPage({
    super.key,
    required Map<String, dynamic> payload,
    this.accountName,
    this.title = 'Review activity',
    this.statusContent,
    this.bottomActions,
    this.showBackToEditor = true,
    this.cashUpdateDescription,
  }) : payload = UnmodifiableMapView(Map<String, dynamic>.of(payload));

  final Map<String, dynamic> payload;
  final String? accountName;
  final String title;
  final String? cashUpdateDescription;
  final Widget? statusContent;
  final Widget? bottomActions;
  final bool showBackToEditor;

  String _value(Object? value) => value == null
      ? 'Not specified'
      : value is num
      ? formatActivityNumber(value)
      : value.toString();

  String _date(Object? value) {
    if (value == null) return 'Not specified';

    final parsed = DateTime.tryParse(value.toString());
    if (parsed == null) return value.toString();

    return '${parsed.day.toString().padLeft(2, '0')}/'
        '${parsed.month.toString().padLeft(2, '0')}/'
        '${parsed.year}';
  }

  String _money(Object? value, String currency) {
    if (value == null) return 'Not specified';
    return '${_value(value)}${currency.isEmpty ? '' : ' $currency'}';
  }

  String _multiplyAmounts(Object? left, Object? right) {
    if (left == null || right == null) return 'Not specified';

    ({BigInt coefficient, int scale}) parse(Object value) {
      final match = RegExp(
        r'^([+-]?)([0-9]*)(?:\.([0-9]*))?(?:[eE]([+-]?[0-9]+))?$',
      ).firstMatch(value.toString());

      if (match == null) {
        throw FormatException('Invalid decimal amount: $value');
      }

      final fraction = match.group(3) ?? '';
      final integer = match.group(2) ?? '0';
      final digits = '${integer.isEmpty ? '0' : integer}$fraction';

      var coefficient = BigInt.parse(digits);
      if (match.group(1) == '-') coefficient = -coefficient;

      var scale = fraction.length - (int.tryParse(match.group(4) ?? '0') ?? 0);

      if (scale < 0) {
        coefficient *= BigInt.from(10).pow(-scale);
        scale = 0;
      }

      return (coefficient: coefficient, scale: scale);
    }

    final a = parse(left);
    final b = parse(right);

    final product = a.coefficient * b.coefficient;
    final scale = a.scale + b.scale;

    final negative = product.isNegative;
    var digits = product.abs().toString();

    if (scale == 0) {
      return '${negative ? '-' : ''}$digits';
    }

    digits = digits.padLeft(scale + 1, '0');

    final split = digits.length - scale;
    final integer = digits.substring(0, split);
    var fraction = digits.substring(split);

    fraction = fraction.replaceFirst(RegExp(r'0+$'), '');

    final result = fraction.isEmpty ? integer : '$integer.$fraction';

    return '${negative ? '-' : ''}$result';
  }

  Widget _metric(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );

  @override
  Widget build(BuildContext context) {
    final type = _value(payload['type']);
    final currency =
        (payload['customCurrency'] ?? payload['currency']) as String? ?? '';
    final symbol = _value(payload['symbol']);
    final financial = ActivityFinancialSummary.fromPayload(payload);
    final isManual = type == 'FEE' || type == 'INTEREST';

    final headline = symbol;
    final primaryAmount = type == 'FEE'
        ? _money(payload['fee'], currency)
        : type == 'INTEREST'
        ? _money(
            _multiplyAmounts(payload['quantity'], payload['unitPrice']),
            currency,
          )
        : _money(
            _multiplyAmounts(payload['quantity'], payload['unitPrice']),
            currency,
          );

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                key: const ValueKey('activity-create-review'),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  Card(
                    key: const ValueKey('activity-review-card'),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            headline,
                            key: const ValueKey('activity-review-headline'),
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            type,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            primaryAmount,
                            key: const ValueKey(
                              'activity-review-primary-amount',
                            ),
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),

                          _sectionTitle(context, 'Transaction'),
                          _metric('Date', _date(payload['date'])),
                          if (isManual) ...[
                            _metric('Description', symbol),
                            _metric('Currency', currency),
                            if (type == 'FEE')
                              _metric(
                                'Amount',
                                _money(payload['fee'], currency),
                              ),
                            if (type == 'INTEREST') ...[
                              _metric('Quantity', _value(payload['quantity'])),
                              _metric(
                                'Unit price',
                                _money(payload['unitPrice'], currency),
                              ),
                              if (payload['fee'] != null)
                                _metric(
                                  'Fee',
                                  _money(payload['fee'], currency),
                                ),
                            ],
                            if (type == 'FEE' &&
                                financial != null &&
                                financial.grossValue != '0') ...[
                              _metric('Quantity', _value(payload['quantity'])),
                              _metric(
                                'Unit price',
                                _money(payload['unitPrice'], currency),
                              ),
                              _metric(
                                'Gross value',
                                '${financial.grossValue} $currency',
                              ),
                            ],
                          ] else ...[
                            _metric('Symbol', symbol),
                            _metric('Currency', currency),
                            _metric('Quantity', _value(payload['quantity'])),
                            _metric(
                              type == 'DIVIDEND'
                                  ? 'Gross dividend per unit'
                                  : 'Unit price',
                              _money(payload['unitPrice'], currency),
                            ),
                            if (payload['fee'] != null)
                              _metric('Fee', _money(payload['fee'], currency)),
                          ],
                          if (payload['tax'] != null)
                            _metric('Tax', _money(payload['tax'], currency)),
                          if (financial != null)
                            _metric(
                              financial.label,
                              '${financial.amount} ${financial.currency}',
                            ),
                          _metric('Account', accountName ?? 'No account'),
                          _metric(
                            'Update Cash Balance',
                            cashUpdateDescription ??
                                (payload['updateAccountBalance'] == true
                                    ? 'Yes'
                                    : 'No'),
                          ),

                          if (payload['comment'] != null) ...[
                            _sectionTitle(context, 'Notes'),
                            Text(
                              payload['comment'] == ''
                                  ? 'Removed'
                                  : payload['comment'].toString(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  if (showBackToEditor) ...[
                    const SizedBox(height: 20),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Back to editor'),
                    ),
                  ],
                ],
              ),
            ),
            ?statusContent,
          ],
        ),
      ),
      bottomNavigationBar: bottomActions == null
          ? null
          : SafeArea(top: false, child: bottomActions!),
    );
  }
}
