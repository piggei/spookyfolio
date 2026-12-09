import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/financial_read_context.dart';
import 'package:spookyfolio/portfolio_client.dart';

GhostfolioProfile profile(
  String? currency, {
  String id = 'user-1',
  String calculation = 'TWR',
}) => GhostfolioProfile(
  id: id,
  baseCurrency: currency,
  performanceCalculationType: calculation,
);

void main() {
  test('authorization comparison ignores ordering and duplicates', () {
    const first = GhostfolioProfile(
      id: 'user',
      isRestrictedView: false,
      permissions: ['read', 'write'],
      scopes: ['account:read', 'portfolio:read:values'],
    );
    const second = GhostfolioProfile(
      id: 'user',
      isRestrictedView: false,
      permissions: ['write', 'read', 'read'],
      scopes: ['portfolio:read:values', 'account:read'],
    );
    expect(sameReadAuthorization(first, second), isTrue);
    expect(sameFinancialContext(first, second), isTrue);
  });

  test('subscription dialog hint is not a financial authorization', () async {
    const before = GhostfolioProfile(
      id: 'user',
      baseCurrency: 'EUR',
      isRestrictedView: false,
      permissions: ['createActivity'],
      scopes: ['activity:create', 'portfolio:read:values'],
    );
    const after = GhostfolioProfile(
      id: 'user',
      baseCurrency: 'EUR',
      isRestrictedView: false,
      permissions: ['createActivity', 'enableSubscriptionInterstitial'],
      scopes: ['activity:create', 'portfolio:read:values'],
    );
    expect(sameReadAuthorization(before, after), isTrue);
    expect(sameFinancialContext(before, after), isTrue);
    var profiles = 0;
    var reads = 0;
    final result = await readFinancialContext(
      readProfile: () async => profiles++ == 0 ? before : after,
      readData: (_) async => ++reads,
    );
    expect(result.profile, same(after));
    expect(profiles, 2);
    expect(reads, 1);
    expect(result.profile.canWriteActivity('create'), isTrue);
  });

  test('dialog hint never hides a real or unknown permission change', () {
    const before = GhostfolioProfile(
      id: 'user',
      isRestrictedView: false,
      permissions: ['createActivity', 'unknownCapability'],
      scopes: ['activity:create', 'portfolio:read:values'],
    );
    for (final permissions in [
      ['unknownCapability', 'enableSubscriptionInterstitial'],
      ['createActivity', 'enableSubscriptionInterstitial'],
    ]) {
      final after = GhostfolioProfile(
        id: 'user',
        isRestrictedView: false,
        permissions: permissions,
        scopes: before.scopes,
      );
      expect(sameReadAuthorization(before, after), isFalse);
    }
    const restricted = GhostfolioProfile(
      id: 'user',
      isRestrictedView: true,
      permissions: [
        'createActivity',
        'unknownCapability',
        'enableSubscriptionInterstitial',
      ],
      scopes: ['activity:create', 'portfolio:read:values'],
    );
    expect(sameReadAuthorization(before, restricted), isFalse);
    const revokedScope = GhostfolioProfile(
      id: 'user',
      isRestrictedView: false,
      permissions: [
        'createActivity',
        'unknownCapability',
        'enableSubscriptionInterstitial',
      ],
      scopes: ['activity:create'],
    );
    expect(sameReadAuthorization(before, revokedScope), isFalse);
  });

  test('restriction or permission change discards previous read', () async {
    const full = GhostfolioProfile(
      id: 'user',
      baseCurrency: 'EUR',
      isRestrictedView: false,
      scopes: ['portfolio:read:values'],
      permissions: ['createActivity'],
    );
    const restricted = GhostfolioProfile(
      id: 'user',
      baseCurrency: 'EUR',
      isRestrictedView: true,
    );
    var calls = 0;
    var reads = 0;
    final observed = <GhostfolioProfile>[];
    final result = await readFinancialContext<int>(
      readProfile: () async => calls++ == 0 ? full : restricted,
      onProfileObserved: observed.add,
      readData: (_) async => ++reads,
    );
    expect(result.data, 2);
    expect(result.profile, same(restricted));
    expect(observed, [full, restricted, restricted, restricted]);
  });

  test('profile observation survives subsequent data failure', () async {
    final observed = <GhostfolioProfile>[];
    final restricted = profile('EUR');
    await expectLater(
      readFinancialContext<int>(
        readProfile: () async => restricted,
        onProfileObserved: observed.add,
        readData: (_) async => throw const PortfolioApiException('Offline'),
      ),
      throwsA(isA<PortfolioApiException>()),
    );
    expect(observed, [restricted]);
  });

  test('stable context associates data with verified currency', () async {
    var profiles = 0;
    var reads = 0;

    final result = await readFinancialContext<int>(
      readProfile: () async {
        profiles++;
        return profile('EUR');
      },
      readData: (_) async {
        reads++;
        return 100;
      },
    );

    expect(result.data, 100);
    expect(result.baseCurrency, 'EUR');
    expect(profiles, 2);
    expect(reads, 1);
  });

  test('currency change discards first result and retries', () async {
    final observations = [
      profile('EUR'),
      profile('USD'),
      profile('USD'),
      profile('USD'),
    ].iterator;

    final currencies = <String?>[];

    final result = await readFinancialContext<int>(
      readProfile: () async {
        expect(observations.moveNext(), isTrue);
        return observations.current;
      },
      readData: (current) async {
        currencies.add(current.baseCurrency);
        return current.baseCurrency == 'EUR' ? 100 : 123;
      },
    );

    expect(currencies, ['EUR', 'USD']);
    expect(result.data, 123);
    expect(result.baseCurrency, 'USD');
  });

  test('unstable context stops after two attempts', () async {
    var profiles = 0;
    var reads = 0;

    await expectLater(
      readFinancialContext<int>(
        readProfile: () async => profile(profiles++ % 2 == 0 ? 'EUR' : 'USD'),
        readData: (_) async => ++reads,
      ),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(profiles, 4);
    expect(reads, 2);
  });

  test('identity change is rejected without retry', () async {
    var profiles = 0;
    var reads = 0;

    await expectLater(
      readFinancialContext<int>(
        readProfile: () async {
          profiles++;
          return profile('EUR', id: profiles == 1 ? 'user-1' : 'user-2');
        },
        readData: (_) async => ++reads,
      ),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(profiles, 2);
    expect(reads, 1);
  });

  test('missing currency prevents financial read', () async {
    for (final currency in [null, '', '   ']) {
      var reads = 0;

      await expectLater(
        readFinancialContext<int>(
          readProfile: () async => profile(currency),
          readData: (_) async => ++reads,
        ),
        throwsA(isA<PortfolioApiException>()),
      );

      expect(reads, 0);
    }
  });

  test('calculation method change triggers retry', () async {
    var profiles = 0;
    var reads = 0;

    final result = await readFinancialContext<int>(
      readProfile: () async =>
          profile('EUR', calculation: profiles++ == 0 ? 'TWR' : 'MWR'),
      readData: (_) async => ++reads,
    );

    expect(result.data, 2);
    expect(result.profile.performanceCalculationType, 'MWR');
    expect(profiles, 4);
  });

  test('final profile failure does not publish new data', () async {
    var profiles = 0;

    await expectLater(
      readFinancialContext<int>(
        readProfile: () async {
          if (++profiles == 2) {
            throw const PortfolioApiException('Offline');
          }
          return profile('EUR');
        },
        readData: (_) async => 100,
      ),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(profiles, 2);
  });

  test('financial read failure propagates without retry', () async {
    var profiles = 0;
    var reads = 0;

    await expectLater(
      readFinancialContext<int>(
        readProfile: () async {
          profiles++;
          return profile('EUR');
        },
        readData: (_) async {
          reads++;
          throw const PortfolioApiException('Offline');
        },
      ),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(profiles, 1);
    expect(reads, 1);
  });
}
