import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_detail_page_test.dart' as fixture;

class RefreshAccounts extends fixture.FakeAccountClient {
  Completer<PortfolioAccount>? detailPending;
  Completer<PortfolioAccountsCatalog>? catalogPending;
  Completer<ActivityBatch>? summaryPending;
  Completer<PortfolioAccountBalances>? balancesPending;
  PortfolioAccount current = fixture.account;
  double allocation = 0.4;
  double fee = 1.25;
  int summaries = 0;
  final contexts = <String>[];
  PortfolioAccountBalances balances = const PortfolioAccountBalances([]);
  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    detailCalls++;
    contexts.add('detail:$jwt:$accountId');
    return detailPending?.future ?? Future.value(current);
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) {
    catalogCalls++;
    contexts.add('catalog:$jwt');
    return catalogPending?.future ??
        Future.value(
          PortfolioAccountsCatalog([
            PortfolioAccount(
              id: fixture.accountId,
              name: 'Brokerage',
              currency: 'USD',
              allocation: allocation,
            ),
          ]),
        );
  }

  @override
  Future<ActivityBatch> getActivitiesForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    int skip = 0,
    int take = 40,
  }) {
    expect(accountId, fixture.accountId);
    expect(take, 100);
    expect(skip, 0);
    summaries++;
    contexts.add('summary:$jwt:$accountId');
    return summaryPending?.future ?? Future.value(summary(fee));
  }

  @override
  Future<PortfolioAccountBalances> getAccountBalances({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    balanceCalls++;
    contexts.add('balances:$jwt:$accountId');
    return balancesPending?.future ?? Future.value(balances);
  }
}

ActivityBatch summary(double fee) => ActivityBatch(
  activities: [
    PortfolioActivity(
      id: 'buy',
      date: DateTime.utc(2026, 11, 28),
      type: 'BUY',
      accountId: fixture.accountId,
      feeInBaseCurrency: fee,
    ),
  ],
  count: 1,
);
Widget app(RefreshAccounts api, {String jwt = 'old'}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: AccountDetailPage(
    account: fixture.account,
    baseCurrency: 'EUR',
    serverUrl: fixture.serverUrl,
    jwt: jwt,
    client: api,
  ),
);
Future<void> mount(WidgetTester tester, RefreshAccounts api) async {
  tester.view.physicalSize = const Size(600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(app(api));
  await tester.pumpAndSettle();
}

Future<void> pull(WidgetTester tester, String key) async {
  final list = find.byKey(ValueKey(key));
  final scroll = find
      .descendant(of: list, matching: find.byType(Scrollable))
      .first;
  final position = tester.state<ScrollableState>(scroll).position;
  position.jumpTo(position.minScrollExtent);
  await tester.pump();
  final rect = tester.getRect(list);
  final gesture = await tester.startGesture(
    Offset(rect.left + 25, rect.top + 40),
  );
  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> openBalances(WidgetTester tester) async {
  await tester.tap(find.text('Balances'));
  await tester.pumpAndSettle();
}

class CurrencyRefreshAccounts extends RefreshAccounts {
  String currency = 'EUR';
  bool failProfile = false;
  int profileReads = 0;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profileReads++;
    if (failProfile) {
      throw const PortfolioApiException('Profile unavailable');
    }
    return GhostfolioProfile(id: 'test-user', baseCurrency: currency);
  }

  void setBalance(double converted) {
    balances = PortfolioAccountBalances([
      PortfolioAccountBalance(
        id: 'currency-test',
        accountId: fixture.accountId,
        date: DateTime.utc(2026, 11, 28),
        value: 100,
        valueInBaseCurrency: converted,
      ),
    ]);
  }
}

void main() {
  testWidgets('Balances refresh uses the newly verified base currency', (
    tester,
  ) async {
    final api = CurrencyRefreshAccounts()..setBalance(90);

    await mount(tester, api);
    expect(api.profileReads, 2);
    await openBalances(tester);
    expect(api.profileReads, 4);

    expect(find.text('90.00 EUR'), findsOneWidget);
    expect(find.text('100.00 USD'), findsOneWidget);

    api.currency = 'USD';
    api.setBalance(100);

    await pull(tester, 'account-detail-balances');
    await tester.pumpAndSettle();

    expect(find.text('90.00 EUR'), findsNothing);
    expect(find.text('100.00 USD'), findsNWidgets(2));
    expect(api.detailCalls, 1);
    expect(api.balanceCalls, 2);
    expect(api.profileReads, 6);
  });

  testWidgets('Balances preserves account currency across base changes', (
    tester,
  ) async {
    final api = CurrencyRefreshAccounts()..setBalance(90);

    await mount(tester, api);
    await openBalances(tester);

    api.currency = 'GBP';
    api.setBalance(80);

    await pull(tester, 'account-detail-balances');
    await tester.pumpAndSettle();

    expect(find.text('100.00 USD'), findsOneWidget);
    expect(find.text('80.00 GBP'), findsOneWidget);
    expect(find.text('80.00 EUR'), findsNothing);

    api.currency = 'EUR';
    api.setBalance(92);

    await pull(tester, 'account-detail-balances');
    await tester.pumpAndSettle();

    expect(find.text('92.00 EUR'), findsOneWidget);
    expect(find.text('80.00 GBP'), findsNothing);
    expect(find.text('100.00 USD'), findsOneWidget);
  });

  testWidgets('Balances retries when currency changes during a read', (
    tester,
  ) async {
    final api = CurrencyRefreshAccounts()..setBalance(90);

    await mount(tester, api);
    await openBalances(tester);

    final pending = api.balancesPending = Completer();

    await pull(tester, 'account-detail-balances');

    expect(api.balanceCalls, 2);

    api.currency = 'GBP';
    api.balancesPending = null;
    api.setBalance(80);

    pending.complete(
      PortfolioAccountBalances([
        PortfolioAccountBalance(
          id: 'discarded',
          accountId: fixture.accountId,
          date: DateTime.utc(2026, 11, 28),
          value: 100,
          valueInBaseCurrency: 999,
        ),
      ]),
    );

    await tester.pumpAndSettle();

    expect(api.balanceCalls, 3);
    expect(find.text('80.00 GBP'), findsOneWidget);
    expect(find.text('999.00 EUR'), findsNothing);
    expect(find.text('999.00 GBP'), findsNothing);
    expect(find.text('100.00 USD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Balances rejects unverified currency after a profile error', (
    tester,
  ) async {
    final api = CurrencyRefreshAccounts()..setBalance(90);

    await mount(tester, api);
    await openBalances(tester);

    final pending = api.balancesPending = Completer();

    await pull(tester, 'account-detail-balances');

    api.failProfile = true;
    api.balancesPending = null;
    api.setBalance(777);
    pending.complete(api.balances);

    await tester.pumpAndSettle();

    expect(
      find.text('Could not load account balance history.'),
      findsOneWidget,
    );
    expect(find.text('777.00 EUR'), findsNothing);
    expect(find.byType(RefreshProgressIndicator), findsNothing);

    api.failProfile = false;
    api.currency = 'GBP';
    api.setBalance(80);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('80.00 GBP'), findsOneWidget);
    expect(find.text('100.00 USD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Overview gesture waits for catalog detail and summary then publishes all values',
    (tester) async {
      final api = RefreshAccounts();
      await mount(tester, api);
      expect(api.balanceCalls, 0);
      expect(find.text('40.00%'), findsOneWidget);
      api.detailPending = Completer();
      api.catalogPending = Completer();
      api.summaryPending = Completer();
      await pull(tester, 'account-detail-overview');
      expect(api.detailCalls, 2);
      expect(api.catalogCalls, 1);
      expect(api.summaries, 2);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      api.detailPending!.complete(
        const PortfolioAccount(
          id: fixture.accountId,
          name: 'Updated account',
          currency: 'USD',
          balance: 1500,
          value: 7000,
          allocation: 1,
        ),
      );
      await tester.pump();
      expect(find.text('7,000.00 EUR'), findsNothing);
      api.catalogPending!.complete(
        const PortfolioAccountsCatalog([
          PortfolioAccount(
            id: fixture.accountId,
            name: 'Updated account',
            currency: 'USD',
            allocation: 0.7,
          ),
        ]),
      );
      await tester.pump();
      expect(find.text('40.00%'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      api.summaryPending!.complete(summary(3.75));
      await tester.pumpAndSettle();
      expect(find.text('70.00%'), findsOneWidget);
      expect(find.text('100.00%'), findsNothing);
      expect(find.text('7,000.00 EUR'), findsOneWidget);
      expect(find.text('1,500.00 USD'), findsOneWidget);
      expect(find.text('3.75 EUR'), findsOneWidget);
      expect(api.balanceCalls, 0);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Overview gesture failure does not publish partial data and Retry reloads bundle',
    (tester) async {
      final api = RefreshAccounts();
      await mount(tester, api);
      api.catalogPending = Completer();
      await pull(tester, 'account-detail-overview');
      api.catalogPending!.completeError(const PortfolioApiException('Offline'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load account details.'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      api.catalogPending = null;
      api.allocation = 0.8;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('80.00%'), findsOneWidget);
      expect(api.catalogCalls, 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Overview gesture discards old session bundle and completion after dispose',
    (tester) async {
      final api = RefreshAccounts();
      await mount(tester, api);
      final oldDetail = api.detailPending = Completer();
      final oldCatalog = api.catalogPending = Completer();
      final oldSummary = api.summaryPending = Completer();
      await pull(tester, 'account-detail-overview');
      api.detailPending = null;
      api.catalogPending = null;
      api.summaryPending = null;
      await tester.pumpWidget(app(api, jwt: 'new'));
      await tester.pumpAndSettle();
      oldDetail.complete(fixture.account);
      oldCatalog.complete(
        const PortfolioAccountsCatalog([
          PortfolioAccount(
            id: fixture.accountId,
            name: 'Old',
            currency: 'USD',
            allocation: 0.99,
          ),
        ]),
      );
      oldSummary.complete(summary(999));
      await tester.pumpAndSettle();
      expect(find.text('99.00%'), findsNothing);
      expect(find.text('999.00 EUR'), findsNothing);
      expect(find.text('40.00%'), findsOneWidget);
      final disposed = api.catalogPending = Completer();
      await pull(tester, 'account-detail-overview');
      await tester.pumpWidget(const SizedBox());
      disposed.complete(const PortfolioAccountsCatalog([fixture.account]));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Balances real gesture updates short and empty history only and keeps currencies/order',
    (tester) async {
      final api = RefreshAccounts();
      await mount(tester, api);
      await openBalances(tester);
      expect(find.text('No recorded balances.'), findsOneWidget);
      final details = api.detailCalls;
      final summaries = api.summaries;
      api.balancesPending = Completer();
      await pull(tester, 'account-detail-balances');
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      api.balancesPending!.complete(
        PortfolioAccountBalances([
          PortfolioAccountBalance(
            id: 'old',
            accountId: fixture.accountId,
            date: DateTime.utc(2026, 1, 1),
            value: 10,
            valueInBaseCurrency: 9,
          ),
          PortfolioAccountBalance(
            id: 'new',
            accountId: fixture.accountId,
            date: DateTime.utc(2026, 2, 1),
            value: 20,
            valueInBaseCurrency: 18,
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('20.00 USD'), findsOneWidget);
      expect(find.text('18.00 EUR'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('2/1/2026')).dy,
        lessThan(tester.getTopLeft(find.text('1/1/2026')).dy),
      );
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      api.balancesPending = null;
      await pull(tester, 'account-detail-balances');
      await tester.pumpAndSettle();
      expect(find.text('No recorded balances.'), findsOneWidget);
      expect(api.detailCalls, details);
      expect(api.summaries, summaries);
      expect(api.catalogCalls, 0);
      expect(
        api.contexts
            .where((c) => c.startsWith('balances:'))
            .every((c) => c == 'balances:old:${fixture.accountId}'),
        isTrue,
      );
    },
  );
  testWidgets('Balances gesture error stops indicator and Retry stays scoped', (
    tester,
  ) async {
    final api = RefreshAccounts();
    await mount(tester, api);
    await openBalances(tester);
    api.balancesPending = Completer();
    await pull(tester, 'account-detail-balances');
    api.balancesPending!.completeError(const PortfolioApiException('Offline'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load account balance history.'),
      findsOneWidget,
    );
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    api.balancesPending = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No recorded balances.'), findsOneWidget);
    expect(api.balanceCalls, 3);
    expect(api.detailCalls, 1);
    expect(api.catalogCalls, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Balances gesture ignores previous-session history', (
    tester,
  ) async {
    final api = RefreshAccounts();
    await mount(tester, api);
    await openBalances(tester);
    final old = api.balancesPending = Completer();
    await pull(tester, 'account-detail-balances');
    api.balancesPending = null;
    await tester.pumpWidget(app(api, jwt: 'new'));
    await tester.pumpAndSettle();
    await openBalances(tester);
    old.complete(
      PortfolioAccountBalances([
        PortfolioAccountBalance(
          id: 'old',
          accountId: fixture.accountId,
          date: DateTime.utc(2020),
          value: 999,
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('999.00 USD'), findsNothing);
    expect(find.text('No recorded balances.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
