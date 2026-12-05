import 'cash_models.dart';

/// Describes server-owned semantics; never infers classification from a sign alone.
String cashEventLabel(CashEvent event, {String? activityType}) {
  if (event.orderId != null) {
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
    if (!RegExp(r'[1-9]').hasMatch(event.amount)) return 'Transfer';
    return event.amount.startsWith('-') ? 'Transfer out' : 'Transfer in';
  }
  if (event.type == 'CHECKPOINT') return 'Reconciliation';
  switch (event.classification) {
    case 'INCOME':
      return 'Income';
    case 'EXPENSE':
      return 'Expense';
    case 'EXTERNAL_CAPITAL':
      if (!RegExp(r'[1-9]').hasMatch(event.amount)) return 'Cash movement';
      return event.amount.startsWith('-') ? 'Withdrawal' : 'Deposit';
    default:
      return 'Cash movement';
  }
}
