import 'account_balance_failure.dart';
import 'activity_write_models.dart';
import 'cash_models.dart';
import 'portfolio_client.dart';

bool balanceCanRead(GhostfolioProfile profile) =>
    !profile.isRestrictedView &&
    profile.scopes.contains('account:read') &&
    profile.scopes.contains('portfolio:read:values');
bool balanceCanWrite(GhostfolioProfile profile, {bool delete = false}) =>
    balanceCanRead(profile) &&
    profile.scopes.contains('account:update') &&
    profile.permissions.contains(
      delete ? 'deleteAccountBalance' : 'createAccountBalance',
    );

String validateBalanceDate(String value) {
  try {
    return cashDate(value);
  } on FormatException {
    throw const AccountBalanceFormatException(
      'Enter a valid balance date (YYYY-MM-DD)',
      AccountBalanceIssue.balanceDateInvalid,
    );
  }
}

String balanceDay(DateTime date) {
  // The backend persists UTC midnight. Date-only legacy DTOs remain civil dates.
  if (date.hour != 0 ||
      date.minute != 0 ||
      date.second != 0 ||
      date.millisecond != 0 ||
      date.microsecond != 0) {
    throw const FormatException('Balance date is not a normalized day');
  }
  return validateBalanceDate(
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
  );
}

String balanceToday([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class BalanceWriteRequest {
  const BalanceWriteRequest({
    required this.date,
    required this.balance,
    required this.currency,
  });
  final String date, balance, currency;
  Map<String, dynamic> toJson({DateTime? now}) {
    validateBalanceDate(date);
    if (int.parse(date.substring(0, 4)) < 100) {
      throw const AccountBalanceFormatException(
        'This server cannot preserve balance dates before year 0100',
        AccountBalanceIssue.balanceDateTooEarly,
      );
    }
    if (date.compareTo(balanceToday(now)) > 0) {
      throw const AccountBalanceFormatException(
        'Balance dates cannot be in the future',
        AccountBalanceIssue.balanceDateFuture,
      );
    }
    if (!isActivityCurrencyCode(currency)) {
      throw const AccountBalanceFormatException(
        'Invalid account currency',
        AccountBalanceIssue.balanceCurrencyInvalid,
      );
    }
    final input = balance.trim();
    if (!RegExp(r'^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$').hasMatch(input)) {
      throw const AccountBalanceFormatException(
        'Enter a decimal balance',
        AccountBalanceIssue.balanceDecimal,
      );
    }
    final value = num.tryParse(input);
    if (value == null || !value.isFinite || !value.toDouble().isFinite) {
      throw const AccountBalanceFormatException(
        'Invalid balance',
        AccountBalanceIssue.balanceInvalid,
      );
    }
    String canonical(String text) {
      var s = text.contains('.')
          ? text
                .replaceFirst(RegExp(r'0+$'), '')
                .replaceFirst(RegExp(r'\.$'), '')
          : text;
      if (s == '-0') s = '0';
      return s;
    }

    if (canonical(formatActivityNumber(value.toDouble())) != canonical(input)) {
      throw const AccountBalanceFormatException(
        'Balance cannot be represented safely by this server',
        AccountBalanceIssue.balanceUnsafe,
      );
    }
    // Notes are deliberately omitted: upsert preserves the existing comment.
    return {'date': date, 'balance': value};
  }
}

class BalanceContext {
  BalanceContext({
    required this.account,
    required this.profile,
    required List<PortfolioAccountBalance> balances,
    required this.managedCash,
    this.cash,
  }) : balances = List.unmodifiable(balances);
  final PortfolioAccount account;
  final GhostfolioProfile profile;
  final List<PortfolioAccountBalance> balances;
  final bool managedCash;
  final CashSnapshot? cash;
  PortfolioAccountBalance? onDate(String date) {
    final matches = balances.where((b) => balanceDay(b.date) == date).toList();
    if (matches.length > 1) {
      throw const FormatException('Duplicate daily balances');
    }
    return matches.isEmpty ? null : matches.single;
  }
}

class BalanceFailure implements Exception {
  const BalanceFailure(
    this.message, {
    this.status,
    this.uncertain = false,
    this.issue,
  });
  final AccountBalanceIssue? issue;
  final String message;
  final int? status;
  final bool uncertain;
  @override
  String toString() => message;
}

bool sameBalance(PortfolioAccountBalance? a, PortfolioAccountBalance? b) =>
    a == null
    ? b == null
    : b != null &&
          a.id == b.id &&
          a.accountId == b.accountId &&
          balanceDay(a.date) == balanceDay(b.date) &&
          a.value == b.value &&
          a.comment == b.comment;
