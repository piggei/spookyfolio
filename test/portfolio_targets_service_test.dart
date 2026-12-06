import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_targets_calculator.dart';
import 'package:spookyfolio/portfolio_targets_service.dart';

const firstAccount = '11111111-1111-1111-1111-111111111111';
const secondAccount = '22222222-2222-2222-2222-222222222222';

GhostfolioProfile makeProfile({
  String id = 'user',
  String currency = 'EUR',
  double tolerance = 0.05,
  bool configured = true,
  bool restricted = false,
  bool values = true,
  bool accounts = true,
}) => GhostfolioProfile.fromJson({
  'id': id,
  'scopes': [if (values) 'portfolio:read:values', if (accounts) 'account:read'],
  'settings': <String, dynamic>{
    'baseCurrency': currency,
    'isRestrictedView': restricted,
    if (configured)
      'portfolioTargets': <String, dynamic>{
        'version': 1,
        'activeProfileId': 'global',
        'profiles': [
          <String, dynamic>{
            'id': 'global',
            'name': 'Moderate',
            'tolerance': tolerance,
            'allocations': <String, dynamic>{
              'EQUITY': 0.6,
              'FIXED_INCOME': 0.4,
            },
          },
        ],
      },
  },
});

PortfolioSnapshot makeSnapshot({
  double equity = 600,
  double bonds = 400,
  double cash = 0,
  bool hasError = false,
}) => PortfolioSnapshot.fromJson({
  'hasError': hasError,
  'holdings': [
    {
      'assetProfile': {'symbol': 'STOCK', 'assetClass': 'EQUITY'},
      'valueInBaseCurrency': equity,
      'quantity': equity,
    },
    {
      'assetProfile': {'symbol': 'BOND', 'assetClass': 'FIXED_INCOME'},
      'valueInBaseCurrency': bonds,
      'quantity': bonds,
    },
  ],
  'accounts': {
    firstAccount: {
      'balance': cash,
      'currency': 'EUR',
      'valueInBaseCurrency': equity + bonds + cash,
    },
  },
  'summary': {
    'accountCashInBaseCurrency': cash,
    'filteredValueInBaseCurrency': equity + bonds,
    'liabilitiesInBaseCurrency': 0,
  },
});

class FakeTargetsClient extends PortfolioClient {
  FakeTargetsClient({
    required this.profiles,
    List<PortfolioSnapshot>? snapshots,
    this.catalog = const [
      PortfolioAccount(id: firstAccount, name: 'Broker', currency: 'EUR'),
      PortfolioAccount(
        id: secondAccount,
        name: 'Excluded',
        currency: 'USD',
        excludedFromAnalysis: true,
      ),
    ],
  }) : snapshots = snapshots ?? [makeSnapshot()];

  final List<GhostfolioProfile> profiles;
  final List<PortfolioSnapshot> snapshots;
  final List<PortfolioAccount> catalog;

  int profileReads = 0;
  int catalogReads = 0;
  int globalReads = 0;
  final List<String> accountReads = [];

  int? failProfileAt;
  bool failDetails = false;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    final index = profileReads++;

    if (failProfileAt == profileReads) {
      throw const PortfolioApiException('Profile failed');
    }

    return profiles[index < profiles.length ? index : profiles.length - 1];
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogReads++;
    return PortfolioAccountsCatalog(catalog);
  }

  PortfolioSnapshot nextSnapshot() {
    if (failDetails) {
      throw const PortfolioApiException('Details failed');
    }

    final index = globalReads + accountReads.length - 1;

    return snapshots[index < snapshots.length ? index : snapshots.length - 1];
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    globalReads++;
    return nextSnapshot();
  }

  @override
  Future<PortfolioSnapshot> getDetailsForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    accountReads.add(accountId);
    return nextSnapshot();
  }
}

class DeferredTargetsClient extends FakeTargetsClient {
  DeferredTargetsClient({required this.stage})
    : super(profiles: [makeProfile()]);

  final String stage;
  final entered = Completer<void>();
  final release = Completer<void>();

  Future<void> pause(String currentStage) async {
    if (stage != currentStage) return;
    entered.complete();
    await release.future;
  }

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    final result = await super.getProfile(serverUrl: serverUrl, jwt: jwt);

    await pause(profileReads == 1 ? 'initial profile' : 'final profile');

    return result;
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    final result = await super.getAccountsCatalog(
      serverUrl: serverUrl,
      jwt: jwt,
    );

    await pause('catalog');

    return result;
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    final result = await super.getDetails(serverUrl: serverUrl, jwt: jwt);

    await pause('details');

    return result;
  }
}

void main() {
  group('G02 obsolete Goals requests', () {
    for (final stage in [
      'initial profile',
      'catalog',
      'details',
      'final profile',
    ]) {
      test('invalidation during $stage stops publication', () async {
        final client = DeferredTargetsClient(stage: stage);
        var current = true;

        final request = PortfolioTargetsService(client).load(
          serverUrl: 'https://example.test',
          jwt: 'test',
          ensureCurrent: () {
            if (!current) {
              throw const PortfolioApiException('Goals read superseded');
            }
          },
        );

        final assertion = expectLater(
          request,
          throwsA(
            isA<PortfolioApiException>().having(
              (error) => error.message,
              'message',
              'Goals read superseded',
            ),
          ),
        );

        await client.entered.future;

        current = false;

        final profiles = client.profileReads;
        final catalogs = client.catalogReads;
        final details = client.globalReads;

        client.release.complete();

        await assertion;

        expect(client.profileReads, profiles);
        expect(client.catalogReads, catalogs);
        expect(client.globalReads, details);
        expect(client.accountReads, isEmpty);

        switch (stage) {
          case 'initial profile':
            expect(profiles, 1);
            expect(catalogs, 0);
            expect(details, 0);
          case 'catalog':
            expect(profiles, 1);
            expect(catalogs, 1);
            expect(details, 0);
          case 'details':
            expect(profiles, 1);
            expect(catalogs, 1);
            expect(details, 1);
          case 'final profile':
            expect(profiles, 2);
            expect(catalogs, 1);
            expect(details, 1);
        }
      });
    }

    test('already obsolete request performs no HTTP reads', () async {
      final client = FakeTargetsClient(profiles: [makeProfile()]);

      await expectLater(
        PortfolioTargetsService(client).load(
          serverUrl: 'https://example.test',
          jwt: 'test',
          ensureCurrent: () {
            throw const PortfolioApiException('Goals read superseded');
          },
        ),
        throwsA(isA<PortfolioApiException>()),
      );

      expect(client.profileReads, 0);
      expect(client.catalogReads, 0);
      expect(client.globalReads, 0);
      expect(client.accountReads, isEmpty);
    });
  });

  test('global Goals uses verified profile and eligible accounts', () async {
    final client = FakeTargetsClient(profiles: [makeProfile()]);

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.baseCurrency, 'EUR');
    expect(read.data.status, PortfolioTargetsReadStatus.ready);
    expect(read.data.result!.status, TargetAllocationStatus.ready);
    expect(read.data.result!.totalValue, 1000);
    expect(read.data.result!.totalDrift, 0);
    expect(read.data.accounts.map((account) => account.id), [firstAccount]);
    expect(read.data.accountId, isNull);
    expect(client.profileReads, 2);
    expect(client.catalogReads, 1);
    expect(client.globalReads, 1);
    expect(client.accountReads, isEmpty);
  });

  test('eligible account uses only its filtered snapshot', () async {
    final client = FakeTargetsClient(profiles: [makeProfile()]);

    final read = await PortfolioTargetsService(client).load(
      serverUrl: 'https://example.test',
      jwt: 'test',
      accountId: firstAccount,
    );

    expect(read.data.accountId, firstAccount);
    expect(client.accountReads, [firstAccount]);
    expect(client.globalReads, 0);
  });

  for (final accountId in [secondAccount, 'missing']) {
    test('ineligible account $accountId resets to global', () async {
      final client = FakeTargetsClient(profiles: [makeProfile()]);

      final read = await PortfolioTargetsService(client).load(
        serverUrl: 'https://example.test',
        jwt: 'test',
        accountId: accountId,
      );

      expect(read.data.accountId, isNull);
      expect(client.accountReads, isEmpty);
      expect(client.globalReads, 1);
    });
  }

  test('missing account scope prevents catalog and filtered reads', () async {
    final client = FakeTargetsClient(profiles: [makeProfile(accounts: false)]);

    final read = await PortfolioTargetsService(client).load(
      serverUrl: 'https://example.test',
      jwt: 'test',
      accountId: firstAccount,
    );

    expect(read.data.accounts, isEmpty);
    expect(read.data.accountId, isNull);
    expect(client.catalogReads, 0);
    expect(client.accountReads, isEmpty);
    expect(client.globalReads, 1);
  });

  for (final restricted in [true, false]) {
    test('financial read denied: restricted=$restricted', () async {
      final client = FakeTargetsClient(
        profiles: [makeProfile(restricted: restricted, values: restricted)],
      );

      final read = await PortfolioTargetsService(client)
          .load(serverUrl: 'https://example.test', jwt: 'test');

      expect(read.data.status, PortfolioTargetsReadStatus.restricted);
      expect(read.data.result, isNull);
      expect(read.data.target, isNull);
      expect(client.catalogReads, 0);
      expect(client.globalReads, 0);
      expect(client.accountReads, isEmpty);
    });
  }

  test('unconfigured target performs no financial requests', () async {
    final client = FakeTargetsClient(
      profiles: [makeProfile(configured: false)],
    );

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.data.status, PortfolioTargetsReadStatus.notConfigured);
    expect(client.catalogReads, 0);
    expect(client.globalReads, 0);
  });

  test('currency change discards first financial snapshot', () async {
    final client = FakeTargetsClient(
      profiles: [
        makeProfile(),
        makeProfile(currency: 'USD'),
      ],
      snapshots: [makeSnapshot(), makeSnapshot(equity: 1200, bonds: 800)],
    );

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.baseCurrency, 'USD');
    expect(read.data.result!.totalValue, 2000);
    expect(client.profileReads, 4);
    expect(client.globalReads, 2);
  });

  test('tolerance change recomputes comparison', () async {
    final client = FakeTargetsClient(
      profiles: [makeProfile(), makeProfile(tolerance: 0.15)],
      snapshots: [makeSnapshot(equity: 700, bonds: 300)],
    );

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.data.target!.tolerance, 0.15);
    expect(read.data.result!.outOfToleranceCount, 0);
    expect(client.globalReads, 2);
    expect(client.profileReads, 4);
  });

  test('target removal discards financial results', () async {
    final client = FakeTargetsClient(
      profiles: [makeProfile(), makeProfile(configured: false)],
    );

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.data.status, PortfolioTargetsReadStatus.notConfigured);
    expect(read.data.result, isNull);
    expect(client.globalReads, 1);
    expect(client.profileReads, 4);
  });

  test('revoked values scope discards financial results', () async {
    final client = FakeTargetsClient(
      profiles: [makeProfile(), makeProfile(values: false)],
    );

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.data.status, PortfolioTargetsReadStatus.restricted);
    expect(read.data.result, isNull);
    expect(read.data.accounts, isEmpty);
    expect(client.globalReads, 1);
  });

  test('revoked account scope discards filtered result', () async {
    final client = FakeTargetsClient(
      profiles: [makeProfile(), makeProfile(accounts: false)],
    );

    final read = await PortfolioTargetsService(client).load(
      serverUrl: 'https://example.test',
      jwt: 'test',
      accountId: firstAccount,
    );

    expect(read.data.accountId, isNull);
    expect(read.data.accounts, isEmpty);
    expect(client.accountReads, [firstAccount]);
    expect(client.globalReads, 1);
    expect(client.catalogReads, 1);
  });

  test('identity change rejects financial result', () async {
    final client = FakeTargetsClient(
      profiles: [
        makeProfile(),
        makeProfile(id: 'another-user'),
      ],
    );

    await expectLater(
      PortfolioTargetsService(client)
          .load(serverUrl: 'https://example.test', jwt: 'test'),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(client.globalReads, 1);
    expect(client.profileReads, 2);
  });

  test('unstable target context stops after two attempts', () async {
    final client = FakeTargetsClient(
      profiles: [
        makeProfile(tolerance: 0.05),
        makeProfile(tolerance: 0.10),
        makeProfile(tolerance: 0.10),
        makeProfile(tolerance: 0.15),
      ],
    );

    await expectLater(
      PortfolioTargetsService(client)
          .load(serverUrl: 'https://example.test', jwt: 'test'),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(client.globalReads, 2);
    expect(client.profileReads, 4);
  });

  test('final profile failure prevents publication', () async {
    final client = FakeTargetsClient(profiles: [makeProfile()])
      ..failProfileAt = 2;

    await expectLater(
      PortfolioTargetsService(client)
          .load(serverUrl: 'https://example.test', jwt: 'test'),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(client.globalReads, 1);
  });

  test('financial API error propagates without retry', () async {
    final client = FakeTargetsClient(profiles: [makeProfile()])
      ..failDetails = true;

    await expectLater(
      PortfolioTargetsService(client)
          .load(serverUrl: 'https://example.test', jwt: 'test'),
      throwsA(isA<PortfolioApiException>()),
    );

    expect(client.globalReads, 1);
    expect(client.profileReads, 1);
  });

  test('backend valuation error suppresses comparison', () async {
    final client = FakeTargetsClient(
      profiles: [makeProfile()],
      snapshots: [makeSnapshot(hasError: true)],
    );

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.data.status, PortfolioTargetsReadStatus.valuationError);
    expect(read.data.result, isNull);
  });

  test('unsupported exposure remains explicit with backend error', () async {
    final client = FakeTargetsClient(
      profiles: [makeProfile()],
      snapshots: [makeSnapshot(cash: -100, hasError: true)],
    );

    final read = await PortfolioTargetsService(client)
        .load(serverUrl: 'https://example.test', jwt: 'test');

    expect(read.data.result!.status, TargetAllocationStatus.unsupported);
    expect(read.data.result!.rows, isEmpty);
  });

  test('exclusion tag is parsed by identity, not display name', () {
    final account = PortfolioAccount.fromJson({
      'id': firstAccount,
      'name': 'Broker',
      'currency': 'EUR',
      'tags': [
        {
          'id': 'f2e868af-8333-459f-b161-cbc6544c24bd',
          'name': 'Localized label',
        },
      ],
    });

    expect(account.excludedFromAnalysis, isTrue);
  });

  test('missing account tags preserve standard compatibility', () {
    final account = PortfolioAccount.fromJson({
      'id': firstAccount,
      'name': 'Broker',
      'currency': 'EUR',
    });

    expect(account.excludedFromAnalysis, isFalse);
  });
}
