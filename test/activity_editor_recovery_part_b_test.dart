import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_review_page.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/asset_lookup_models.dart';
import 'package:spookyfolio/portfolio_allocation_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const accountId = '11111111-2222-3333-4444-555555555555';

const accounts = [
  PortfolioAccount(id: accountId, name: 'Cash', currency: 'EUR'),
  PortfolioAccount(id: 'usd-account', name: 'Dollar', currency: 'USD'),
];

const holdings = [
  PortfolioHolding(
    symbol: 'VWCE.MI',
    name: 'Portfolio ETF',
    dataSource: 'YAHOO',
    assetProfile: PortfolioAllocationAsset(currency: 'EUR'),
  ),
  PortfolioHolding(
    symbol: 'VWCE.MI',
    name: 'Duplicate ETF',
    dataSource: 'YAHOO',
    assetProfile: PortfolioAllocationAsset(currency: 'EUR'),
  ),
  PortfolioHolding(
    symbol: 'INVALID',
    name: 'Missing source',
    assetProfile: PortfolioAllocationAsset(currency: 'EUR'),
  ),
  PortfolioHolding(
    symbol: 'NO_CURRENCY',
    name: 'Missing currency',
    dataSource: 'YAHOO',
  ),
];

class EditorLookupClient extends PortfolioClient {
  final queries = <String>[];
  int accountReads = 0;
  Completer<PortfolioAccountsCatalog>? pendingAccounts;

  @override
  Future<AssetLookupResults> lookupAssets({
    required String serverUrl,
    required String jwt,
    required String query,
  }) async {
    queries.add(query);
    return const AssetLookupResults([
      AssetLookupItem(
        symbol: 'SWDA.MI',
        name: 'Global ETF',
        currency: 'EUR',
        dataSource: 'YAHOO',
      ),
    ]);
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) {
    accountReads++;
    return pendingAccounts?.future ??
        Future.value(const PortfolioAccountsCatalog(accounts));
  }
}

Widget editor(
  EditorLookupClient client, {
  List<PortfolioAccount>? availableAccounts = accounts,
  List<PortfolioHolding> portfolioHoldings = const [],
  String? initialAccountId,
  ValueChanged<ActivityWriteRequest>? onDraftReady,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: ActivityEditorPage(
    serverUrl: 'https://ghostfol.io',
    jwt: 'test',
    client: client,
    accounts: availableAccounts,
    portfolioHoldings: portfolioHoldings,
    initialAccountId: initialAccountId,
    baseCurrency: 'EUR',
    onDraftReady: onDraftReady,
  ),
);

Future<void> openLookup(WidgetTester tester) async {
  await tester.tap(find.text('Select instrument').first);
  await tester.pumpAndSettle();
}

Future<void> validate(WidgetTester tester) async {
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
}

void main() {
  testWidgets('global lookup selection populates financial draft', (
    tester,
  ) async {
    final client = EditorLookupClient();
    final drafts = <ActivityWriteRequest>[];

    await tester.pumpWidget(editor(client, onDraftReady: drafts.add));
    await tester.pumpAndSettle();

    await openLookup(tester);

    await tester.enterText(find.byType(TextField).last, 'SWDA');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(client.queries, ['SWDA']);
    await tester.tap(find.text('Global ETF'));
    await tester.pumpAndSettle();

    expect(find.text('Currency: EUR'), findsOneWidget);

    await validate(tester);

    expect(drafts, hasLength(1));
    final payload = drafts.single.toCreateJson();

    expect(payload['symbol'], 'SWDA.MI');
    expect(payload['dataSource'], 'YAHOO');
    expect(payload['currency'], 'EUR');
    expect(find.byType(ActivityCreateReviewPage), findsOneWidget);
  });

  testWidgets('portfolio prelist appears without global lookup', (
    tester,
  ) async {
    final client = EditorLookupClient();

    await tester.pumpWidget(editor(client, portfolioHoldings: holdings));
    await tester.pumpAndSettle();

    await openLookup(tester);

    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(client.queries, isEmpty);
  });

  testWidgets('portfolio prelist deduplicates and offers metadata resolution', (
    tester,
  ) async {
    final client = EditorLookupClient();

    await tester.pumpWidget(editor(client, portfolioHoldings: holdings));
    await tester.pumpAndSettle();

    await openLookup(tester);

    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(find.text('Duplicate ETF'), findsNothing);
    expect(find.text('Missing source'), findsOneWidget);
    expect(find.text('Missing currency'), findsOneWidget);

    final validTile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Portfolio ETF'),
    );
    final missingSourceTile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Missing source'),
    );
    final missingCurrencyTile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Missing currency'),
    );

    expect(validTile.enabled, isTrue);
    expect(missingSourceTile.enabled, isTrue);
    expect(missingCurrencyTile.enabled, isTrue);
    expect(client.queries, isEmpty);
  });

  testWidgets('portfolio prelist survives account selection', (tester) async {
    final client = EditorLookupClient();

    await tester.pumpWidget(editor(client, portfolioHoldings: holdings));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-account-null')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash · EUR').last);
    await tester.pumpAndSettle();

    await openLookup(tester);

    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(client.queries, isEmpty);
  });

  testWidgets('delayed account catalog is loaded before selection', (
    tester,
  ) async {
    final client = EditorLookupClient()
      ..pendingAccounts = Completer<PortfolioAccountsCatalog>();

    await tester.pumpWidget(editor(client, availableAccounts: null));
    await tester.pump();

    expect(client.accountReads, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    client.pendingAccounts!.complete(const PortfolioAccountsCatalog(accounts));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('activity-account-null')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-account-null')));
    await tester.pumpAndSettle();

    expect(find.text('Cash · EUR'), findsOneWidget);
    expect(find.text('Dollar · USD'), findsOneWidget);
  });
}
