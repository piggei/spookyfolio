/// Presentation metadata kept separate from Cash request payloads.
enum CashReviewField {
  operation,
  account,
  currency,
  date,
  sequence,
  type,
  balance,
  absoluteBalance,
  amount,
  fee,
  classification,
  notes,
  automatic,
  includeInPortfolio,
  history,
  sourceAmount,
  targetAmount,
  destination,
  destinationCurrency,
  convertedAmount,
}

enum CashReviewNotice {
  notConfigurable,
  preservedHistory,
  serverConversion,
  serverDate,
  noTransferFees,
}
