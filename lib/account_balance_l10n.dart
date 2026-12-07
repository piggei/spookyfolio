import 'l10n/generated/app_localizations.dart';
import 'account_balance_failure.dart';
import 'account_management_service.dart';
import 'account_write_client.dart';
import 'balance_write_models.dart';
import 'cash_client.dart';
import 'cash_l10n.dart';

String accountBalanceIssueText(
  AppLocalizations l10n,
  AccountBalanceIssue issue,
) => switch (issue) {
  AccountBalanceIssue.accountCashPreferencesUnsupported =>
    l10n.accountCashPreferencesUnsupported,
  AccountBalanceIssue.accountCashPreferencesUnavailable =>
    l10n.accountCashPreferencesUnavailable,
  AccountBalanceIssue.accountCashIncomplete => l10n.accountCashIncomplete,
  AccountBalanceIssue.accountCashUnsupported => l10n.accountCashUnsupported,
  AccountBalanceIssue.accountWriteVerifyFailed => l10n.accountWriteVerifyFailed,
  AccountBalanceIssue.accountWriteUncertain => l10n.accountWriteUncertain,
  AccountBalanceIssue.accountCurrentLoadFailed => l10n.accountCurrentLoadFailed,
  AccountBalanceIssue.balanceVerifyFailed => l10n.balanceVerifyFailed,
  AccountBalanceIssue.balanceWriteVerifyFailed => l10n.balanceWriteVerifyFailed,
  AccountBalanceIssue.accountNameRequired => l10n.accountNameRequired,
  AccountBalanceIssue.accountCurrencyRequired => l10n.accountCurrencyRequired,
  AccountBalanceIssue.accountNotesTooLong => l10n.accountNotesTooLong,
  AccountBalanceIssue.accountPlatformInvalid => l10n.accountPlatformInvalid,
  AccountBalanceIssue.accountBalanceDecimal => l10n.accountBalanceDecimal,
  AccountBalanceIssue.accountBalanceInvalid => l10n.accountBalanceInvalid,
  AccountBalanceIssue.accountBalanceUnsafe => l10n.accountBalanceUnsafe,
  AccountBalanceIssue.accountChanged => l10n.accountChanged,
  AccountBalanceIssue.accountDeleteChanged => l10n.accountDeleteChanged,
  AccountBalanceIssue.accountActivitiesRefresh => l10n.accountActivitiesRefresh,
  AccountBalanceIssue.accountDeleteRefused => l10n.accountDeleteRefused,
  AccountBalanceIssue.balanceDateInvalid => l10n.balanceDateInvalid,
  AccountBalanceIssue.balanceDateTooEarly => l10n.balanceDateTooEarly,
  AccountBalanceIssue.balanceDateFuture => l10n.balanceDateFuture,
  AccountBalanceIssue.balanceCurrencyInvalid => l10n.balanceCurrencyInvalid,
  AccountBalanceIssue.balanceDecimal => l10n.balanceDecimal,
  AccountBalanceIssue.balanceInvalid => l10n.balanceInvalid,
  AccountBalanceIssue.balanceUnsafe => l10n.balanceUnsafe,
  AccountBalanceIssue.balanceDateEditing => l10n.balanceDateEditing,
  AccountBalanceIssue.balanceContextChanged => l10n.balanceContextChanged,
  AccountBalanceIssue.balanceChanged => l10n.balanceChanged,
  AccountBalanceIssue.balanceExistingUnavailable =>
    l10n.balanceExistingUnavailable,
  AccountBalanceIssue.balanceAccessDenied => l10n.balanceAccessDenied,
  AccountBalanceIssue.balanceIdentityMismatch => l10n.balanceIdentityMismatch,
  AccountBalanceIssue.balanceHistoryUnverified => l10n.balanceHistoryUnverified,
  AccountBalanceIssue.balanceCashCurrencyChanged =>
    l10n.balanceCashCurrencyChanged,
  AccountBalanceIssue.balanceCashStateUnverified =>
    l10n.balanceCashStateUnverified,
  AccountBalanceIssue.balanceUseReconciliation => l10n.balanceUseReconciliation,
  AccountBalanceIssue.balanceReviewedInvalid => l10n.balanceReviewedInvalid,
  AccountBalanceIssue.balanceOriginalUnavailable =>
    l10n.balanceOriginalUnavailable,
  AccountBalanceIssue.balanceSelectExisting => l10n.balanceSelectExisting,
  AccountBalanceIssue.balanceDateCurrencyChanged =>
    l10n.balanceDateCurrencyChanged,
  AccountBalanceIssue.balanceAccountChanged => l10n.balanceAccountChanged,
  AccountBalanceIssue.balanceAccountCurrencyChanged =>
    l10n.balanceAccountCurrencyChanged,
  AccountBalanceIssue.balanceUseManagedReconciliation =>
    l10n.balanceUseManagedReconciliation,
  AccountBalanceIssue.balanceCashAccessDenied => l10n.balanceCashAccessDenied,
  AccountBalanceIssue.balanceChangedRefresh => l10n.balanceChangedRefresh,
  AccountBalanceIssue.commonSessionExpired => l10n.commonSessionExpired,
  AccountBalanceIssue.accountManagedCurrencyNotice =>
    l10n.accountManagedCurrencyNotice,
  AccountBalanceIssue.accountCashPreferenceUnsupported =>
    l10n.accountCashPreferenceUnsupported,
};

/// Resolve semantic error metadata in the current locale on every build.
String localizedAccountBalanceFailure(
  AppLocalizations l10n,
  Object? error, {
  bool balance = false,
}) {
  if (error is AccountBalanceIssue) return accountBalanceIssueText(l10n, error);
  if (error is AccountBalanceFormatException) {
    return accountBalanceIssueText(l10n, error.issue);
  }
  if (error is AccountSessionExpiredException) {
    return l10n.commonSessionExpiredReturn;
  }
  if (error is AccountHasActivitiesException) {
    return l10n.accountActivitiesBlockDeletion(error.count);
  }
  if (error is AccountWriteOutcomeUnknownException) {
    return l10n.accountWriteUncertain;
  }
  if (error is CashFailure) return localizedCashFailure(l10n, error);
  final issue = error is AccountWriteException
      ? error.issue
      : error is BalanceFailure
      ? error.issue
      : null;
  if (issue != null) return accountBalanceIssueText(l10n, issue);
  if (error is BalanceFailure && error.uncertain) return l10n.balanceUncertain;
  final status = error is AccountWriteException
      ? error.statusCode
      : error is BalanceFailure
      ? error.status
      : null;
  if (status == 401 || status == 403) return l10n.portfolioAccessDenied;
  final fallback = balance
      ? l10n.balanceWriteVerifyFailed
      : l10n.accountWriteVerifyFailed;
  return status == null ? fallback : '$fallback ${l10n.errorHttp(status)}';
}
