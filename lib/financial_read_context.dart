import 'portfolio_client.dart';

/// Compares the identity and settings that affect financial reads.
bool sameFinancialContext(GhostfolioProfile first, GhostfolioProfile second) =>
    first.id == second.id &&
    first.baseCurrency == second.baseCurrency &&
    first.performanceCalculationType == second.performanceCalculationType;

/// Financial data associated with the profile observed during its read.
class FinancialRead<T> {
  const FinancialRead({required this.profile, required this.data});

  final GhostfolioProfile profile;
  final T data;

  String? get baseCurrency => profile.baseCurrency;
}

/// Reads financial data between two profile observations.
///
/// This detects observable context changes, but does not provide an
/// atomic server-side snapshot.
Future<FinancialRead<T>> readFinancialContext<T>({
  required Future<GhostfolioProfile> Function() readProfile,
  required Future<T> Function(GhostfolioProfile profile) readData,
  bool Function(GhostfolioProfile, GhostfolioProfile)? sameAdditionalContext,
}) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    final before = await readProfile();

    if (before.baseCurrency == null || before.baseCurrency!.trim().isEmpty) {
      throw const PortfolioApiException(
        'Portfolio base currency unavailable',
        kind: PortfolioFailureKind.baseCurrencyUnavailable,
      );
    }

    final data = await readData(before);
    final after = await readProfile();

    if (before.id != after.id) {
      throw const PortfolioApiException(
        'Financial read identity changed',
        kind: PortfolioFailureKind.identityChanged,
      );
    }

    if (sameFinancialContext(before, after) &&
        (sameAdditionalContext?.call(before, after) ?? true)) {
      return FinancialRead(profile: after, data: data);
    }
  }

  throw const PortfolioApiException(
    'Financial context changed during loading. Refresh and try again.',
    kind: PortfolioFailureKind.contextChanged,
  );
}
