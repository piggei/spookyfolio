import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/accounts_page.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/allocations_page.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/invested_earned_chart.dart';

import 'support/local_map_bundle.dart';

const accountId = '11111111-2222-4333-8444-555555555555';

class ContextApi extends PortfolioClient {
  String currency = 'EUR', method = 'ROAI';
  bool historyFailure = false;
  bool detailsFailure = false;
  bool restricted = false;
  final profileCurrencies = <String>[];
  final profileRestrictions = <bool>[];
  int get portfolioValue => currency == 'USD'
      ? 2000
      : currency == 'GBP'
      ? 3000
      : 1000;
  int profiles = 0,
      details = 0,
      allocations = 0,
      catalogs = 0,
      histories = 0,
      activities = 0;
  final filters = <String?>[];
  final ranges = <String?>[];
  Completer<PortfolioAccountsCatalog>? pendingCatalog;
  Completer<PortfolioSnapshot>? pendingAllocation;
  Completer<PortfolioHistory>? pendingHistory;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profiles++;
    return GhostfolioProfile(
      id: jwt,
      baseCurrency: profileCurrencies.isEmpty
          ? currency
          : profileCurrencies.removeAt(0),
      performanceCalculationType: method,
      isRestrictedView: profileRestrictions.isEmpty
          ? restricted
          : profileRestrictions.removeAt(0),
    );
  }

  PortfolioSnapshot snapshot() => const PortfolioSnapshot(
    holdings: [
      PortfolioHolding(
        symbol: 'ETF',
        name: 'ETF fund',
        dataSource: 'YAHOO',
        value: 1000,
        allocation: .5,
      ),
    ],
  );
  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    details++;
    if (detailsFailure) {
      throw const PortfolioApiException('Details unavailable');
    }
    return snapshot();
  }

  @override
  Future<PortfolioSnapshot> getDetailsForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    filters.add(accountId);
    return getDetails(serverUrl: serverUrl, jwt: jwt);
  }

  @override
  Future<PortfolioSnapshot> getAllocationDetails({
    required String serverUrl,
    required String jwt,
    String? accountId,
    bool withMarkets = true,
  }) async {
    allocations++;
    if (detailsFailure) {
      throw const PortfolioApiException('Details unavailable');
    }
    filters.add(accountId);
    return pendingAllocation?.future ?? snapshot();
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogs++;
    return pendingCatalog?.future ??
        const PortfolioAccountsCatalog([
          PortfolioAccount(
            id: accountId,
            name: 'Brokerage',
            currency: 'GBP',
            balance: 50,
            value: 900,
          ),
        ]);
  }

  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async {
    histories++;
    ranges.add(range);
    if (historyFailure) {
      throw const PortfolioApiException('History unavailable');
    }
    return pendingHistory?.future ??
        PortfolioHistory.fromJson({
          'performance': {'currentValueInBaseCurrency': portfolioValue},
          'chart': [
            {
              'date': '2026-01-01',
              'totalInvestmentValueWithCurrencyEffect': 100,
              'valueWithCurrencyEffect': 110,
            },
            {
              'date': '2026-01-02',
              'totalInvestmentValueWithCurrencyEffect': 100,
              'valueWithCurrencyEffect': 120,
            },
          ],
        });
  }

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    activities++;
    return const ActivityBatch(activities: [], count: 0);
  }

  @override
  Future<PortfolioHistory> getHistoryForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    String? range,
  }) {
    filters.add(accountId);
    return getHistory(serverUrl: serverUrl, jwt: jwt, range: range);
  }
}

Widget app(ContextApi api, {String jwt = 'session'}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: DefaultAssetBundle(
    bundle: LocalMapBundle(),
    child: MobileShell(
      serverUrl: 'https://test.invalid',
      jwt: jwt,
      client: api,
      onSignOut: () async {},
    ),
  ),
);
Future<void> mount(WidgetTester tester, ContextApi api) async {
  tester.view.physicalSize = const Size(600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(app(api));
  await tester.pumpAndSettle();
}

Future<void> section(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('main-navigation')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('section-$name')));
  await tester.pumpAndSettle();
}

Future<void> destination(WidgetTester tester, String name) async {
  await section(
    tester,
    name == 'accounts' || name == 'holdings' ? 'portfolio' : 'dashboard',
  );
  await tester.tap(find.byKey(ValueKey('destination-$name')));
  await tester.pumpAndSettle();
}

Future<void> refresh(
  WidgetTester tester,
  String name, {
  bool settle = true,
}) async {
  final key = name == 'accounts'
      ? 'accounts-pull-refresh'
      : name == 'allocations'
      ? null
      : name == 'overview'
      ? 'overview-pull-refresh'
      : 'invested-earned-pull-refresh';
  final finder = key == null
      ? find.descendant(
          of: find.byType(AllocationsPage),
          matching: find.byType(RefreshIndicator),
        )
      : find.byKey(ValueKey(key));
  tester.state<RefreshIndicatorState>(finder).show().ignore();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  if (settle) await tester.pumpAndSettle();
}

Future<void> visitGroups(WidgetTester tester) async {
  for (final name in [
    'holdings',
    'accounts',
    'investedEarned',
    'allocations',
  ]) {
    await destination(tester, name);
  }
}

void main() {
  testWidgets('transient context instability recovers without manual retry', (
    tester,
  ) async {
    final api = ContextApi()
      ..currency = 'GBP'
      ..profileCurrencies.addAll(['EUR', 'USD', 'EUR', 'USD']);
    await mount(tester, api);
    expect(api.profiles, 6);
    expect(api.details, 3);
    expect(api.histories, 3);
    expect(find.text('3,000.00 GBP'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('persistent context instability stops after three attempts', (
    tester,
  ) async {
    final api = ContextApi()
      ..profileCurrencies.addAll(['EUR', 'USD', 'EUR', 'USD', 'EUR', 'USD']);
    await mount(tester, api);
    expect(api.profiles, 6);
    expect(api.details, 3);
    expect(
      find.text(
        'Financial context changed during loading. Refresh and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(api.profiles, 6);
    expect(api.details, 3);
  });

  testWidgets('session replacement cancels a delayed context retry', (
    tester,
  ) async {
    final api = ContextApi()..profileCurrencies.addAll(['EUR', 'USD']);
    await tester.pumpWidget(app(api));
    await tester.pump();
    expect(api.profiles, 2);
    expect(api.details, 1);
    api.currency = 'GBP';
    await tester.pumpWidget(app(api, jwt: 'replacement'));
    await tester.pumpAndSettle();
    final count = api.profiles;
    await tester.pump(const Duration(seconds: 2));
    expect(count, 4);
    expect(api.profiles, count);
    expect(api.details, 2);
    expect(find.text('3,000.00 GBP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('authorization recovery tolerates a second transient change', (
    tester,
  ) async {
    final api = ContextApi()
      ..restricted = false
      ..profileRestrictions.addAll([false, true, false]);
    await mount(tester, api);
    expect(api.profiles, 5);
    expect(api.details, 2);
    expect(find.text('1,000.00 EUR'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('repeated authorization changes remain fail closed', (
    tester,
  ) async {
    final api = ContextApi()
      ..restricted = false
      ..profileRestrictions.addAll([false, true, false, true]);
    await mount(tester, api);
    expect(api.profiles, 4);
    expect(api.details, 1);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('1,000.00 EUR', skipOffstage: false), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    expect(api.profiles, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'observed restriction discards visited pages even if reload fails',
    (tester) async {
      final api = ContextApi()..restricted = false;
      await mount(tester, api);
      await destination(tester, 'holdings');
      expect(find.byKey(const ValueKey('holding-ETF')), findsOneWidget);
      expect(find.text('ETF fund'), findsWidgets);
      await destination(tester, 'accounts');
      expect(find.text('Brokerage'), findsOneWidget);
      await destination(tester, 'overview');

      api.restricted = true;
      api.detailsFailure = true;
      await refresh(tester, 'overview');

      expect(find.text('ETF fund', skipOffstage: false), findsNothing);
      expect(find.text('Brokerage', skipOffstage: false), findsNothing);
      expect(find.byType(AccountsPage, skipOffstage: false), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await section(tester, 'settings');
      expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    },
  );

  testWidgets('restriction invalidates an already open account selector', (
    tester,
  ) async {
    final api = ContextApi()..restricted = false;
    await mount(tester, api);
    await tester.tap(find.byTooltip('Select account'));
    await tester.pumpAndSettle();
    expect(find.text('Brokerage'), findsOneWidget);
    // Rebuild the shell read via its existing pull-to-refresh callback
    // while the selector is still open.
    api.restricted = true;
    api.detailsFailure = true;
    await refresh(tester, 'overview');
    expect(find.text('Brokerage', skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final source in [
    'accounts',
    'allocations',
    'overview',
    'investedEarned',
  ]) {
    for (final changeMethod in [false, true]) {
      testWidgets(
        '$source propagates ${changeMethod ? 'calculation method' : 'currency'} only on actual change',
        (tester) async {
          final api = ContextApi();
          await mount(tester, api);
          await visitGroups(tester);
          await destination(tester, source);
          var c = api.catalogs,
              a = api.allocations,
              h = api.histories,
              d = api.details;
          await refresh(tester, source);
          // Unchanged context: Accounts and Allocations remain strictly local.
          expect(api.catalogs - c, source == 'accounts' ? 1 : 0);
          expect(api.allocations - a, source == 'accounts' ? 0 : 1);
          expect(
            api.histories - h,
            source == 'overview' || source == 'investedEarned' ? 1 : 0,
          );
          expect(api.details, d);
          c = api.catalogs;
          a = api.allocations;
          h = api.histories;
          if (changeMethod) {
            api.method = 'TWR';
          } else {
            api.currency = 'USD';
          }
          await refresh(tester, source);
          // Exactly one new read of each visited group. Allocations details are
          // reused when that group detected the change; history must be reread.
          expect(api.catalogs - c, 1);
          expect(api.allocations - a, 1);
          expect(api.histories - h, 1);
          expect(api.details, d);
          expect(api.activities, 0);
          await destination(tester, 'overview');
          expect(
            find.text('${api.portfolioValue ~/ 1000},000.00 ${api.currency}'),
            findsOneWidget,
          );
          expect(
            find.textContaining('${api.method} incl. currency effect'),
            findsOneWidget,
          );
          await destination(tester, 'accounts');
          expect(
            tester
                .widget<AccountsPage>(find.byType(AccountsPage))
                .profile!
                .baseCurrency,
            api.currency,
          );
          expect(find.text('900.00 ${api.currency}'), findsOneWidget);
          await destination(tester, 'investedEarned');
          expect(
            tester
                .widget<InteractiveInvestedEarnedChart>(
                  find.byType(InteractiveInvestedEarnedChart),
                )
                .baseCurrency,
            api.currency,
          );
          expect(api.catalogs - c, 1);
          expect(api.allocations - a, 1);
          expect(api.histories - h, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'Accounts change does not eagerly load unvisited Allocations or Activity',
    (tester) async {
      final api = ContextApi();
      await mount(tester, api);
      await destination(tester, 'accounts');
      api.currency = 'USD';
      await refresh(tester, 'accounts');
      expect(api.allocations, 0);
      expect(api.activities, 0);
      expect(api.details, 2);
      expect(api.histories, 2);
      expect(api.catalogs, 2);
      await destination(tester, 'allocations');
      expect(api.allocations, 1);
      expect(api.histories, 2);
    },
  );
  testWidgets('Overview change does not load an unvisited catalog', (
    tester,
  ) async {
    final api = ContextApi();
    await mount(tester, api);
    api.currency = 'USD';
    await refresh(tester, 'overview');
    expect(api.catalogs, 0);
    expect(api.allocations, 0);
    expect(api.details, 2);
  });
  testWidgets(
    'Currency invalidation preserves account period and active destination',
    (tester) async {
      final api = ContextApi();
      await mount(tester, api);
      await tester.tap(find.widgetWithText(ChoiceChip, 'YTD'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Brokerage'));
      await tester.pumpAndSettle();
      await visitGroups(tester);
      api.currency = 'USD';
      await refresh(tester, 'allocations');
      expect(find.text('Account: Brokerage'), findsOneWidget);
      expect(api.ranges.last, 'ytd');
      expect(api.filters.every((id) => id == accountId), isTrue);
      await destination(tester, 'overview');
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'YTD'))
            .selected,
        isTrue,
      );
      expect(find.text('Account: Brokerage'), findsOneWidget);
    },
  );
  testWidgets(
    'Late catalog cannot restore old context or trigger retry requests',
    (tester) async {
      final api = ContextApi();
      await mount(tester, api);
      await destination(tester, 'accounts');
      final old = api.pendingCatalog = Completer<PortfolioAccountsCatalog>();
      await refresh(tester, 'accounts', settle: false);
      api.pendingCatalog = null;
      // A deliberately pending indicator keeps animating: bounded pumps model
      // real navigation without waiting for the old request to complete.
      await tester.tap(find.byKey(const ValueKey('main-navigation')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('section-dashboard')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('destination-overview')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      api.currency = 'USD';
      await refresh(tester, 'overview', settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final c = api.catalogs, p = api.profiles;
      old.complete(
        const PortfolioAccountsCatalog([
          PortfolioAccount(
            id: accountId,
            name: 'OLD',
            currency: 'EUR',
            value: 123,
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(api.catalogs, c);
      expect(api.profiles, p);
      await destination(tester, 'accounts');
      expect(find.text('OLD'), findsNothing);
      expect(find.text('900.00 USD'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Session replacement during context invalidation rejects old history',
    (tester) async {
      final api = ContextApi();
      await mount(tester, api);
      await destination(tester, 'accounts');
      api.currency = 'USD';
      final old = api.pendingHistory = Completer<PortfolioHistory>();
      await refresh(tester, 'accounts', settle: false);
      api.pendingHistory = null;
      api.currency = 'GBP';
      await tester.pumpWidget(app(api, jwt: 'new-session'));
      await tester.pumpAndSettle();
      final p = api.profiles;
      old.complete(
        PortfolioHistory.fromJson({
          'performance': {'currentValueInBaseCurrency': 999999},
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('3,000.00 GBP'), findsOneWidget);
      expect(find.textContaining('999,999'), findsNothing);
      expect(api.profiles, p);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'First Accounts visit reuses the already verified selector catalog',
    (tester) async {
      final api = ContextApi();
      await mount(tester, api);
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'All accounts'));
      await tester.pumpAndSettle();
      final profiles = api.profiles;
      expect(api.catalogs, 1);
      await destination(tester, 'accounts');
      expect(api.catalogs, 1);
      expect(api.profiles, profiles);
      expect(find.text('900.00 EUR'), findsOneWidget);
    },
  );
  testWidgets(
    'Accounts context change supersedes an overlapping allocation read without a retry cycle',
    (tester) async {
      final api = ContextApi();
      await mount(tester, api);
      await destination(tester, 'allocations');
      final old = api.pendingAllocation = Completer<PortfolioSnapshot>();
      await refresh(tester, 'allocations', settle: false);
      api.pendingAllocation = null;
      await tester.tap(find.byKey(const ValueKey('main-navigation')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('section-portfolio')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('destination-accounts')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // The page is created after the navigation animation and profile pair.
      // Await that observable condition, not an arbitrary extra HTTP call.
      for (
        var i = 0;
        i < 10 &&
            find
                .byKey(const ValueKey('accounts-pull-refresh'))
                .evaluate()
                .isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.byKey(const ValueKey('accounts-pull-refresh')),
        findsOneWidget,
      );
      api.currency = 'USD';
      await refresh(tester, 'accounts', settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final p = api.profiles;
      old.complete(api.snapshot());
      await tester.pumpAndSettle();
      expect(api.profiles, p);
      expect(api.allocations, 3);
      expect(api.histories, 2);
      expect(api.catalogs, 2);
      await destination(tester, 'allocations');
      expect(
        tester
            .widget<AllocationsContent>(find.byType(AllocationsContent))
            .baseCurrency,
        'USD',
      );
      expect(api.allocations, 3);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Incompatible Allocations never reuse history when the replacement history fails',
    (tester) async {
      final api = ContextApi();
      await mount(tester, api);
      await destination(tester, 'allocations');
      api.currency = 'USD';
      api.historyFailure = true;
      await refresh(tester, 'allocations');
      expect(
        tester
            .widget<AllocationsContent>(find.byType(AllocationsContent))
            .baseCurrency,
        'USD',
      );
      await destination(tester, 'overview');
      expect(find.text('Historical data unavailable'), findsOneWidget);
      expect(find.text('1,000.00 USD'), findsNothing);
      expect(find.text('1,000.00 EUR'), findsNothing);
      expect(api.histories, 2);
      expect(api.catalogs, 0);
      expect(api.activities, 0);
    },
  );
}
