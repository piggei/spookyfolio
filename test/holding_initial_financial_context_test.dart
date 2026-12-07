import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/holding_detail.dart';
import 'package:spookyfolio/holding_detail_data.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'holding_detail_refresh_test.dart' as f;

class InitialReader extends f.RefreshHoldings {
  String method = 'ROAI';
  bool missing = false, duplicate = false, subunit = false;
  int profiles = 0;
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profiles++;
    return GhostfolioProfile(
      id: 'test-user',
      baseCurrency: profileCurrency,
      performanceCalculationType: method,
    );
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    final value = await super.getDetails(serverUrl: serverUrl, jwt: jwt);
    if (missing) return const PortfolioSnapshot(holdings: []);
    if (duplicate) {
      return PortfolioSnapshot(
        holdings: [...value.holdings, ...value.holdings],
      );
    }
    return value;
  }

  @override
  Future<HoldingDetailData> getHoldingDetail({
    required String serverUrl,
    required String jwt,
    required String dataSource,
    required String symbol,
  }) async {
    final value = await super.getHoldingDetail(
      serverUrl: serverUrl,
      jwt: jwt,
      dataSource: dataSource,
      symbol: symbol,
    );
    return subunit
        ? const HoldingDetailData(
            assetCurrency: 'GBp',
            marketPrice: 123.456,
            quantity: .123456,
          )
        : value;
  }
}

Widget page(
  InitialReader api, {
  String jwt = 'old',
  bool cash = false,
  bool verified = true,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: HoldingDetailPage(
    holding: cash ? f.cash : f.position,
    baseCurrency: 'EUR',
    financialProfile: verified
        ? const GhostfolioProfile(
            id: 'test-user',
            baseCurrency: 'EUR',
            performanceCalculationType: 'ROAI',
          )
        : null,
    serverUrl: 'https://test.invalid',
    jwt: jwt,
    client: api,
  ),
);
void main() {
  testWidgets(
    'Compatible initial holding reuses caller position without a portfolio request',
    (tester) async {
      final api = InitialReader();
      await tester.pumpWidget(page(api));
      await tester.pumpAndSettle();
      expect(find.text('1,000.00 EUR'), findsOneWidget);
      expect(api.snapshots, 0);
      expect(api.details, 1);
      expect(api.profiles, 2);
      expect(api.activityRequests, isEmpty);
    },
  );
  for (final changeMethod in [false, true]) {
    testWidgets(
      'Initial ${changeMethod ? 'method' : 'currency'} mismatch replaces position before displaying details',
      (tester) async {
        final api = InitialReader();
        if (changeMethod) {
          api.method = 'TWR';
        } else {
          api.profileCurrency = 'GBP';
        }
        await tester.pumpWidget(page(api));
        await tester.pumpAndSettle();
        expect(find.text('2,000.00 ${api.profileCurrency}'), findsOneWidget);
        expect(find.text('1,000.00 EUR'), findsNothing);
        expect(f.marketPrice('10.00 USD'), findsOneWidget);
        expect(api.snapshots, 1);
        expect(api.details, 1);
        expect(api.activityRequests, isEmpty);
      },
    );
  }
  testWidgets(
    'Initial detail changed during loading discards mixed units and preserves instrument GBp',
    (tester) async {
      final api = InitialReader()..subunit = true;
      final old = api.pendingDetail = Completer<HoldingDetailData>();
      await tester.pumpWidget(page(api));
      await tester.pump();
      expect(find.text('1,000.00 EUR'), findsNothing);
      api.profileCurrency = 'GBP';
      api.pendingDetail = null;
      old.complete(
        const HoldingDetailData(assetCurrency: 'USD', marketPrice: 999),
      );
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 GBP'), findsOneWidget);
      expect(f.marketPrice('123.456 GBp'), findsOneWidget);
      expect(api.details, 2);
      expect(api.snapshots, 1);
      expect(api.activityRequests, isEmpty);
    },
  );
  testWidgets(
    'Initial Cash context mismatch updates only the position and keeps Cash view',
    (tester) async {
      final api = InitialReader()
        ..cashOnly = true
        ..profileCurrency = 'USD';
      await tester.pumpWidget(page(api, cash: true));
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 USD'), findsOneWidget);
      expect(find.text('Cash balance'), findsOneWidget);
      expect(api.snapshots, 1);
      expect(api.details, 0);
      expect(find.byType(TabBar), findsNothing);
    },
  );
  testWidgets(
    'Missing initial position hides the stale summary without loading transactions',
    (tester) async {
      final api = InitialReader()
        ..profileCurrency = 'USD'
        ..missing = true;
      await tester.pumpWidget(page(api));
      await tester.pumpAndSettle();
      expect(
        find.text('This position is no longer in the portfolio.'),
        findsOneWidget,
      );
      expect(find.text('1,000.00 EUR'), findsNothing);
      expect(api.activityRequests, isEmpty);
    },
  );
  testWidgets('Ambiguous initial identity is rejected safely', (tester) async {
    final api = InitialReader()
      ..profileCurrency = 'USD'
      ..duplicate = true;
    await tester.pumpWidget(page(api));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('1,000.00 EUR'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Initial response from expired route context cannot replace the new position',
    (tester) async {
      final api = InitialReader()..profileCurrency = 'GBP';
      final old = api.pendingSnapshot = Completer<PortfolioSnapshot>();
      await tester.pumpWidget(page(api));
      await tester.pump();
      api.pendingSnapshot = null;
      api.profileCurrency = 'USD';
      await tester.pumpWidget(page(api, jwt: 'new'));
      await tester.pumpAndSettle();
      old.complete(const PortfolioSnapshot(holdings: []));
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 USD'), findsOneWidget);
      expect(
        find.text('This position is no longer in the portfolio.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Unknown caller context is verified through a fresh position even with unchanged currency',
    (tester) async {
      final api = InitialReader()..method = 'TWR';
      await tester.pumpWidget(page(api, verified: false));
      await tester.pumpAndSettle();
      expect(api.snapshots, 1);
      expect(find.text('2,000.00 EUR'), findsOneWidget);
      expect(api.activityRequests, isEmpty);
    },
  );
  testWidgets(
    'Removed initial position remains missing even when instrument detail returns 404',
    (tester) async {
      final api = InitialReader()
        ..profileCurrency = 'USD'
        ..missing = true;
      final pending = api.pendingDetail = Completer<HoldingDetailData>();
      await tester.pumpWidget(page(api));
      await tester.pump();
      pending.completeError(
        const PortfolioApiException('Removed', statusCode: 404),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This position is no longer in the portfolio.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
