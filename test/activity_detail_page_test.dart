import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_detail_page.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const activityId = '11111111-2222-3333-4444-555555555555';
const secondId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

class FakeActivityDetailClient extends PortfolioClient {
  String profileCurrency = 'USD';

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => GhostfolioProfile(id: 'test-user', baseCurrency: profileCurrency);

  int calls = 0;
  final requestedIds = <String>[];
  Future<PortfolioActivity> Function(String id)? response;

  @override
  Future<PortfolioActivity> getActivityById({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) {
    calls++;
    requestedIds.add(activityId);

    if (response != null) return response!(activityId);

    return Future.value(activity(activityId));
  }
}

PortfolioActivity activity(
  String id, {
  bool extended = true,
  double convertedValue = 210.75,
}) => PortfolioActivity(
  id: id,
  date: DateTime.utc(2026, 11, 20),
  type: 'BUY',
  name: 'Example ETF',
  symbol: 'EXAMPLE',
  currency: 'EUR',
  quantity: 2,
  unitPrice: 100.25,
  fee: 1.5,
  value: 200.5,
  accountName: 'Brokerage',
  dataSource: extended ? 'YAHOO' : null,
  assetCurrency: extended ? 'USD' : null,
  isin: extended ? 'IE0000000001' : null,
  comment: extended ? 'Long-term investment' : null,
  valueInBaseCurrency: extended ? convertedValue : null,
  feeInBaseCurrency: extended ? 1.65 : null,
  unitPriceInAssetProfileCurrency: extended ? 98.5 : null,
  feeInAssetProfileCurrency: extended ? 1.4 : null,
);

Widget detailApp(
  FakeActivityDetailClient api, {
  String id = activityId,
  String jwt = 'jwt-test',
  Locale locale = const Locale('en', 'US'),
}) => MaterialApp(
  locale: locale,
  supportedLocales: const [Locale('en', 'US'), Locale('it', 'IT')],
  localizationsDelegates: appLocalizationDelegates,
  home: ActivityDetailPage(
    activityId: id,
    serverUrl: 'https://ghostfol.io',
    jwt: jwt,
    baseCurrency: 'USD',
    client: api,
  ),
);

void main() {
  testWidgets('Activity Detail follows remote base currency', (tester) async {
    final api = FakeActivityDetailClient();

    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(find.text('210.75 USD'), findsOneWidget);
    expect(find.text('100.25 EUR'), findsOneWidget);
    expect(find.text('98.50 USD'), findsOneWidget);

    api.profileCurrency = 'GBP';
    api.response = (id) async => activity(id, convertedValue: 175.25);

    await tester.pumpWidget(detailApp(api, jwt: 'jwt-second'));
    await tester.pumpAndSettle();

    expect(find.text('175.25 GBP'), findsOneWidget);
    expect(find.text('175.25 USD'), findsNothing);
    expect(find.text('210.75 USD'), findsNothing);
    expect(find.text('100.25 EUR'), findsOneWidget);
    expect(find.text('98.50 USD'), findsOneWidget);
    expect(api.calls, 2);

    api.profileCurrency = 'USD';
    api.response = (id) async => activity(id, convertedValue: 215.25);

    await tester.pumpWidget(detailApp(api, jwt: 'jwt-third'));
    await tester.pumpAndSettle();

    expect(find.text('215.25 USD'), findsOneWidget);
    expect(find.text('175.25 GBP'), findsNothing);
    expect(find.text('100.25 EUR'), findsOneWidget);
    expect(api.calls, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Activity Detail discards unverified currency data', (
    tester,
  ) async {
    final api = FakeActivityDetailClient();

    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    final pending = Completer<PortfolioActivity>();
    api.response = (_) => pending.future;

    await tester.pumpWidget(detailApp(api, jwt: 'jwt-second'));
    await tester.pump();

    expect(api.calls, 2);

    api.profileCurrency = 'GBP';
    api.response = (id) async => activity(id, convertedValue: 175.25);

    pending.complete(activity(activityId, convertedValue: 999.25));

    await tester.pumpAndSettle();

    expect(api.calls, 3);
    expect(find.text('175.25 GBP'), findsOneWidget);
    expect(find.text('999.25 USD'), findsNothing);
    expect(find.text('999.25 GBP'), findsNothing);
    expect(find.text('100.25 EUR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final entry in [
    (const Locale('en', 'US'), '2,002.25 EUR'),
    (const Locale('it', 'IT'), '2.002,25 EUR'),
  ]) {
    testWidgets('Activity total follows locale ${entry.$1}', (tester) async {
      final api = FakeActivityDetailClient()
        ..response = (id) async => PortfolioActivity(
          id: id,
          date: DateTime.utc(2026, 11, 20),
          type: 'BUY',
          name: 'Localized ETF',
          symbol: 'EXAMPLE',
          currency: 'EUR',
          quantity: 2,
          unitPrice: 1000.25,
          fee: 1.75,
          value: 2000.50,
        );

      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(detailApp(api, locale: entry.$1));
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(ActivityDetailPage)),
      )!;
      expect(find.text(l10n.activityTotalCost), findsOneWidget);
      expect(find.text(entry.$2), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('loads and displays transaction details', (tester) async {
    final api = FakeActivityDetailClient();

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(api.calls, 1);
    expect(
      find.byKey(const ValueKey('activity-detail-content')),
      findsOneWidget,
    );
    expect(find.text('Example ETF'), findsOneWidget);
    expect(find.text('200.50 EUR'), findsWidgets);
    expect(find.text('100.25 EUR'), findsOneWidget);
    expect(find.text('1.50 EUR'), findsOneWidget);
    expect(find.text('Brokerage'), findsOneWidget);

    final list = find.byKey(const ValueKey('activity-detail-content'));

    await tester.scrollUntilVisible(
      find.text('Long-term investment'),
      150,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    expect(find.text('Long-term investment'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('210.75 USD'),
      150,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    expect(find.text('210.75 USD'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('98.50 USD'),
      150,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    expect(find.text('98.50 USD'), findsOneWidget);
  });

  testWidgets('handles absent optional fields', (tester) async {
    final api = FakeActivityDetailClient()
      ..response = (id) async => activity(id, extended: false);

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-detail-content')),
      findsOneWidget,
    );
    expect(find.text('Portfolio base currency'), findsNothing);
    expect(find.text('Asset currency'), findsNothing);
    expect(find.text('Comment'), findsNothing);
  });

  testWidgets('shows not found and retries successfully', (tester) async {
    final api = FakeActivityDetailClient()
      ..response = (id) async {
        throw const PortfolioApiException('Not Found', statusCode: 404);
      };

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(find.text('Transaction not found.'), findsOneWidget);

    api.response = (id) async => activity(id);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(api.calls, 2);
    expect(
      find.byKey(const ValueKey('activity-detail-content')),
      findsOneWidget,
    );
  });

  testWidgets('detail has no manual refresh action', (tester) async {
    final api = FakeActivityDetailClient();

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Refresh transaction'), findsNothing);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(api.calls, 1);
    expect(api.requestedIds, [activityId]);
  });

  testWidgets('switching transaction loads the new ID', (tester) async {
    final api = FakeActivityDetailClient();

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    await tester.pumpWidget(detailApp(api, id: secondId));
    await tester.pumpAndSettle();

    expect(api.requestedIds, [activityId, secondId]);
  });

  testWidgets('stale response cannot replace the selected transaction', (
    tester,
  ) async {
    final pending = Completer<PortfolioActivity>();
    final api = FakeActivityDetailClient()
      ..response = (id) =>
          id == activityId ? pending.future : Future.value(activity(id));

    await tester.pumpWidget(detailApp(api));
    await tester.pump();

    await tester.pumpWidget(detailApp(api, id: secondId));
    await tester.pumpAndSettle();

    expect(api.requestedIds, [activityId, secondId]);

    pending.complete(activity(activityId));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-detail-content')),
      findsOneWidget,
    );
    expect(find.text('Example ETF'), findsOneWidget);
  });
}
