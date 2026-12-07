import 'cash_client.dart';
import 'cash_models.dart';
import 'cash_review_models.dart';
import 'l10n/generated/app_localizations.dart';

String localizedCashFailure(AppLocalizations l10n, Object? error) {
  if (error is CashValidationException) {
    return switch (error.kind) {
      CashValidationKind.decimal => l10n.cashValidationDecimal,
      CashValidationKind.precision => l10n.cashValidationPrecision,
      CashValidationKind.identity => l10n.cashValidationIdentity,
      CashValidationKind.date => l10n.cashValidationDate,
      CashValidationKind.event => l10n.cashValidationEvent,
      CashValidationKind.sequence => l10n.cashValidationSequence,
      CashValidationKind.classification => l10n.cashValidationClassification,
      CashValidationKind.snapshot => l10n.cashValidationSnapshot,
      CashValidationKind.duplicateEvent => l10n.cashValidationDuplicate,
      CashValidationKind.reconciliationFields =>
        l10n.cashValidationReconciliationFields,
      CashValidationKind.linkedEvent => l10n.cashLinkedEvent,
      CashValidationKind.destinationRequired => l10n.cashDestinationRequired,
      CashValidationKind.transferAmount => l10n.cashTransferAmountInvalid,
      CashValidationKind.destinationUnavailable =>
        l10n.cashDestinationUnavailable,
      CashValidationKind.destinationChanged => l10n.cashDestinationChanged,
      CashValidationKind.futureDate => l10n.cashFutureDate,
      CashValidationKind.positiveAmount => l10n.cashPositiveAmount,
      CashValidationKind.negativeFee => l10n.cashNegativeFee,
      CashValidationKind.notesLength => l10n.cashNotesLength,
      CashValidationKind.reconciliationClassification =>
        l10n.cashClearClassification,
    };
  }
  if (error is CashUnsupported) return l10n.cashUnsupported;
  if (error is! CashFailure) return l10n.cashVerifyReload;
  // Server prose is diagnostic only. Render known semantic codes and status.
  if (error.uncertain) return l10n.cashResultUncertain;
  if (error.details['code'] == 'CASH_CONFIRMATION_REQUIRED') {
    return l10n.cashNegativeBalance;
  }
  return switch (error.kind) {
    CashFailureKind.responseSize => l10n.cashResponseLimit,
    CashFailureKind.invalidResponse => l10n.cashInvalidResponse,
    CashFailureKind.timeout => l10n.cashTimeout,
    CashFailureKind.network => l10n.cashNetwork,
    CashFailureKind.sessionExpired => l10n.commonSessionExpired,
    CashFailureKind.accessDenied => l10n.cashWriteDenied,
    CashFailureKind.historyChanged => l10n.cashHistoryChanged,
    CashFailureKind.currencyChanged => l10n.cashCurrencyChanged,
    CashFailureKind.linkedEvent => l10n.cashLinkedEvent,
    CashFailureKind.resultUnverified ||
    CashFailureKind.invalidContext => l10n.cashVerifyReload,
    CashFailureKind.unknown || CashFailureKind.http => switch (error.status) {
      401 => l10n.commonSessionExpired,
      403 => l10n.portfolioAccessDenied,
      409 => '${l10n.cashHttp(409)} ${l10n.cashVerifyReload}',
      final int status => l10n.cashHttp(status),
      null => l10n.cashVerifyReload,
    },
  };
}

String localizedCashCommand(AppLocalizations l10n, CashCommand command) =>
    switch (command.kind) {
      CashCommandKind.saveEvent => l10n.cashSaveEvent,
      CashCommandKind.saveChanges => l10n.cashSaveChanges,
      CashCommandKind.deleteEvent => l10n.cashDeleteEvent,
      CashCommandKind.activate => l10n.cashEnableManagement,
      CashCommandKind.preferences => l10n.cashSavePreferences,
      CashCommandKind.transfer => l10n.cashTransferBalance,
      CashCommandKind.custom => l10n.commonSave,
    };

String localizedCashOperation(AppLocalizations l10n, String code) =>
    switch (code) {
      'DEPOSIT' => l10n.cashDeposit,
      'WITHDRAWAL' => l10n.cashWithdrawal,
      'CHECKPOINT' => l10n.cashReconciliation,
      'TRANSFER' => l10n.cashTransfer,
      'PREFERENCES' => l10n.cashPreferences,
      'MOVEMENT' => l10n.cashMovement,
      _ => code,
    };

String localizedCashClassification(AppLocalizations l10n, String? code) =>
    switch (code) {
      'EXTERNAL_CAPITAL' => l10n.cashExternalCapital,
      'INCOME' => l10n.cashIncome,
      'EXPENSE' => l10n.cashExpense,
      null || '' => l10n.cashUnclassified,
      _ => code,
    };

String localizedCashReviewField(AppLocalizations l10n, CashReviewField field) =>
    switch (field) {
      CashReviewField.operation => l10n.cashOperationLabel,
      CashReviewField.account => l10n.cashAccountLabel,
      CashReviewField.currency => l10n.commonCurrency,
      CashReviewField.date => l10n.commonDate,
      CashReviewField.sequence => l10n.cashSequenceLabel,
      CashReviewField.type => l10n.cashTypeLabel,
      CashReviewField.balance => l10n.cashBalanceLabel,
      CashReviewField.absoluteBalance => l10n.cashAbsoluteBalanceLabel,
      CashReviewField.amount => l10n.cashAmountLabel,
      CashReviewField.fee => l10n.cashFeeLabel,
      CashReviewField.classification => l10n.cashReviewClassificationLabel,
      CashReviewField.notes => l10n.commonNotes,
      CashReviewField.automatic => l10n.cashAutomatic,
      CashReviewField.includeInPortfolio => l10n.cashIncludeInPortfolio,
      CashReviewField.history => l10n.cashHistoryLabel,
      CashReviewField.sourceAmount => l10n.cashSourceAmount,
      CashReviewField.targetAmount => l10n.cashTargetAmount,
      CashReviewField.destination => l10n.cashDestinationLabel,
      CashReviewField.destinationCurrency => l10n.cashDestinationCurrency,
      CashReviewField.convertedAmount => l10n.cashConvertedAmount,
    };

String localizedCashReviewNotice(
  AppLocalizations l10n,
  CashReviewNotice notice,
) => switch (notice) {
  CashReviewNotice.notConfigurable => l10n.cashNotConfigurable,
  CashReviewNotice.preservedHistory => l10n.cashPreservedHistory,
  CashReviewNotice.serverConversion => l10n.cashServerConversion,
  CashReviewNotice.serverDate => l10n.cashServerDate,
  CashReviewNotice.noTransferFees => l10n.cashNoTransferFees,
};
