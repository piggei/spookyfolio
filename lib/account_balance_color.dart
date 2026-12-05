import 'package:material_ui/material_ui.dart';

/// Account Cash balances only: exact decimal signs never require FX or rounding.
Color accountBalanceColor(BuildContext context, Object? balance) {
  final negative = balance is num
      ? balance < 0
      : balance is String &&
            balance.startsWith('-') &&
            RegExp(r'[1-9]').hasMatch(balance);
  return negative
      ? Theme.of(context).colorScheme.error
      : Theme.of(context).colorScheme.onSurface;
}
