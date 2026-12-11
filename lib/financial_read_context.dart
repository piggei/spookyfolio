import 'package:flutter/foundation.dart';

import 'portfolio_client.dart';

bool _sameStrings(List<String> first, List<String> second) {
  final left = first.toSet();
  final right = second.toSet();
  return left.length == right.length && left.containsAll(right);
}

// Ghostfolio toggles this presentation flag based on analytics/activity
// counts; the web client uses it to show a subscription dialog. It is not
// an access grant. Keep every other permission (including unknown ones).
const _subscriptionInterstitial = 'enableSubscriptionInterstitial';

bool _sameAuthorizingPermissions(
  GhostfolioProfile first,
  GhostfolioProfile second,
) => _sameStrings(
  first.permissions.where((p) => p != _subscriptionInterstitial).toList(),
  second.permissions.where((p) => p != _subscriptionInterstitial).toList(),
);

/// Authorization changes invalidate previously acquired financial data.
bool sameReadAuthorization(GhostfolioProfile first, GhostfolioProfile second) =>
    first.id == second.id &&
    first.isRestrictedView == second.isRestrictedView &&
    first.isZenView == second.isZenView &&
    _sameStrings(first.scopes, second.scopes) &&
    _sameAuthorizingPermissions(first, second);

/// Compares the identity, authorization and settings that affect financial reads.
bool sameFinancialContext(GhostfolioProfile first, GhostfolioProfile second) =>
    sameReadAuthorization(first, second) &&
    first.baseCurrency == second.baseCurrency &&
    first.performanceCalculationType == second.performanceCalculationType;

/// Opt-in debug diagnostics. Never emit profile values, IDs, credentials,
/// financial amounts, URLs, response bodies, or server-provided strings.
void traceFinancialContextChange(
  GhostfolioProfile before,
  GhostfolioProfile after, {
  required String stage,
  required int attempt,
}) {
  if (!kDebugMode ||
      !const bool.fromEnvironment('SPOOKYFOLIO_CONTEXT_DIAGNOSTICS')) {
    return;
  }
  final identity = before.id != after.id;
  final restriction =
      before.isRestrictedView != after.isRestrictedView ||
      before.isZenView != after.isZenView;
  final scopes = !_sameStrings(before.scopes, after.scopes);
  final permissions = !_sameAuthorizingPermissions(before, after);
  final presentation =
      before.permissions.contains(_subscriptionInterstitial) !=
      after.permissions.contains(_subscriptionInterstitial);
  final currency = before.baseCurrency != after.baseCurrency;
  final calculation =
      before.performanceCalculationType != after.performanceCalculationType;
  if (!identity &&
      !restriction &&
      !scopes &&
      !permissions &&
      !presentation &&
      !currency &&
      !calculation) {
    return;
  }
  debugPrint(
    '[SF_CONTEXT] stage=$stage attempt=$attempt '
    'identity=$identity restriction=$restriction scopes=$scopes '
    'permissions=$permissions presentation=$presentation '
    'currency=$currency calculation=$calculation',
  );
}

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
    traceFinancialContextChange(
      before,
      after,
      stage: 'read-pair',
      attempt: attempt + 1,
    );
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
