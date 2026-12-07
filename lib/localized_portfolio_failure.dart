import 'l10n/generated/app_localizations.dart';
import 'portfolio_client.dart';

// Keep only presentation-safe metadata in widget state, not response bodies.
class PortfolioDisplayFailure {
  const PortfolioDisplayFailure({this.statusCode, this.kind});

  factory PortfolioDisplayFailure.from(Object? error) =>
      PortfolioDisplayFailure(
        statusCode: error is PortfolioApiException ? error.statusCode : null,
        kind: error is PortfolioApiException ? error.kind : null,
      );

  final int? statusCode;
  final PortfolioFailureKind? kind;

  String message(AppLocalizations l10n, {bool history = false}) {
    final fallback = history
        ? l10n.portfolioHistoryUnavailable
        : l10n.portfolioLoadFailed;
    final status = statusCode;
    if (status == 401 || status == 403) return l10n.portfolioAccessDenied;
    if (status != null) return '$fallback ${l10n.errorHttp(status)}';
    return switch (kind) {
      PortfolioFailureKind.baseCurrencyUnavailable =>
        l10n.chartBaseCurrencyUnavailable,
      PortfolioFailureKind.identityChanged => l10n.portfolioIdentityChanged,
      PortfolioFailureKind.contextChanged => l10n.portfolioContextChanged,
      PortfolioFailureKind.readSuperseded => l10n.portfolioReadSuperseded,
      null => fallback,
    };
  }
}
