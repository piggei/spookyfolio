import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/holding_detail.dart';
import 'package:spookyfolio/holding_detail_data.dart';
import 'package:spookyfolio/holding_transactions.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_detail_refresh_test.dart' show pull;

const position = PortfolioHolding(
  symbol: 'ETF',
  name: 'World ETF',
  dataSource: 'YAHOO',
  value: 1000,
  allocation: 0.4,
  netPerformancePercent: 0.1,
);
const cash = PortfolioHolding(
  symbol: 'EUR',
  name: 'EUR',
  dataSource: 'MANUAL',
  value: 1000,
  allocation: 0.4,
);
PortfolioSnapshot snapshot({bool cashOnly = false}) => PortfolioSnapshot(
  holdings: [
    PortfolioHolding(
      symbol: cashOnly ? 'EUR' : 'ETF',
      name: cashOnly ? 'EUR' : 'World ETF',
      dataSource: cashOnly ? 'MANUAL' : 'YAHOO',
      value: 2000,
      allocation: 0.75,
      netPerformancePercent: 0.2,
    ),
  ],
);
ActivityBatch batch(String marker, {int count = 1}) => ActivityBatch(
  activities: [
    PortfolioActivity(
      id: '00000000-0000-4000-8000-${marker.hashCode.abs().toRadixString(16).padLeft(12, '0')}',
      name: marker,
      symbol: 'ETF',
      date: DateTime.utc(2026, 11, 28),
      type: 'BUY',
      quantity: 1,
      currency: 'EUR',
      unitPrice: 10,
    ),
  ],
  count: count,
);

class RefreshHoldings extends PortfolioClient {
  String profileCurrency = 'EUR';

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => GhostfolioProfile(id: 'test-user', baseCurrency: profileCurrency);

  int snapshots = 0;
  int details = 0;
  bool cashOnly = false;
  Completer<PortfolioSnapshot>? pendingSnapshot;
  Completer<HoldingDetailData>? pendingDetail;
  Completer<ActivityBatch>? pendingActivities;
  Completer<ActivityBatch>? pendingPage;
  String marker = 'Old transaction';
  int count = 2;
  final contexts = <String>[];
  final activityRequests = <(String, String, String, int, int)>[];
  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) {
    snapshots++;
    contexts.add('snapshot:$jwt');
    return pendingSnapshot?.future ??
        Future.value(snapshot(cashOnly: cashOnly));
  }

  @override
  Future<HoldingDetailData> getHoldingDetail({
    required String serverUrl,
    required String jwt,
    required String dataSource,
    required String symbol,
  }) {
    details++;
    contexts.add('detail:$jwt:$dataSource:$symbol');
    expect(dataSource, 'YAHOO');
    expect(symbol, 'ETF');
    return pendingDetail?.future ??
        Future.value(
          HoldingDetailData(
            marketPrice: details == 1 ? 10 : 20,
            quantity: details == 1 ? 1 : 2,
            assetCurrency: 'USD',
            isin: details == 1 ? 'OLD-ISIN' : 'NEW-ISIN',
          ),
        );
  }

  @override
  Future<ActivityBatch> getHoldingActivities({
    required String serverUrl,
    required String jwt,
    required String dataSource,
    required String symbol,
    int skip = 0,
    int take = 20,
  }) {
    activityRequests.add((jwt, dataSource, symbol, skip, take));
    if (skip > 0 && pendingPage != null) return pendingPage!.future;
    if (skip == 0 && pendingActivities != null) {
      return pendingActivities!.future;
    }
    return Future.value(batch(marker, count: count));
  }
}

Widget app(RefreshHoldings api, {String jwt = 'old', bool cashOnly = false}) =>
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: HoldingDetailPage(
        financialProfile: const GhostfolioProfile(
          id: 'test-user',
          baseCurrency: 'EUR',
        ),
        holding: cashOnly ? cash : position,
        baseCurrency: 'EUR',
        serverUrl: 'https://example.test',
        jwt: jwt,
        client: api,
      ),
    );
Future<void> mount(
  WidgetTester tester,
  RefreshHoldings api, {
  bool cashOnly = false,
}) async {
  tester.view.physicalSize = const Size(600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  api.cashOnly = cashOnly;
  await tester.pumpWidget(app(api, cashOnly: cashOnly));
  await tester.pumpAndSettle();
}

Future<void> transactions(WidgetTester tester) async {
  await tester.tap(find.text('Activity').first);
  await tester.pumpAndSettle();
}

Finder marketPrice(String value) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics && widget.properties.label == 'Market price: $value',
);

void main() {
  testWidgets('Analysis refresh follows remote base currency', (tester) async {
    final api = RefreshHoldings();
    await mount(tester, api);

    expect(find.text('1,000.00 EUR'), findsOneWidget);
    expect(marketPrice('10.00 USD'), findsOneWidget);

    api.profileCurrency = 'GBP';

    await pull(tester, 'holding-analysis-tab');
    await tester.pumpAndSettle();

    expect(find.text('2,000.00 GBP'), findsOneWidget);
    expect(find.text('2,000.00 EUR'), findsNothing);
    expect(marketPrice('20.00 USD'), findsOneWidget);
    expect(api.snapshots, 1);
    expect(api.details, 2);

    api.profileCurrency = 'EUR';

    await pull(tester, 'holding-analysis-tab');
    await tester.pumpAndSettle();

    expect(find.text('2,000.00 EUR'), findsOneWidget);
    expect(find.text('2,000.00 GBP'), findsNothing);
    expect(marketPrice('20.00 USD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Analysis retries after currency changes during refresh', (
    tester,
  ) async {
    final api = RefreshHoldings();
    await mount(tester, api);

    final pendingSnapshot = api.pendingSnapshot = Completer();
    final pendingDetail = api.pendingDetail = Completer();

    await pull(tester, 'holding-analysis-tab');

    expect(api.snapshots, 1);
    expect(api.details, 2);

    api.profileCurrency = 'GBP';
    api.pendingSnapshot = null;
    api.pendingDetail = null;

    pendingSnapshot.complete(
      const PortfolioSnapshot(
        holdings: [
          PortfolioHolding(
            symbol: 'ETF',
            name: 'World ETF',
            dataSource: 'YAHOO',
            value: 9999,
          ),
        ],
      ),
    );

    pendingDetail.complete(
      const HoldingDetailData(marketPrice: 999, assetCurrency: 'USD'),
    );

    await tester.pumpAndSettle();

    expect(api.snapshots, 2);
    expect(api.details, 3);
    expect(find.text('2,000.00 GBP'), findsOneWidget);
    expect(find.text('9,999.00 EUR'), findsNothing);
    expect(find.text('9,999.00 GBP'), findsNothing);
    expect(marketPrice('999.00 USD'), findsNothing);
    expect(marketPrice('20.00 USD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cash holding refresh follows remote base currency', (
    tester,
  ) async {
    final api = RefreshHoldings();
    await mount(tester, api, cashOnly: true);

    expect(find.text('1,000.00 EUR'), findsOneWidget);

    api.profileCurrency = 'USD';

    await pull(tester, 'holding-cash-page');
    await tester.pumpAndSettle();

    expect(find.text('2,000.00 USD'), findsOneWidget);
    expect(find.text('2,000.00 EUR'), findsNothing);
    expect(api.details, 0);
    expect(api.snapshots, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Analysis retains coherent data after currency read failure', (
    tester,
  ) async {
    final api = RefreshHoldings();
    await mount(tester, api);

    api.profileCurrency = '';

    await pull(tester, 'holding-analysis-tab');
    await tester.pumpAndSettle();

    expect(find.text('1,000.00 EUR'), findsOneWidget);
    expect(marketPrice('10.00 USD'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(api.snapshots, 0);
    expect(api.details, 1);

    api.profileCurrency = 'GBP';

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('2,000.00 GBP'), findsOneWidget);
    expect(marketPrice('20.00 USD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Asset gesture ignores metadata from an expired session', (
    tester,
  ) async {
    final api = RefreshHoldings();
    await mount(tester, api);
    await tester.tap(find.text('Asset').first);
    await tester.pumpAndSettle();
    final oldSnapshot = api.pendingSnapshot = Completer();
    final oldDetail = api.pendingDetail = Completer();
    await pull(tester, 'holding-asset-tab');
    api.pendingSnapshot = null;
    api.pendingDetail = null;
    await tester.pumpWidget(app(api, jwt: 'new'));
    await tester.pumpAndSettle();
    oldSnapshot.complete(snapshot());
    oldDetail.complete(const HoldingDetailData(isin: 'STALE-ISIN'));
    await tester.pumpAndSettle();
    expect(find.text('STALE-ISIN'), findsNothing);
    expect(find.text('NEW-ISIN'), findsOneWidget);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Asset and Analysis gestures share one in-flight bundle across tabs',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      api.pendingSnapshot = Completer();
      api.pendingDetail = Completer();
      await pull(tester, 'holding-analysis-tab');
      await tester.tap(find.text('Asset').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await pull(tester, 'holding-asset-tab');
      expect(api.snapshots, 1);
      expect(api.details, 2);
      api.pendingSnapshot!.complete(snapshot());
      api.pendingDetail!.complete(const HoldingDetailData(isin: 'SHARED-ISIN'));
      await tester.pumpAndSettle();
      expect(find.text('SHARED-ISIN'), findsOneWidget);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Asset gesture detail error retains old metadata and Retry recovers',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      await tester.tap(find.text('Asset').first);
      await tester.pumpAndSettle();
      api.pendingDetail = Completer();
      await pull(tester, 'holding-asset-tab');
      api.pendingDetail!.completeError(const PortfolioApiException('Offline'));
      await tester.pumpAndSettle();
      expect(find.text('OLD-ISIN'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      api.pendingDetail = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('NEW-ISIN'), findsOneWidget);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    },
  );

  testWidgets(
    'Analysis gesture publishes snapshot and instrument detail atomically',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      expect(find.text('1,000.00 EUR'), findsOneWidget);
      api.pendingSnapshot = Completer();
      api.pendingDetail = Completer();
      await pull(tester, 'holding-analysis-tab');
      expect(api.snapshots, 1);
      expect(api.details, 2);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      api.pendingDetail!.complete(
        const HoldingDetailData(
          marketPrice: 20,
          quantity: 2,
          assetCurrency: 'USD',
        ),
      );
      await tester.pump();
      expect(marketPrice('20.00 USD'), findsNothing);
      expect(find.text('1,000.00 EUR'), findsOneWidget);
      api.pendingSnapshot!.complete(snapshot());
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 EUR'), findsOneWidget);
      expect(find.text('75.00%'), findsOneWidget);
      expect(find.text('20.00%'), findsOneWidget);
      expect(marketPrice('20.00 USD'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
      expect(api.contexts, [
        'detail:old:YAHOO:ETF',
        'snapshot:old',
        'detail:old:YAHOO:ETF',
      ]);
    },
  );
  testWidgets(
    'Asset real gesture refreshes shared detail and snapshot and retains tab',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      await tester.tap(find.text('Asset').first);
      await tester.pumpAndSettle();
      expect(find.text('OLD-ISIN'), findsOneWidget);
      api.pendingDetail = Completer();
      await pull(tester, 'holding-asset-tab');
      expect(api.details, 2);
      expect(api.snapshots, 1);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      await pull(tester, 'holding-asset-tab');
      expect(api.details, 2);
      expect(api.snapshots, 1);
      api.pendingDetail!.complete(
        const HoldingDetailData(isin: 'NEW-ISIN', quantity: 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('NEW-ISIN'), findsOneWidget);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
      await tester.tap(find.text('Analysis').first);
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 EUR'), findsOneWidget);
      expect(api.details, 2);
    },
  );
  testWidgets(
    'Analysis gesture failure retains coherent old data and Retry recovers',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      api.pendingSnapshot = Completer();
      await pull(tester, 'holding-analysis-tab');
      api.pendingSnapshot!.completeError(
        const PortfolioApiException('Offline'),
      );
      await tester.pumpAndSettle();
      expect(find.text('1,000.00 EUR'), findsOneWidget);
      expect(marketPrice('10.00 USD'), findsOneWidget);
      expect(marketPrice('20.00 USD'), findsNothing);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      api.pendingSnapshot = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 EUR'), findsOneWidget);
      expect(marketPrice('20.00 USD'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Analysis gesture handles removed position even with detail 404',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      api.pendingSnapshot = Completer();
      api.pendingDetail = Completer();
      await pull(tester, 'holding-analysis-tab');
      api.pendingSnapshot!.complete(const PortfolioSnapshot(holdings: []));
      api.pendingDetail!.completeError(
        const PortfolioApiException('Missing', statusCode: 404),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This position is no longer in the portfolio.'),
        findsOneWidget,
      );
      expect(find.text('1,000.00 EUR'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Analysis gesture cannot publish previous session or disposed data',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      final oldSnapshot = api.pendingSnapshot = Completer();
      final oldDetail = api.pendingDetail = Completer();
      await pull(tester, 'holding-analysis-tab');
      api.pendingSnapshot = null;
      api.pendingDetail = null;
      await tester.pumpWidget(app(api, jwt: 'new'));
      await tester.pumpAndSettle();
      oldSnapshot.complete(snapshot());
      oldDetail.complete(
        const HoldingDetailData(marketPrice: 999, assetCurrency: 'USD'),
      );
      await tester.pumpAndSettle();
      expect(marketPrice('999.00 USD'), findsNothing);
      expect(find.text('1,000.00 EUR'), findsOneWidget);
      final disposed = api.pendingSnapshot = Completer();
      await pull(tester, 'holding-analysis-tab');
      await tester.pumpWidget(const SizedBox());
      disposed.complete(snapshot());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Cash real gesture refreshes short snapshot view with no market calls',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api, cashOnly: true);
      api.pendingSnapshot = Completer();
      await pull(tester, 'holding-cash-page');
      expect(api.details, 0);
      expect(api.snapshots, 1);
      expect(find.text('1,000.00 EUR'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      api.pendingSnapshot!.complete(snapshot(cashOnly: true));
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 EUR'), findsOneWidget);
      expect(find.text('75.00%'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(api.details, 0);
    },
  );
  testWidgets('Cash gesture failure and old session cannot corrupt balance', (
    tester,
  ) async {
    final api = RefreshHoldings();
    await mount(tester, api, cashOnly: true);
    api.pendingSnapshot = Completer();
    await pull(tester, 'holding-cash-page');
    api.pendingSnapshot!.completeError(const PortfolioApiException('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('1,000.00 EUR'), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    api.pendingSnapshot = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('2,000.00 EUR'), findsOneWidget);
    final old = api.pendingSnapshot = Completer();
    await pull(tester, 'holding-cash-page');
    api.pendingSnapshot = null;
    await tester.pumpWidget(app(api, jwt: 'new', cashOnly: true));
    await tester.pumpAndSettle();
    old.complete(snapshot(cashOnly: true));
    await tester.pumpAndSettle();
    expect(find.text('1,000.00 EUR'), findsOneWidget);
    expect(api.details, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Transactions real gesture resets pagination and ignores pending old page',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      await transactions(tester);
      expect(find.text('Old transaction'), findsOneWidget);
      final oldPage = api.pendingPage = Completer();
      final more = find.text('Load more (1 of 2)');
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
      final fresh = api.pendingActivities = Completer();
      await pull(tester, 'holding-activity-tab');
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      fresh.complete(batch('New transaction'));
      await tester.pumpAndSettle();
      oldPage.complete(batch('Stale transaction', count: 2));
      await tester.pumpAndSettle();
      expect(find.text('New transaction'), findsOneWidget);
      expect(find.text('Old transaction'), findsNothing);
      expect(find.text('Stale transaction'), findsNothing);
      expect(api.activityRequests, [
        ('old', 'YAHOO', 'ETF', 0, 20),
        ('old', 'YAHOO', 'ETF', 1, 20),
        ('old', 'YAHOO', 'ETF', 0, 20),
      ]);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 2);
      expect(api.snapshots, 0);
      expect(api.details, 1);
    },
  );
  testWidgets(
    'Transactions empty real gesture and error Retry restart at first page',
    (tester) async {
      final api = RefreshHoldings();
      await mount(tester, api);
      await transactions(tester);
      final empty = api.pendingActivities = Completer();
      await pull(tester, 'holding-activity-tab');
      empty.complete(const ActivityBatch(activities: [], count: 0));
      await tester.pumpAndSettle();
      expect(find.text('No transactions for this asset.'), findsOneWidget);
      final failed = api.pendingActivities = Completer();
      await pull(tester, 'holding-activity-tab');
      failed.completeError(const PortfolioApiException('Offline'));
      await tester.pumpAndSettle();
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('Unable to load holding transactions.'), findsOneWidget);
      api.pendingActivities = null;
      api.marker = 'Recovered transaction';
      api.count = 1;
      await tester.tap(find.text('Retry transactions'));
      await tester.pumpAndSettle();
      expect(find.text('Recovered transaction'), findsOneWidget);
      expect(api.activityRequests.every((r) => r.$4 == 0), isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Transactions gesture ignores response after instrument session changes',
    (tester) async {
      final api = RefreshHoldings();
      Widget standalone(String jwt) => MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: Scaffold(
          body: HoldingTransactions(
            serverUrl: 'https://example.test',
            jwt: jwt,
            dataSource: 'YAHOO',
            symbol: 'ETF',
            client: api,
          ),
        ),
      );
      await tester.pumpWidget(standalone('old'));
      await tester.pumpAndSettle();
      final old = api.pendingActivities = Completer();
      await pull(tester, 'holding-activity-tab');
      api.pendingActivities = null;
      api.marker = 'New session';
      await tester.pumpWidget(standalone('new'));
      await tester.pumpAndSettle();
      old.complete(batch('Stale transaction'));
      await tester.pumpAndSettle();
      expect(find.text('New session'), findsOneWidget);
      expect(find.text('Stale transaction'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
