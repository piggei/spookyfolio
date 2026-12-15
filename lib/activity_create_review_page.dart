import 'l10n/generated/app_localizations.dart';
import 'localized_activity.dart';
import 'display_format.dart';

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
    this.title,
    this.originalAccountUnavailable = false,
    this.cashDescription,
    this.statusContent,
    this.bottomActions,
    this.showBackToEditor = true,
    this.cashUpdateDescription,
  }) : payload = UnmodifiableMapView(Map<String, dynamic>.of(payload));

  final Map<String, dynamic> payload;
  final String? accountName;
  final String? title;
  final bool originalAccountUnavailable;
  final ActivityCashDescription? cashDescription;
  final String? cashUpdateDescription;
  final Widget? statusContent;
  final Widget? bottomActions;
  final bool showBackToEditor;

  String _value(Object? value, AppLocalizations l10n) => value == null
      ? l10n.commonNotSpecified
      : value is num
      ? formatActivityNumber(value)
      : value.toString();

  String _date(BuildContext context, Object? value) =>
      DisplayFormat.of(context).date(value);

  String _money(BuildContext context, Object? value, String currency) =>
      DisplayFormat.of(context).money(value, currency, detailed: true);

  String _multiplyAmounts(Object? left, Object? right) {
    if (left == null || right == null) return '—';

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
    final l10n = AppLocalizations.of(context)!;
    final type = _value(payload['type'], l10n);
    final currency =
        (payload['customCurrency'] ?? payload['currency']) as String? ?? '';
    final symbol = _value(payload['symbol'], l10n);
    final financial = ActivityFinancialSummary.fromPayload(payload);
    final isManual = type == 'FEE' || type == 'INTEREST';

    final headline = symbol;
    final primaryAmount = type == 'FEE'
        ? _money(context, payload['fee'], currency)
        : type == 'INTEREST'
        ? _money(
            context,
            _multiplyAmounts(payload['quantity'], payload['unitPrice']),
            currency,
          )
        : _money(
            context,
            _multiplyAmounts(payload['quantity'], payload['unitPrice']),
            currency,
          );

    return Scaffold(
      appBar: AppBar(title: Text(title ?? l10n.activityReview)),
      body: SafeArea(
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
                      localizeActivityType(l10n, type),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      primaryAmount,
                      key: const ValueKey('activity-review-primary-amount'),
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),

                    _sectionTitle(context, l10n.activityTransaction),
                    _metric(l10n.commonDate, _date(context, payload['date'])),
                    if (isManual) ...[
                      _metric(l10n.activityDescription, symbol),
                      _metric(l10n.commonCurrency, currency),
                      if (type == 'FEE')
                        _metric(
                          l10n.activityAmount,
                          _money(context, payload['fee'], currency),
                        ),
                      if (type == 'INTEREST') ...[
                        _metric(
                          l10n.financialQuantity,
                          DisplayFormat.of(context)
                              .quantity(payload['quantity']),
                        ),
                        _metric(
                          l10n.activityUnitPrice,
                          DisplayFormat.of(context)
                              .price(payload['unitPrice'], currency),
                        ),
                        if (payload['fee'] != null)
                          _metric(
                            l10n.activityFee,
                            _money(context, payload['fee'], currency),
                          ),
                      ],
                      if (type == 'FEE' &&
                          financial != null &&
                          financial.grossValue != '0') ...[
                        _metric(
                          l10n.financialQuantity,
                          DisplayFormat.of(context)
                              .quantity(payload['quantity']),
                        ),
                        _metric(
                          l10n.activityUnitPrice,
                          DisplayFormat.of(context)
                              .price(payload['unitPrice'], currency),
                        ),
                        _metric(
                          l10n.activityGrossValue,
                          DisplayFormat.of(context).money(
                            financial.grossValue,
                            currency,
                            detailed: true,
                          ),
                        ),
                      ],
                    ] else ...[
                      _metric(l10n.holdingSymbol, symbol),
                      _metric(l10n.commonCurrency, currency),
                      _metric(
                        l10n.financialQuantity,
                        DisplayFormat.of(context).quantity(payload['quantity']),
                      ),
                      _metric(
                        type == 'DIVIDEND'
                            ? l10n.activityGrossDividendPerUnit
                            : l10n.activityUnitPrice,
                        DisplayFormat.of(context)
                            .price(payload['unitPrice'], currency),
                      ),
                      if (payload['fee'] != null)
                        _metric(
                          l10n.activityFee,
                          _money(context, payload['fee'], currency),
                        ),
                    ],
                    if (payload['tax'] != null)
                      _metric(
                        l10n.activityTax,
                        _money(context, payload['tax'], currency),
                      ),
                    if (financial != null)
                      _metric(
                        localizeActivityFinancialKind(l10n, financial.kind),
                        DisplayFormat.of(context).money(
                          financial.amount,
                          financial.currency,
                          detailed: true,
                        ),
                      ),
                    _metric(
                      l10n.activityAccount,
                      accountName ??
                          (originalAccountUnavailable
                              ? l10n.activityOriginalAccountUnavailable
                              : l10n.activityNoAccount),
                    ),
                    _metric(
                      l10n.activityUpdateCash,
                      localizeActivityCashDescription(l10n, cashDescription) ??
                          cashUpdateDescription ??
                          (payload['updateAccountBalance'] == true
                              ? l10n.commonYes
                              : l10n.commonNo),
                    ),

                    if (payload['comment'] != null) ...[
                      _sectionTitle(context, l10n.commonNotes),
                      Text(
                        payload['comment'] == ''
                            ? l10n.activityRemoved
                            : payload['comment'].toString(),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            ?statusContent,
            SizedBox(height: statusContent == null ? 12 : 20),
            if (showBackToEditor) ...[
              OutlinedButton(
                key: const ValueKey('activity-review-back'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.commonBackToEditor),
              ),
              const SizedBox(height: 8),
            ],
            ?bottomActions,
          ],
        ),
      ),
    );
  }
}
