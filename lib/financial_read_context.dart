import 'portfolio_client.dart';

bool _sameStrings(List<String> first, List<String> second) {
  final left = first.toSet();
  final right = second.toSet();
  return left.length == right.length && left.containsAll(right);
}

/// Authorization changes invalidate previously acquired financial data.
bool sameReadAuthorization(GhostfolioProfile first, GhostfolioProfile second) =>
    first.id == second.id &&
    first.isRestrictedView == second.isRestrictedView &&
    _sameStrings(first.scopes, second.scopes) &&
    _sameStrings(first.permissions, second.permissions);

/// Compares the identity, authorization and settings that affect financial reads.
bool sameFinancialContext(GhostfolioProfile first, GhostfolioProfile second) =>
    sameReadAuthorization(first, second) &&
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
/// atomic server-side snapshot. Each retry delay permits one additional
/// read-only attempt; identity changes and other failures are not retried.
Future<FinancialRead<T>> readFinancialContext<T>({
  required Future<GhostfolioProfile> Function() readProfile,
  required Future<T> Function(GhostfolioProfile profile) readData,
  bool Function(GhostfolioProfile, GhostfolioProfile)? sameAdditionalContext,
  void Function(GhostfolioProfile profile)? onProfileObserved,
  List<Duration> retryDelays = const [Duration.zero],
}) async {
  for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
    if (attempt > 0) {
      final delay = retryDelays[attempt - 1];
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
      }
    }
    final before = await readProfile();
    onProfileObserved?.call(before);

    if (before.baseCurrency == null || before.baseCurrency!.trim().isEmpty) {
      throw const PortfolioApiException(
        'Portfolio base currency unavailable',
        kind: PortfolioFailureKind.baseCurrencyUnavailable,
      );
    }

    final data = await readData(before);
    final after = await readProfile();
    onProfileObserved?.call(after);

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
