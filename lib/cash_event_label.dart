import 'l10n/generated/app_localizations.dart';
import 'localized_activity.dart';

import 'cash_models.dart';

/// Describes server-owned semantics; never infers classification from a sign alone.
String cashEventLabel(
  CashEvent event, {
  String? activityType,
  AppLocalizations? l10n,
}) {
  if (event.orderId != null) {
    if (l10n != null) {
      return switch (activityType) {
        'BUY' ||
        'SELL' ||
        'DIVIDEND' ||
        'INTEREST' ||
        'FEE' ||
        'LIABILITY' => localizeActivityType(l10n, activityType!),
        'VALUABLE' => l10n.cashValuable,
        _ => l10n.cashMovement,
      };
    }
    return const {
          'BUY': 'Buy',
          'SELL': 'Sell',
          'DIVIDEND': 'Dividend',
          'INTEREST': 'Interest',
          'FEE': 'Fee',
          'LIABILITY': 'Liability',
          'VALUABLE': 'Valuable',
        }[activityType] ??
        'Cash movement';
  }
  if (event.transferId != null || event.json['transferCounterparty'] != null) {
    if (!RegExp(r'[1-9]').hasMatch(event.amount)) {
      return l10n?.cashTransfer ?? 'Transfer';
    }
    return event.amount.startsWith('-')
        ? (l10n?.cashTransferOut ?? 'Transfer out')
        : (l10n?.cashTransferIn ?? 'Transfer in');
  }
  if (event.type == 'CHECKPOINT') {
    return l10n?.cashReconciliation ?? 'Reconciliation';
  }
  switch (event.classification) {
    case 'INCOME':
      return l10n?.cashIncome ?? 'Income';
    case 'EXPENSE':
      return l10n?.cashExpense ?? 'Expense';
    case 'EXTERNAL_CAPITAL':
      if (!RegExp(r'[1-9]').hasMatch(event.amount)) {
        return l10n?.cashMovement ?? 'Cash movement';
      }
      return event.amount.startsWith('-')
          ? (l10n?.cashWithdrawal ?? 'Withdrawal')
          : (l10n?.cashDeposit ?? 'Deposit');
    default:
      return l10n?.cashMovement ?? 'Cash movement';
  }
}
