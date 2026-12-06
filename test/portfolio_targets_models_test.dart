import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_targets_models.dart';

Map<String, dynamic> target({
  String id = 'global',
  String name = 'Moderate (60/40)',
  double tolerance = 0.05,
}) => <String, dynamic>{
  'id': id,
  'name': name,
  'presetId': 'moderate-60-40',
  'tolerance': tolerance,
  'allocations': <String, dynamic>{'EQUITY': 0.6, 'FIXED_INCOME': 0.4},
};

Map<String, dynamic> settings() => <String, dynamic>{
  'version': 1,
  'activeProfileId': 'global',
  'profiles': <Map<String, dynamic>>[target()],
};

GhostfolioProfile profile(
  Object? targets, {
  bool restricted = false,
  List<String> scopes = const ['portfolio:read:values', 'account:read'],
}) => GhostfolioProfile.fromJson({
  'id': 'user',
  'scopes': scopes,
  'settings': <String, dynamic>{
    'baseCurrency': 'EUR',
    'isRestrictedView': restricted,
    'portfolioTargets': targets,
  },
});

void main() {
  test('missing settings preserve standard profile compatibility', () {
    final result = profile(null);

    expect(result.id, 'user');
    expect(result.baseCurrency, 'EUR');
    expect(
      result.portfolioTargets.status,
      PortfolioTargetsStatus.notConfigured,
    );
  });

  test('reads active NG target without reconstructing preset', () {
    final data = settings();
    data['profiles'][0]['allocations'] = <String, dynamic>{
      'EQUITY': 0.7,
      'FIXED_INCOME': 0.2,
      'LIQUIDITY': 0.1,
    };

    final result = profile(data).portfolioTargets;

    expect(result.status, PortfolioTargetsStatus.configured);
    expect(result.activeProfile!.presetId, 'moderate-60-40');
    expect(result.activeProfile!.allocations['EQUITY'], 0.7);
    expect(result.activeProfile!.allocations['LIQUIDITY'], 0.1);
    expect(result.activeProfile!.tolerance, 0.05);
  });

  test('selects active profile by identity', () {
    final data = settings();
    data['profiles'].insert(0, target(id: 'inactive'));

    final result = profile(data).portfolioTargets;

    expect(result.activeProfile!.id, 'global');
  });

  test('empty configuration is not configured', () {
    final data = settings();
    data['profiles'] = [];
    data['activeProfileId'] = null;

    expect(
      profile(data).portfolioTargets.status,
      PortfolioTargetsStatus.notConfigured,
    );
  });

  test('unknown version is isolated from other profile data', () {
    final data = settings();
    data['version'] = 2;

    final result = profile(data);

    expect(result.baseCurrency, 'EUR');
    expect(
      result.portfolioTargets.status,
      PortfolioTargetsStatus.unsupportedVersion,
    );
  });

  test('invalid active identity is not silently replaced', () {
    final data = settings();
    data['activeProfileId'] = 'missing';

    expect(
      profile(data).portfolioTargets.status,
      PortfolioTargetsStatus.invalid,
    );
  });

  test('duplicate profile identities are rejected', () {
    final data = settings();
    data['profiles'].add(target());

    expect(
      profile(data).portfolioTargets.status,
      PortfolioTargetsStatus.invalid,
    );
  });

  for (final invalid in [
    -0.01,
    1.01,
    double.nan,
    double.infinity,
    null,
    '0.05',
  ]) {
    test('invalid tolerance $invalid is isolated', () {
      final data = settings();
      data['profiles'][0]['tolerance'] = invalid;

      final result = profile(data);

      expect(result.baseCurrency, 'EUR');
      expect(result.portfolioTargets.status, PortfolioTargetsStatus.invalid);
    });
  }

  test('invalid allocation total is rejected', () {
    final data = settings();
    data['profiles'][0]['allocations']['EQUITY'] = 0.5;

    expect(
      profile(data).portfolioTargets.status,
      PortfolioTargetsStatus.invalid,
    );
  });

  test('unknown asset class is rejected', () {
    final data = settings();
    data['profiles'][0]['allocations']['UNKNOWN'] = 0;

    expect(
      profile(data).portfolioTargets.status,
      PortfolioTargetsStatus.invalid,
    );
  });

  test('malformed settings do not break profile loading', () {
    final result = profile('invalid');

    expect(result.id, 'user');
    expect(result.portfolioTargets.status, PortfolioTargetsStatus.invalid);
  });

  test('allocations are immutable', () {
    final result = profile(settings()).portfolioTargets.activeProfile!;

    expect(() => result.allocations['EQUITY'] = 0.8, throwsUnsupportedError);
  });

  test('identical configurations compare equal', () {
    final first = profile(settings()).portfolioTargets;
    final second = profile(settings()).portfolioTargets;

    expect(first.sameConfiguration(second), isTrue);
  });

  test('allocation key order does not change configuration', () {
    final data = settings();
    data['profiles'][0]['allocations'] = <String, dynamic>{
      'FIXED_INCOME': 0.4,
      'EQUITY': 0.6,
    };

    expect(
      profile(settings()).portfolioTargets
          .sameConfiguration(profile(data).portfolioTargets),
      isTrue,
    );
  });

  test('tolerance change invalidates configuration', () {
    final data = settings();
    data['profiles'][0]['tolerance'] = 0.1;

    expect(
      profile(settings()).portfolioTargets
          .sameConfiguration(profile(data).portfolioTargets),
      isFalse,
    );
  });

  test('allocation change invalidates configuration', () {
    final data = settings();
    data['profiles'][0]['allocations'] = <String, dynamic>{
      'EQUITY': 0.8,
      'FIXED_INCOME': 0.2,
    };

    expect(
      profile(settings()).portfolioTargets
          .sameConfiguration(profile(data).portfolioTargets),
      isFalse,
    );
  });

  test('target removal invalidates configuration', () {
    expect(
      profile(settings()).portfolioTargets
          .sameConfiguration(profile(null).portfolioTargets),
      isFalse,
    );
  });

  test('unrestricted read permits target values and accounts', () {
    final result = profile(settings());

    expect(result.canReadTargetValues, isTrue);
    expect(result.canReadTargetAccounts, isTrue);
  });

  test('restricted view denies financial target reads', () {
    final result = profile(settings(), restricted: true);

    expect(result.canReadTargetValues, isFalse);
    expect(result.canReadTargetAccounts, isFalse);
  });

  test('missing values scope denies target reads', () {
    final result = profile(settings(), scopes: ['account:read']);

    expect(result.canReadTargetValues, isFalse);
    expect(result.canReadTargetAccounts, isFalse);
  });

  test('account scope is independent of financial read scope', () {
    final result = profile(settings(), scopes: ['portfolio:read:values']);

    expect(result.canReadTargetValues, isTrue);
    expect(result.canReadTargetAccounts, isFalse);
  });
}
