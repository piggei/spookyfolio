import 'activity_financial_summary.dart';
import 'activity_write_client.dart';
import 'activity_write_models.dart';
import 'l10n/generated/app_localizations.dart';
import 'localized_portfolio_failure.dart';
import 'portfolio_client.dart';

/// Translate known protocol values only at the presentation boundary.
String localizeActivityType(AppLocalizations l10n, String type) =>
    switch (type) {
      'BUY' => l10n.activityTypeBuy,
      'SELL' => l10n.activityTypeSell,
      'DIVIDEND' => l10n.activityTypeDividend,
      'FEE' => l10n.activityTypeFee,
      'INTEREST' => l10n.activityTypeInterest,
      'LIABILITY' => l10n.activityTypeLiability,
      'ITEM' => l10n.activityTypeItem,
      'VALUABLE' => l10n.cashValuable,
      'DEPOSIT' => l10n.cashDeposit,
      'WITHDRAWAL' => l10n.cashWithdrawal,
      'TRANSFER' => l10n.cashTransfer,
      'CHECKPOINT' => l10n.cashReconciliation,
      _ => type,
    };

String localizeActivityFinancialKind(
  AppLocalizations l10n,
  ActivityFinancialKind kind,
) => switch (kind) {
  ActivityFinancialKind.totalCost => l10n.activityTotalCost,
  ActivityFinancialKind.netProceeds => l10n.activityNetProceeds,
  ActivityFinancialKind.netDividend => l10n.activityNetDividend,
  ActivityFinancialKind.netInterest => l10n.activityNetInterest,
};

String? localizeActivityCashDescription(
  AppLocalizations l10n,
  ActivityCashDescription? description,
) => switch (description) {
  ActivityCashDescription.keepExisting => l10n.activityKeepCashLink,
  ActivityCashDescription.defaultUnverified =>
    l10n.activityDefaultCashUnverified,
  ActivityCashDescription.defaultYes => l10n.activityCashDefault(
    l10n.commonYes,
  ),
  ActivityCashDescription.defaultNo => l10n.activityCashDefault(l10n.commonNo),
  null => null,
};

String localizeActivityValidation(
  AppLocalizations l10n,
  ActivityValidationException error,
) {
  final field = switch (error.field) {
    'quantity' => l10n.financialQuantity,
    'unitPrice' => l10n.activityUnitPrice,
    'fee' => l10n.activityFee,
    'tax' => l10n.activityTax,
    _ => l10n.activityAmount,
  };
  return switch (error.kind) {
    ActivityValidationKind.amount => l10n.activityInvalidAmount(field),
    ActivityValidationKind.precision => l10n.activityExcessivePrecision(field),
    ActivityValidationKind.removalRequiresExisting =>
      l10n.activityRemovalRequiresExisting,
    ActivityValidationKind.type => l10n.activityInvalidType,
    ActivityValidationKind.currency => l10n.activityInvalidCurrency,
    ActivityValidationKind.asset => l10n.activityInvalidAsset,
    ActivityValidationKind.date => l10n.activityInvalidDate,
    ActivityValidationKind.accountDisassociation =>
      l10n.activityInvalidAccountDisassociation,
    ActivityValidationKind.manualSource => l10n.activityManualSourceRequired,
    ActivityValidationKind.id => l10n.activityInvalidId,
    ActivityValidationKind.cashLink => l10n.activityInvalidCashLink,
    ActivityValidationKind.sessionUnavailable =>
      l10n.activityWriteSessionUnavailable,
    ActivityValidationKind.instrumentRequired =>
      l10n.activitySelectFinancialInstrument,
    ActivityValidationKind.taxUnsupported => l10n.activityTaxUnsupported,
    ActivityValidationKind.cashConfirmationUnsupported =>
      l10n.activityCashConfirmationUnsupported,
    ActivityValidationKind.draft => l10n.activityInvalidDraft,
  };
}

enum ActivityDetailNotice { deleteFailed, unsupported, openFailed }

String localizeActivityDetailNotice(
  AppLocalizations l10n,
  ActivityDetailNotice notice,
) => switch (notice) {
  ActivityDetailNotice.deleteFailed => l10n.activityDeleteOpenFailed,
  ActivityDetailNotice.unsupported => l10n.activityEditUnsupported,
  ActivityDetailNotice.openFailed => l10n.activityEditorOpenFailed,
};

/// Retain safe metadata rather than a backend message or a translated sentence.
class ActivityDisplayFailure {
  const ActivityDisplayFailure({
    this.statusCode,
    this.portfolioKind,
    this.identityMismatch = false,
  });
  factory ActivityDisplayFailure.from(Object error) => ActivityDisplayFailure(
    statusCode: error is ActivityWriteException
        ? error.statusCode
        : error is PortfolioApiException
        ? error.statusCode
        : null,
    portfolioKind: error is PortfolioApiException ? error.kind : null,
  );
  final int? statusCode;
  final PortfolioFailureKind? portfolioKind;
  final bool identityMismatch;

  String message(AppLocalizations l10n, {required String fallback}) {
    if (identityMismatch) return l10n.activityWriteIdentityMismatch;
    if (portfolioKind != null) {
      return PortfolioDisplayFailure(kind: portfolioKind).message(l10n);
    }
    final status = statusCode;
    if (status == 401 || status == 403) return l10n.portfolioAccessDenied;
    if (status == 409) return l10n.activityWriteConflict;
    if (status == 400 || status == 422) return l10n.activityWriteRejected;
    return status == null ? fallback : '$fallback ${l10n.errorHttp(status)}';
  }
}

enum ActivityLookupFailureKind { search, resolve, metadata }

class ActivityLookupFailure {
  const ActivityLookupFailure(this.kind, [this.failure]);
  final ActivityLookupFailureKind kind;
  final ActivityDisplayFailure? failure;
  String message(AppLocalizations l10n) {
    final fallback = switch (kind) {
      ActivityLookupFailureKind.search => l10n.activityLookupFailed,
      ActivityLookupFailureKind.resolve => l10n.activityLookupResolveFailed,
      ActivityLookupFailureKind.metadata => l10n.activityLookupMetadataMissing,
    };
    return failure?.message(l10n, fallback: fallback) ?? fallback;
  }
}
