import 'package:spookyfolio/app_localization_delegates.dart';

import 'support/ui_layout_checks.dart' show revealReviewControl;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/app_version_title.dart';
import 'package:spookyfolio/return_chart.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/activity_models.dart';

class _FakePortfolioClient extends PortfolioClient {
  int profiles = 0;
  int details = 0;
  int catalogs = 0;
  int activities = 0;
  bool failProfile = false;
  bool failAccounts = false;
  bool failActivity = false;
  final ranges = <String?>[];

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogs++;
    if (failAccounts) throw const PortfolioApiException('Accounts failed');
    return const PortfolioAccountsCatalog([]);
  }

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    activities++;
    if (failActivity) throw const PortfolioApiException('Activity failed');
    return const ActivityBatch(activities: [], count: 0);
  }

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profiles++;
    if (failProfile) throw const PortfolioApiException("Profile failed");
    return const GhostfolioProfile(
      isRestrictedView: false,
      id: 'user-id',
      baseCurrency: 'EUR',
      performanceCalculationType: 'ROAI',
    );
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    details++;
    return const PortfolioSnapshot(holdings: []);
  }

  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async {
    ranges.add(range);
    return PortfolioHistory.fromJson({
      'performance': {
        'currentValueInBaseCurrency': 956.10,
        'netPerformanceWithCurrencyEffect': -34.23,
        'netPerformancePercentageWithCurrencyEffect': -0.0713,
      },
      'chart': [
        {
          'date': '2026-11-20',
          'value': null,
          'netPerformanceInPercentageWithCurrencyEffect': 0.05,
        },
        {
          'date': '2026-11-21',
          'value': null,
          'netPerformanceInPercentageWithCurrencyEffect': -0.0713,
        },
      ],
    });
  }
}

class _PaginatedActivityClient extends _FakePortfolioClient {
  final requestedOffsets = <int>[];

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    requestedOffsets.add(skip);

    if (skip >= 2) {
      return const ActivityBatch(activities: [], count: 2);
    }

    return ActivityBatch(
      activities: [
        PortfolioActivity(
          id: 'activity-$skip',
          date: DateTime.utc(2026, 11, 20 - skip),
          type: 'BUY',
          symbol: 'TEST',
          currency: 'EUR',
          quantity: 1,
          unitPrice: 10,
          value: 10,
        ),
      ],
      count: 2,
    );
  }
}

class _DelayedAccountFilterClient extends _FakePortfolioClient {
  static const accountId = '11111111-2222-3333-4444-555555555555';

  final filteredDetails = Completer<PortfolioSnapshot>();
  final failedDetails = Completer<PortfolioSnapshot>();
  bool failFirstFilteredRequest = false;
  int filteredRequests = 0;

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([
    PortfolioAccount(id: accountId, name: 'Test account', currency: 'EUR'),
  ]);

  @override
  Future<PortfolioSnapshot> getDetailsForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    filteredRequests++;
    expect(accountId, _DelayedAccountFilterClient.accountId);

    if (failFirstFilteredRequest && filteredRequests == 1) {
      return failedDetails.future;
    }

    return filteredDetails.future;
  }

  @override
  Future<PortfolioHistory> getHistoryForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    String? range,
  }) async => const PortfolioHistory([]);
}

class _DetailClient extends _FakePortfolioClient {
  static const account = PortfolioAccount(
    id: 'test-account',
    name: 'Brokerage',
    currency: 'EUR',
  );

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    details++;
    return const PortfolioSnapshot(
      holdings: [PortfolioHolding(symbol: 'EUR', name: 'EUR')],
    );
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogs++;
    return const PortfolioAccountsCatalog([account]);
  }

  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async => account;
}

class _FilteredActivityClient extends _DelayedAccountFilterClient {
  final activityAccounts = <String>[];

  @override
  Future<ActivityBatch> getActivitiesForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    int skip = 0,
    int take = 40,
  }) async {
    activityAccounts.add(accountId);
    return const ActivityBatch(activities: [], count: 0);
  }
}

class _InFlightClient extends _FakePortfolioClient {
  final oldProfile = Completer<GhostfolioProfile>();
  final detailSessions = <String>[];
  final historySessions = <String>[];

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) {
    if (jwt == 'old') return oldProfile.future;
    return super.getProfile(serverUrl: serverUrl, jwt: jwt);
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    detailSessions.add('$serverUrl|$jwt');
    return PortfolioSnapshot(
      holdings: [PortfolioHolding(symbol: jwt, name: jwt)],
    );
  }

  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async {
    historySessions.add('$serverUrl|$jwt');
    return const PortfolioHistory([]);
  }
}

Widget _app(
  PortfolioClient api, {
  String jwt = 'jwt-test',
  String server = 'https://ghostfol.io',
  bool isGhostfolioNg = false,
  ActivitySessionLease? sessionLease,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: MobileShell(
    serverUrl: server,
    jwt: jwt,
    isGhostfolioNg: isGhostfolioNg,
    sessionLease: sessionLease,
    client: api,
    onSignOut: () async {},
  ),
);

Future<void> _section(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('main-navigation')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('section-${name.toLowerCase()}')));
  await tester.pumpAndSettle();
}

Future<void> _destination(WidgetTester tester, String name) async {
  final destination = find.byKey(ValueKey('destination-${name.toLowerCase()}'));
  await tester.ensureVisible(destination);
  await tester.pumpAndSettle();
  await tester.tap(destination);
  await tester.pumpAndSettle();
}

Future<void> _refresh(WidgetTester tester) async {
  tester
      .state<RefreshIndicatorState>(
        find.byType(RefreshIndicator).hitTestable().last,
      )
      .show()
      .ignore();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

class _GestureRefreshClient extends _FakePortfolioClient {
  Completer<PortfolioAccountsCatalog>? pendingCatalog;
  Completer<PortfolioSnapshot>? pendingDetails;

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) {
    final pending = pendingCatalog;
    if (pending == null) {
      return super.getAccountsCatalog(serverUrl: serverUrl, jwt: jwt);
    }
    catalogs++;
    return pending.future;
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) {
    final pending = pendingDetails;
    if (pending == null) {
      return super.getDetails(serverUrl: serverUrl, jwt: jwt);
    }
    details++;
    return pending.future;
  }
}

class _CurrencyCatalogClient extends _FakePortfolioClient {
  String currency = 'EUR';
  double holdingsValue = 900;
  double dividends = 30;
  double interest = 15;

  Completer<PortfolioAccountsCatalog>? pendingCatalog;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profiles++;
    if (failProfile) {
      throw const PortfolioApiException('Profile failed');
    }

    return GhostfolioProfile(
      isRestrictedView: false,
      id: 'user-id',
      baseCurrency: currency,
      performanceCalculationType: 'ROAI',
    );
  }

  PortfolioAccountsCatalog catalog() => PortfolioAccountsCatalog([
    PortfolioAccount(
      id: '11111111-2222-3333-4444-555555555555',
      name: 'Currency account',
      currency: 'USD',
      balance: 500,
      value: holdingsValue,
      dividends: dividends,
      interest: interest,
    ),
  ]);

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogs++;
    if (failAccounts) {
      throw const PortfolioApiException('Accounts failed');
    }

    final pending = pendingCatalog;
    return pending == null ? catalog() : await pending.future;
  }
}

Future<void> _mountCurrencyAccounts(
  WidgetTester tester,
  _CurrencyCatalogClient api,
) async {
  tester.view.physicalSize = const Size(600, 1200);
  tester.view.devicePixelRatio = 1;

  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
  await _section(tester, 'Portfolio');
  await _destination(tester, 'Accounts');
}

Future<void> _startCurrencyCatalogRefresh(WidgetTester tester) async {
  tester
      .state<RefreshIndicatorState>(
        find.byKey(const ValueKey('accounts-pull-refresh')),
      )
      .show()
      .ignore();

  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('Accounts follows remote base currency', (tester) async {
    final api = _CurrencyCatalogClient();

    await _mountCurrencyAccounts(tester, api);

    expect(find.text('900.00 EUR'), findsOneWidget);
    expect(find.text('30.00 EUR'), findsOneWidget);
    expect(find.text('15.00 EUR'), findsOneWidget);
    expect(find.text('500.00 USD'), findsOneWidget);

    api.currency = 'GBP';
    api.holdingsValue = 800;
    api.dividends = 25;
    api.interest = 12;

    await _refresh(tester);

    expect(find.text('800.00 GBP'), findsOneWidget);
    expect(find.text('25.00 GBP'), findsOneWidget);
    expect(find.text('12.00 GBP'), findsOneWidget);
    expect(find.text('800.00 EUR'), findsNothing);
    expect(find.text('900.00 EUR'), findsNothing);
    expect(find.text('500.00 USD'), findsOneWidget);

    expect(api.catalogs, 2);
    // New context also rereads the shared snapshot (two observations).
    expect(api.profiles, 8);
    // Exactly one replacement snapshot; the verified catalog is reused.
    expect(api.details, 2);
    expect(api.activities, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Accounts preserves verified currency during refresh', (
    tester,
  ) async {
    final api = _CurrencyCatalogClient();

    await _mountCurrencyAccounts(tester, api);

    api.currency = 'GBP';
    api.holdingsValue = 800;

    final pending = Completer<PortfolioAccountsCatalog>();
    api.pendingCatalog = pending;

    await _startCurrencyCatalogRefresh(tester);

    expect(find.text('900.00 EUR'), findsOneWidget);
    expect(find.text('900.00 GBP'), findsNothing);
    expect(find.text('500.00 USD'), findsOneWidget);
    expect(api.catalogs, 2);

    api.pendingCatalog = null;
    pending.complete(api.catalog());

    await tester.pumpAndSettle();

    expect(find.text('800.00 GBP'), findsOneWidget);
    expect(find.text('900.00 EUR'), findsNothing);
    expect(find.text('500.00 USD'), findsOneWidget);
    // New context also rereads the shared snapshot (two observations).
    expect(api.profiles, 8);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Accounts retries after a mid-read currency change', (
    tester,
  ) async {
    final api = _CurrencyCatalogClient();

    await _mountCurrencyAccounts(tester, api);

    final pending = Completer<PortfolioAccountsCatalog>();
    api.pendingCatalog = pending;

    await _startCurrencyCatalogRefresh(tester);

    expect(api.catalogs, 2);

    api.holdingsValue = 9999;
    final discarded = api.catalog();

    api.currency = 'GBP';
    api.holdingsValue = 800;
    api.dividends = 25;
    api.interest = 12;
    api.pendingCatalog = null;

    pending.complete(discarded);

    await tester.pumpAndSettle();

    expect(api.catalogs, 3);
    // Initial snapshot 2 + catalog 2 + retried catalog 4 + new snapshot 2.
    expect(api.profiles, 10);
    // Exactly one replacement snapshot; the verified catalog is reused.
    expect(api.details, 2);

    expect(find.text('800.00 GBP'), findsOneWidget);
    expect(find.text('25.00 GBP'), findsOneWidget);
    expect(find.text('12.00 GBP'), findsOneWidget);
    expect(find.text('9,999.00 EUR'), findsNothing);
    expect(find.text('9,999.00 GBP'), findsNothing);
    expect(find.text('500.00 USD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Accounts rejects catalog after final profile failure', (
    tester,
  ) async {
    final api = _CurrencyCatalogClient();

    await _mountCurrencyAccounts(tester, api);

    final pending = Completer<PortfolioAccountsCatalog>();
    api.pendingCatalog = pending;

    await _startCurrencyCatalogRefresh(tester);

    api.failProfile = true;
    api.holdingsValue = 777;
    api.pendingCatalog = null;

    pending.complete(api.catalog());

    await tester.pumpAndSettle();

    expect(find.text('Could not load accounts.'), findsOneWidget);
    expect(find.text('777.00 EUR'), findsNothing);
    expect(find.text('777.00 GBP'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);

    api.failProfile = false;
    api.currency = 'GBP';
    api.holdingsValue = 800;

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('800.00 GBP'), findsOneWidget);
    expect(find.text('500.00 USD'), findsOneWidget);
    expect(api.catalogs, 3);
    // Exactly one replacement snapshot; the verified catalog is reused.
    expect(api.details, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Account selector reuses the verified currency catalog', (
    tester,
  ) async {
    final api = _CurrencyCatalogClient();

    await _mountCurrencyAccounts(tester, api);

    api.currency = 'GBP';
    api.holdingsValue = 800;

    await _refresh(tester);

    final profiles = api.profiles;
    final catalogs = api.catalogs;

    await tester.tap(find.byTooltip('Select account'));
    await tester.pumpAndSettle();

    expect(find.text('Select account'), findsOneWidget);
    expect(find.text('Currency account'), findsWidgets);

    expect(api.profiles, profiles);
    expect(api.catalogs, catalogs);

    Navigator.of(tester.element(find.text('Select account'))).pop();

    await tester.pumpAndSettle();

    expect(find.text('800.00 GBP'), findsOneWidget);
    expect(find.text('500.00 USD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final accounts in [true, false]) {
    testWidgets(
      '${accounts ? 'Accounts' : 'Holdings'} gesture recovers after failure',
      (tester) async {
        final api = _GestureRefreshClient();
        await tester.pumpWidget(_app(api));
        await tester.pumpAndSettle();
        await _section(tester, 'Portfolio');
        await _destination(tester, accounts ? 'Accounts' : 'Holdings');
        final catalog = Completer<PortfolioAccountsCatalog>();
        final details = Completer<PortfolioSnapshot>();
        if (accounts) {
          api.pendingCatalog = catalog;
        } else {
          api.pendingDetails = details;
        }
        await tester.drag(
          find.byKey(
            ValueKey(accounts ? 'accounts-overview-page' : 'holdings-page'),
          ),
          const Offset(0, 350),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(RefreshProgressIndicator), findsOneWidget);
        if (accounts) {
          catalog.completeError(const PortfolioApiException('Offline'));
          api.pendingCatalog = null;
        } else {
          details.completeError(const PortfolioApiException('Offline'));
          api.pendingDetails = null;
        }
        await tester.pumpAndSettle();
        expect(find.byType(RefreshProgressIndicator), findsNothing);
        expect(
          find.text(
            accounts
                ? 'Could not load accounts.'
                : 'Could not update portfolio data.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.text(accounts ? 'No accounts found.' : 'Holdings (0)'),
          findsOneWidget,
        );
        expect(api.catalogs, accounts ? 3 : 0);
        expect(api.details, accounts ? 1 : 3);
        expect(api.activities, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (destination, pageKey) in [
    ('overview', 'overview-page'),
    ('investedEarned', 'invested-earned-page'),
  ]) {
    testWidgets('dashboard pull-to-refresh reloads $destination', (
      tester,
    ) async {
      final api = _FakePortfolioClient();

      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await _section(tester, 'Dashboard');
      final navigation = find.byKey(ValueKey('destination-$destination'));

      expect(navigation, findsOneWidget);
      await tester.ensureVisible(navigation);
      await tester.tap(navigation);
      await tester.pumpAndSettle();

      expect(api.details, 1);

      final range = find.widgetWithText(ChoiceChip, 'YTD');
      await tester.ensureVisible(range);
      await tester.tap(range);
      await tester.pumpAndSettle();

      expect(api.details, 2);
      expect(api.ranges, ['max', 'ytd']);

      final page = find.byKey(ValueKey(pageKey));
      expect(page, findsOneWidget);

      final scrollable = find
          .descendant(
            of: page,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;

      final position = tester.state<ScrollableState>(scrollable).position;

      position.jumpTo(position.minScrollExtent);
      await tester.pumpAndSettle();

      expect(position.pixels, position.minScrollExtent);

      final bounds = tester.getRect(page);
      final gesture = await tester.startGesture(
        Offset(bounds.left + 25, bounds.top + 55),
      );

      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 35));
        await tester.pump(const Duration(milliseconds: 20));
      }

      await gesture.up();
      await tester.pumpAndSettle();

      expect(api.details, 3);
      expect(api.profiles, 6);
      expect(api.ranges, ['max', 'ytd', 'ytd']);
      expect(api.catalogs, 0);
      expect(api.activities, 0);
      expect(tester.widget<ChoiceChip>(range).selected, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Holdings gesture keeps content visible without overlay', (
    tester,
  ) async {
    final api = _GestureRefreshClient();

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    await _destination(tester, 'Holdings');

    final pending = Completer<PortfolioSnapshot>();
    api.pendingDetails = pending;

    await tester.drag(
      find.byKey(const ValueKey('holdings-page')),
      const Offset(0, 350),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(api.details, 2);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    expect(
      find.byKey(const ValueKey('holdings-page')).hitTestable(),
      findsOneWidget,
    );

    pending.complete(const PortfolioSnapshot(holdings: []));
    await tester.pumpAndSettle();

    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(api.details, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pull-to-refresh reloads only Accounts', (tester) async {
    final api = _FakePortfolioClient();

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    await _destination(tester, 'Accounts');

    expect(api.catalogs, 1);
    expect(api.details, 1);
    expect(find.text('No accounts found.'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('accounts-overview-page')),
      const Offset(0, 350),
    );
    await tester.pumpAndSettle();

    expect(api.catalogs, 2);
    expect(api.details, 1);
    expect(api.profiles, 6);
    expect(api.activities, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pull-to-refresh reloads the Holdings snapshot', (tester) async {
    final api = _FakePortfolioClient();

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    await _destination(tester, 'Holdings');

    expect(api.details, 1);
    expect(find.text('Holdings (0)'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('holdings-page')),
      const Offset(0, 350),
    );
    await tester.pumpAndSettle();

    expect(api.details, 2);
    expect(api.profiles, 4);
    expect(api.ranges, ['max', 'max']);
    expect(api.catalogs, 0);
    expect(api.activities, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Accounts gesture awaits the pending catalog request', (
    tester,
  ) async {
    final api = _GestureRefreshClient();

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    await _destination(tester, 'Accounts');

    final pending = Completer<PortfolioAccountsCatalog>();
    api.pendingCatalog = pending;

    await tester.drag(
      find.byKey(const ValueKey('accounts-overview-page')),
      const Offset(0, 350),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(api.catalogs, 2);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);

    pending.complete(
      const PortfolioAccountsCatalog([
        PortfolioAccount(
          id: 'refreshed-account',
          name: 'Updated account',
          currency: 'EUR',
        ),
      ]),
    );

    await tester.pumpAndSettle();

    expect(find.text('Updated account'), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(api.catalogs, 2);
    expect(api.details, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Holdings gesture awaits one shared snapshot request', (
    tester,
  ) async {
    final api = _GestureRefreshClient();

    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    await _destination(tester, 'Holdings');

    final pending = Completer<PortfolioSnapshot>();
    api.pendingDetails = pending;

    await tester.drag(
      find.byKey(const ValueKey('holdings-page')),
      const Offset(0, 350),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(api.details, 2);
    expect(api.profiles, 3);

    pending.complete(
      const PortfolioSnapshot(
        holdings: [
          PortfolioHolding(symbol: 'TEST', name: 'Updated holding', value: 150),
        ],
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Updated holding'), findsOneWidget);
    expect(api.details, 2);
    expect(api.profiles, 4);
    expect(api.ranges, ['max', 'max']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'AppBar preserves its title and opens the menu with the three-dot icon',
    (tester) async {
      await tester.pumpWidget(_app(_FakePortfolioClient()));
      await tester.pumpAndSettle();

      void expectAppBar() {
        final appBar = tester.widget<AppBar>(find.byType(AppBar));
        expect(appBar.title, isA<AppVersionTitle>());
        expect(find.textContaining('Spookyfolio'), findsOneWidget);
        expect(find.byType(TabBar), findsNothing);
        final trigger = find.byKey(const ValueKey('main-navigation'));
        final button = tester.widget<IconButton>(trigger);
        expect((button.icon as Icon).icon, Icons.more_vert);
        expect(
          find.descendant(
            of: find.byType(AppVersionTitle),
            matching: find.byType(TextButton),
          ),
          findsNothing,
        );
        expect(appBar.actions!.last, isA<MenuAnchor>());
        expect(find.byTooltip('Navigation menu'), findsOneWidget);
      }

      expectAppBar();
      expect(find.text('Dashboard'), findsNothing);
      await tester.tap(find.widgetWithIcon(IconButton, Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('section-dashboard')), findsOneWidget);
      expect(find.byKey(const ValueKey('section-portfolio')), findsOneWidget);
      expect(find.byKey(const ValueKey('section-settings')), findsOneWidget);
      expect(find.byKey(const ValueKey('refresh-navigation')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('section-portfolio')));
      await tester.pumpAndSettle();
      expectAppBar();
      expect(find.text('Portfolio'), findsNothing);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(
        bar.destinations.cast<NavigationDestination>().map(
          (destination) => destination.label,
        ),
        ['Holdings', 'Activity', 'Accounts'],
      );
      expect(
        bar.destinations.cast<NavigationDestination>().map(
          (destination) => (destination.icon as Icon).icon,
        ),
        [
          Icons.account_balance_wallet_outlined,
          Icons.swap_horiz,
          Icons.account_balance_outlined,
        ],
      );
      await _section(tester, 'Settings');
      expectAppBar();
      final settingsBar = tester.widget<NavigationBar>(
        find.byType(NavigationBar),
      );
      expect(
        settingsBar.destinations.cast<NavigationDestination>().map(
          (destination) => destination.label,
        ),
        ['Preferences', 'About'],
      );
      await _section(tester, 'Dashboard');
      expectAppBar();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(
        tester
            .widget<NavigationBar>(find.byType(NavigationBar))
            .destinations
            .cast<NavigationDestination>()
            .map((destination) => destination.label),
        ['Overview', 'Earnings', 'Allocations', 'Markets'],
      );
    },
  );

  testWidgets('dropdown lists implemented sections and marks selection', (
    tester,
  ) async {
    final api = _FakePortfolioClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('main-navigation')));
    await tester.pumpAndSettle();
    for (final name in ['dashboard', 'portfolio', 'settings']) {
      expect(find.byKey(ValueKey('section-$name')), findsOneWidget);
    }
    final selected = tester.widget<MenuItemButton>(
      find.byKey(const ValueKey('section-dashboard')),
    );
    expect(selected.trailingIcon, isNotNull);
    expect(find.text('Refresh'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('section-portfolio')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('holdings-page')), findsOneWidget);
    expect(find.text('Holdings'), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Activity'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('main-navigation')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MenuItemButton>(
            find.byKey(const ValueKey('section-portfolio')),
          )
          .trailingIcon,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('section-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Preferences'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    await _destination(tester, 'About');
    expect(find.byKey(const ValueKey('about-page')), findsOneWidget);
    await _destination(tester, 'Preferences');
    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    expect(api.profiles, 2);
    expect(api.details, 1);
    expect(api.catalogs, 0);
    expect(api.activities, 0);
  });

  testWidgets('secondary selection and swipes stay synchronized', (
    tester,
  ) async {
    final api = _FakePortfolioClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    final pages = find.byKey(const ValueKey('portfolio-swipe-pages'));
    await tester.drag(pages, const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-page')), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    await tester.drag(pages, const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('accounts-overview-page')),
      findsOneWidget,
    );
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    await _destination(tester, 'Holdings');
    expect(find.byKey(const ValueKey('holdings-page')), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await _section(tester, 'Settings');
    await tester.drag(
      find.byKey(const ValueKey('settings-swipe-pages')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('about-page')), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    await tester.drag(
      find.byKey(const ValueKey('settings-swipe-pages')),
      const Offset(600, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    expect(api.profiles, 4);
    expect(api.details, 1);
  });

  testWidgets('subsection follows finger before release', (tester) async {
    await tester.pumpWidget(_app(_FakePortfolioClient()));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    final pages = find.byKey(const ValueKey('portfolio-swipe-pages'));
    final gesture = await tester.startGesture(tester.getCenter(pages));
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump();
    final page = tester
        .widget<PageView>(
          find.descendant(of: pages, matching: find.byType(PageView)),
        )
        .controller!
        .page!;
    expect(page, greaterThan(0));
    expect(page, lessThan(1));
    await gesture.moveBy(const Offset(-500, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-page')), findsOneWidget);
  });

  testWidgets('Android Back restores previous section and subsection', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_FakePortfolioClient()));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    await _destination(tester, 'Activity');
    await _section(tester, 'Settings');
    await _destination(tester, 'About');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-page')), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    expect(
      tester
          .widget<PopScope>(
            find.byWidgetPredicate((widget) => widget is PopScope),
          )
          .canPop,
      isTrue,
    );
    await _section(tester, 'Portfolio');
    expect(find.byKey(const ValueKey('activity-page')), findsOneWidget);
    await _section(tester, 'Settings');
    expect(find.byKey(const ValueKey('about-page')), findsOneWidget);
  });

  testWidgets(
    'repeated section changes restore remembered subsections on Back',
    (tester) async {
      final api = _FakePortfolioClient();
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await _section(tester, 'Portfolio');
      await _destination(tester, 'Accounts');
      await _section(tester, 'Settings');
      await _destination(tester, 'About');
      await _section(tester, 'Portfolio');
      expect(
        find.byKey(const ValueKey('accounts-overview-page')),
        findsOneWidget,
      );
      await _destination(tester, 'Activity');
      // Selecting the current section must not add a Back entry.
      await _section(tester, 'Portfolio');
      await _section(tester, 'Settings');
      expect(find.byKey(const ValueKey('about-page')), findsOneWidget);
      await _destination(tester, 'Preferences');

      // Each section restores its latest subsection, including repeated history entries.
      for (final pageKey in [
        'activity-page',
        'settings-page',
        'activity-page',
        'overview-page',
      ]) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey(pageKey)), findsOneWidget);
      }
      expect(
        tester
            .widget<PopScope>(
              find.byWidgetPredicate((widget) => widget is PopScope),
            )
            .canPop,
        isTrue,
      );

      // Explicit Dashboard navigation clears history without clearing subsection choices.
      await _section(tester, 'Portfolio');
      expect(find.byKey(const ValueKey('activity-page')), findsOneWidget);
      await _section(tester, 'Settings');
      expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
      await _section(tester, 'Dashboard');
      expect(
        tester
            .widget<PopScope>(
              find.byWidgetPredicate((widget) => widget is PopScope),
            )
            .canPop,
        isTrue,
      );
      expect(api.profiles, 4);
      expect(api.catalogs, 1);
      expect(api.activities, 1);
    },
  );

  testWidgets(
    'Android Back closes dropdown before leaving the current section',
    (tester) async {
      await tester.pumpWidget(_app(_FakePortfolioClient()));
      await tester.pumpAndSettle();
      await _section(tester, 'Portfolio');
      await tester.tap(find.byKey(const ValueKey('main-navigation')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('section-dashboard')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('section-dashboard')), findsNothing);
      expect(find.byKey(const ValueKey('holdings-page')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    },
  );

  testWidgets('M5 range selector requests selected API range', (tester) async {
    final api = _FakePortfolioClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'YTD'));
    await tester.pumpAndSettle();
    expect(api.ranges, ['max', 'ytd']);
    await _section(tester, 'Portfolio');
    await _section(tester, 'Settings');
    await _section(tester, 'Dashboard');
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'YTD'))
          .selected,
      isTrue,
    );
    expect(api.ranges, ['max', 'ytd']);
    await _refresh(tester);
    expect(api.ranges, ['max', 'ytd', 'ytd']);
  });

  testWidgets('chart horizontal drag retains Dashboard', (tester) async {
    final api = _FakePortfolioClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    final chart = find.descendant(
      of: find.byType(InteractiveReturnChart),
      matching: find.byType(GestureDetector),
    );
    final rect = tester.getRect(chart);
    await tester.dragFrom(
      Offset(rect.left + 30, rect.center.dy),
      Offset(rect.width - 60, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    expect(find.byKey(const ValueKey('chart-selected-value')), findsOneWidget);
    expect(api.profiles, 2);
  });

  testWidgets('Activity pagination survives subsection and section changes', (
    tester,
  ) async {
    final api = _PaginatedActivityClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(api.requestedOffsets, isEmpty);
    await _section(tester, 'Portfolio');
    expect(api.requestedOffsets, isEmpty);
    expect(api.catalogs, 0);
    await _destination(tester, 'Activity');
    expect(api.requestedOffsets, [0]);
    await tester.tap(find.text('Load more (1 of 2)'));
    await tester.pumpAndSettle();
    expect(api.requestedOffsets, [0, 1]);
    expect(find.byType(ActivityCard), findsNWidgets(2));
    await _destination(tester, 'Holdings');
    await _destination(tester, 'Activity');
    await _section(tester, 'Dashboard');
    await _section(tester, 'Settings');
    await _section(tester, 'Portfolio');
    expect(api.requestedOffsets, [0, 1]);
    expect(find.byType(ActivityCard), findsNWidgets(2));
    expect(api.profiles, 2);
    expect(api.details, 1);
    await _refresh(tester);
    expect(api.requestedOffsets, [0, 1, 0]);
    expect(api.profiles, 2);
    expect(api.catalogs, 0);
  });

  testWidgets('pull-to-refresh targets only the active data source', (
    tester,
  ) async {
    final api = _FakePortfolioClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _refresh(tester);
    expect(api.profiles, 4);
    expect(api.catalogs, 0);
    expect(api.activities, 0);
    await _section(tester, 'Portfolio');
    await _destination(tester, 'Accounts');
    expect(api.catalogs, 1);
    await _refresh(tester);
    expect(api.catalogs, 2);
    expect(api.profiles, 8);
    await _destination(tester, 'Activity');
    expect(api.activities, 1);
    await _refresh(tester);
    expect(api.activities, 2);
    expect(api.catalogs, 2);
    expect(api.profiles, 8);
    await _destination(tester, 'Holdings');
    await _refresh(tester);
    expect(api.profiles, 10);
    expect(api.details, 3);
    expect(api.catalogs, 2);
    expect(api.activities, 2);
  });

  testWidgets('Settings does not offer an unrelated portfolio refresh', (
    tester,
  ) async {
    final api = _FakePortfolioClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Settings');
    await tester.tap(find.byKey(const ValueKey('main-navigation')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('refresh-navigation')), findsNothing);
    expect(api.profiles, 2);
    expect(api.catalogs, 0);
    expect(api.activities, 0);
  });

  for (final fails in [false, true]) {
    testWidgets(
      'account filter preserves Accounts during load and retry: $fails',
      (tester) async {
        final api = _DelayedAccountFilterClient()
          ..failFirstFilteredRequest = fails;
        await tester.pumpWidget(_app(api));
        await tester.pumpAndSettle();
        await _section(tester, 'Portfolio');
        await _destination(tester, 'Accounts');
        await tester.tap(find.byTooltip('Select account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Test account').last);
        await tester.pump();
        await tester.pump();
        expect(api.filteredRequests, 1);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          2,
        );
        if (fails) {
          api.failedDetails.completeError(
            const PortfolioApiException(
              'Simulated server error',
              statusCode: 500,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Could not update portfolio data.'), findsOneWidget);
          await tester.tap(find.text('Retry'));
          await tester.pump();
          expect(api.filteredRequests, 2);
        }
        api.filteredDetails.complete(const PortfolioSnapshot(holdings: []));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('accounts-overview-page')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          2,
        );
        await _section(tester, 'Dashboard');
        expect(find.text('Account: Test account'), findsOneWidget);
        await _refresh(tester);
        expect(api.filteredRequests, fails ? 3 : 2);
        await _section(tester, 'Portfolio');
        expect(
          find.byKey(const ValueKey('accounts-overview-page')),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('initial error and retry recover without resetting navigation', (
    tester,
  ) async {
    final api = _FakePortfolioClient()..failProfile = true;
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not load portfolio data. Check the server and connection.',
      ),
      findsOneWidget,
    );
    await _section(tester, 'Settings');
    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(api.profiles, 1);

    // Settings is independent of the failed portfolio request.
    api.failProfile = false;
    await _section(tester, 'Dashboard');
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    await _section(tester, 'Settings');
    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    expect(api.profiles, 3);
  });

  for (final accounts in [true, false]) {
    testWidgets(
      '${accounts ? "Accounts" : "Activity"} error retry stays local',
      (tester) async {
        final api = _FakePortfolioClient()
          ..failAccounts = accounts
          ..failActivity = !accounts;
        await tester.pumpWidget(_app(api));
        await tester.pumpAndSettle();
        await _section(tester, 'Portfolio');
        await _destination(tester, accounts ? 'Accounts' : 'Activity');
        expect(
          find.text(
            accounts
                ? 'Could not load accounts.'
                : 'Unable to load activities.',
          ),
          findsOneWidget,
        );
        api.failAccounts = false;
        api.failActivity = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            ValueKey(accounts ? 'accounts-overview-page' : 'activity-page'),
          ),
          findsOneWidget,
        );
        expect(api.profiles, accounts ? 5 : 2);
        expect(accounts ? api.catalogs : api.activities, 2);
      },
    );
  }

  testWidgets('nested Holding and Account Back restore their subsection', (
    tester,
  ) async {
    final api = _DetailClient();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    await tester.tap(find.byKey(const ValueKey('holding-EUR')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('holding-cash-page')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('holdings-page')), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await _destination(tester, 'Accounts');
    await tester.tap(find.text('Brokerage'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('account-detail-overview')),
      findsOneWidget,
    );
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('accounts-overview-page')),
      findsOneWidget,
    );
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    // Initial Holding now verifies its context too, without another portfolio read.
    expect(api.profiles, 8);
    expect(api.catalogs, 1);
  });

  testWidgets(
    'account filter follows Activity refresh and resets on session change',
    (tester) async {
      final api = _FilteredActivityClient();
      api.filteredDetails.complete(const PortfolioSnapshot(holdings: []));
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test account'));
      await tester.pumpAndSettle();
      await _section(tester, 'Portfolio');
      await _destination(tester, 'Activity');
      await _refresh(tester);
      expect(api.activityAccounts, [
        _DelayedAccountFilterClient.accountId,
        _DelayedAccountFilterClient.accountId,
      ]);
      await _section(tester, 'Settings');
      await _section(tester, 'Portfolio');
      expect(api.activityAccounts.length, 2);
      await _section(tester, 'Dashboard');
      expect(find.text('Account: Test account'), findsOneWidget);
      await tester.pumpWidget(_app(api, jwt: 'new-session'));
      await tester.pumpAndSettle();
      expect(find.text('Account: Test account'), findsNothing);
      expect(api.details, 2);
      await _section(tester, 'Portfolio');
      await _destination(tester, 'Activity');
      expect(api.activities, 1);
      expect(api.activityAccounts.length, 2);
    },
  );

  for (final overlay in [
    'menu',
    'account selector',
    'holding detail',
    'account detail',
  ]) {
    testWidgets('session change dismisses old $overlay', (tester) async {
      final api = _DetailClient();
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      if (overlay == 'menu') {
        await tester.tap(find.byKey(const ValueKey('main-navigation')));
      } else if (overlay == 'account selector') {
        await tester.tap(find.byTooltip('Select account'));
      } else {
        await _section(tester, 'Portfolio');
        if (overlay == 'holding detail') {
          await tester.tap(find.byKey(const ValueKey('holding-EUR')));
        } else {
          await _destination(tester, 'Accounts');
          await tester.tap(find.text('Brokerage'));
        }
      }
      await tester.pumpAndSettle();
      await tester.pumpWidget(_app(api, jwt: 'new-session'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
      expect(find.byKey(const ValueKey('section-dashboard')), findsNothing);
      expect(find.text('Brokerage'), findsNothing);
      expect(find.byKey(const ValueKey('holding-cash-page')), findsNothing);
      expect(
        find.byKey(const ValueKey('account-detail-overview')),
        findsNothing,
      );
      expect(
        api.profiles,
        overlay == 'account detail'
            ? 8
            : overlay == 'account selector' || overlay == 'holding detail'
            ? 6
            : 4,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'late old-session response cannot overwrite new snapshot or mix credentials',
    (tester) async {
      final api = _InFlightClient();
      await tester.pumpWidget(_app(api, jwt: 'old'));
      await tester.pump();
      await tester.pumpWidget(
        _app(api, jwt: 'new', server: 'https://new.example'),
      );
      await tester.pumpAndSettle();
      await _section(tester, 'Portfolio');
      expect(find.byKey(const ValueKey('holding-new')), findsOneWidget);
      api.oldProfile.complete(
        const GhostfolioProfile(
          isRestrictedView: false,
          id: 'old-user',
          baseCurrency: 'USD',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('holding-new')), findsOneWidget);
      expect(find.byKey(const ValueKey('holding-old')), findsNothing);
      // A late profile from a replaced session must not even start
      // subsequent financial requests with the obsolete credentials.
      expect(api.detailSessions, ['https://new.example|new']);
      expect(api.historySessions, ['https://new.example|new']);
    },
  );

  testWidgets('bottom navigation and title fit a narrow smartphone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(_FakePortfolioClient()));
    await tester.pumpAndSettle();
    await _section(tester, 'Portfolio');
    final bar = find.byType(NavigationBar);
    expect(find.byType(TabBar), findsNothing);
    expect(tester.getRect(bar).bottom, 640);
    expect(tester.getRect(bar).top, greaterThan(500));
    expect(find.byType(AppVersionTitle), findsOneWidget);
    await _destination(tester, 'Activity');
    expect(find.byKey(const ValueKey('activity-page')), findsOneWidget);
    await _section(tester, 'Settings');
    await _destination(tester, 'About');
    expect(tester.takeException(), isNull);
  });

  for (final changeServer in [false, true]) {
    testWidgets(
      'session ${changeServer ? "server" : "JWT"} resets navigation and pagination',
      (tester) async {
        final api = _PaginatedActivityClient();
        await tester.pumpWidget(_app(api));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'YTD'));
        await tester.pumpAndSettle();
        await _section(tester, 'Portfolio');
        await _destination(tester, 'Activity');
        await tester.tap(find.text('Load more (1 of 2)'));
        await tester.pumpAndSettle();
        final oldState = tester.state(find.byType(ActivityFeed));
        await tester.pumpWidget(
          _app(
            api,
            jwt: changeServer ? 'jwt-test' : 'new-jwt',
            server: changeServer
                ? 'https://new.example'
                : 'https://ghostfol.io',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'MAX'))
              .selected,
          isTrue,
        );
        expect(
          tester
              .widget<PopScope>(
                find.byWidgetPredicate((widget) => widget is PopScope),
              )
              .canPop,
          isTrue,
        );
        expect(api.ranges, ['max', 'ytd', 'max']);
        await _section(tester, 'Portfolio');
        expect(find.byKey(const ValueKey('holdings-page')), findsOneWidget);
        await _destination(tester, 'Activity');
        expect(tester.state(find.byType(ActivityFeed)), isNot(same(oldState)));
        expect(api.requestedOffsets, [0, 1, 0]);
        expect(find.byType(ActivityCard), findsOneWidget);
      },
    );
  }

  testWidgets('backend edition propagates through session changes', (
    tester,
  ) async {
    final api = _FakePortfolioClient();

    Future<void> mount({
      required String server,
      required String jwt,
      required bool isNg,
    }) async {
      await tester.pumpWidget(
        _app(api, server: server, jwt: jwt, isGhostfolioNg: isNg),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openEditorAndCheck(bool expectedNg) async {
      await _section(tester, 'Portfolio');
      await _destination(tester, 'Activity');

      final feed = tester.widget<ActivityFeed>(find.byType(ActivityFeed));

      expect(feed.isGhostfolioNg, expectedNg);

      await tester.tap(find.byKey(const ValueKey('add-activity')));
      await tester.pumpAndSettle();

      final editor = tester.widget<ActivityEditorPage>(
        find.byType(ActivityEditorPage),
      );

      expect(editor.isGhostfolioNg, expectedNg);
      expect(find.text('New activity'), findsOneWidget);
    }

    await mount(server: 'https://ng.example', jwt: 'ng-session', isNg: true);
    await openEditorAndCheck(true);

    // Replacing the session must dismiss the previous editor.
    await mount(
      server: 'https://standard.example',
      jwt: 'standard-session',
      isNg: false,
    );

    expect(find.byType(ActivityEditorPage), findsNothing);
    await openEditorAndCheck(false);

    // Changing back to NG must not retain standard capabilities.
    await mount(
      server: 'https://ng.example',
      jwt: 'new-ng-session',
      isNg: true,
    );

    expect(find.byType(ActivityEditorPage), findsNothing);
    await openEditorAndCheck(true);

    // JWT renewal on the same server preserves the detected edition.
    await mount(
      server: 'https://ng.example',
      jwt: 'renewed-ng-session',
      isNg: true,
    );

    expect(find.byType(ActivityEditorPage), findsNothing);
    await openEditorAndCheck(true);
  });

  testWidgets('same lease preserves editor across rebuild', (tester) async {
    final api = _FakePortfolioClient();
    final lease = ActivitySessionLease();

    await tester.pumpWidget(_app(api, sessionLease: lease));
    await tester.pumpAndSettle();

    await _section(tester, 'Portfolio');
    await _destination(tester, 'Activity');

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsOneWidget);

    await tester.pumpWidget(_app(api, sessionLease: lease));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsOneWidget);
    expect(lease.isValid, isTrue);
  });

  testWidgets('same credentials with different lease reset editor', (
    tester,
  ) async {
    final api = _FakePortfolioClient();
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();

    await tester.pumpWidget(_app(api, sessionLease: oldLease));
    await tester.pumpAndSettle();

    await _section(tester, 'Portfolio');
    await _destination(tester, 'Activity');

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

    final editor = tester.widget<ActivityEditorPage>(
      find.byType(ActivityEditorPage),
    );

    expect(identical(editor.sessionLease, oldLease), isTrue);

    // SessionGate owns lease invalidation.
    oldLease.invalidate();

    await tester.pumpWidget(_app(api, sessionLease: newLease));
    await tester.pumpAndSettle();

    expect(oldLease.isValid, isFalse);
    expect(newLease.isValid, isTrue);
    expect(find.byType(ActivityEditorPage), findsNothing);

    await _section(tester, 'Portfolio');
    await _destination(tester, 'Activity');

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

    final newEditor = tester.widget<ActivityEditorPage>(
      find.byType(ActivityEditorPage),
    );

    expect(identical(newEditor.sessionLease, newLease), isTrue);
  });

  testWidgets('lease replacement dismisses open activity review', (
    tester,
  ) async {
    final api = _FakePortfolioClient();
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();

    await tester.pumpWidget(_app(api, sessionLease: oldLease));
    await tester.pumpAndSettle();

    await _section(tester, 'Portfolio');
    await _destination(tester, 'Activity');

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsOneWidget);

    final editor = tester.widget<ActivityEditorPage>(
      find.byType(ActivityEditorPage),
    );

    expect(identical(editor.sessionLease, oldLease), isTrue);

    // Select a manual activity, avoiding instrument lookup.
    await tester.tap(find.text('BUY').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FEE').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Stamp duty',
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '2.50',
    );

    await tester.scrollUntilVisible(
      find.text('Review activity'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ActivityEditorPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.tap(find.text('Review activity'));
    await tester.pumpAndSettle();

    final flow = tester.widget<ActivityCreateFlow>(
      find.byType(ActivityCreateFlow),
    );

    expect(identical(flow.sessionLease, oldLease), isTrue);
    expect(flow.payload['fee'], 2.5);
    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    expect(find.byKey(const ValueKey('activity-create-save')), findsOneWidget);

    // Simulate SessionGate replacing the authenticated session.
    oldLease.invalidate();

    await tester.pumpWidget(_app(api, sessionLease: newLease));
    await tester.pumpAndSettle();

    expect(oldLease.isValid, isFalse);
    expect(newLease.isValid, isTrue);

    expect(find.byType(ActivityCreateFlow), findsNothing);
    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
