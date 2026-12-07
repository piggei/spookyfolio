import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/asset_lookup_models.dart';
import 'package:spookyfolio/asset_lookup_sheet.dart';
import 'package:spookyfolio/portfolio_client.dart';

const portfolioAsset = AssetLookupItem(
  symbol: 'VWCE.MI',
  name: 'Portfolio ETF',
  currency: 'EUR',
  dataSource: 'YAHOO',
);

const globalAsset = AssetLookupItem(
  symbol: 'SWDA.MI',
  name: 'Global ETF',
  currency: 'EUR',
  dataSource: 'YAHOO',
);

class LookupTestClient extends PortfolioClient {
  final queries = <String>[];
  Completer<AssetLookupResults>? pending;

  @override
  Future<AssetLookupResults> lookupAssets({
    required String serverUrl,
    required String jwt,
    required String query,
  }) {
    queries.add(query);

    if (pending != null) {
      return pending!.future;
    }

    return Future.value(const AssetLookupResults([globalAsset]));
  }
}

Widget lookupApp(
  LookupTestClient client, {
  List<AssetLookupItem> portfolioAssets = const [portfolioAsset],
  String title = 'Select instrument',
}) {
  return MaterialApp(
    localizationsDelegates: appLocalizationDelegates,

    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showModalBottomSheet<AssetLookupItem>(
              context: context,
              isScrollControlled: true,
              builder: (_) => AssetLookupSheet(
                serverUrl: 'https://ghostfol.io',
                jwt: 'test',
                client: client,
                portfolioAssets: portfolioAssets,
                title: title,
              ),
            ),
            child: const Text('Open lookup'),
          ),
        ),
      ),
    ),
  );
}

Future<void> openLookup(WidgetTester tester) async {
  await tester.tap(find.text('Open lookup'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('empty search shows portfolio without HTTP', (tester) async {
    final client = LookupTestClient();

    await tester.pumpWidget(lookupApp(client));
    await openLookup(tester);

    expect(find.text('Select instrument'), findsOneWidget);
    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(find.text('Global ETF'), findsNothing);
    expect(client.queries, isEmpty);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autofocus, isFalse);
  });

  testWidgets('typing hides portfolio and runs debounced search', (
    tester,
  ) async {
    final client = LookupTestClient();

    await tester.pumpWidget(lookupApp(client));
    await openLookup(tester);

    await tester.enterText(find.byType(TextField), 'SWDA');
    await tester.pump();

    expect(find.text('Portfolio ETF'), findsNothing);
    expect(client.queries, isEmpty);

    await tester.pump(const Duration(milliseconds: 299));
    expect(client.queries, isEmpty);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();

    expect(client.queries, ['SWDA']);
    expect(find.text('Global ETF'), findsOneWidget);
    expect(find.text('Portfolio ETF'), findsNothing);
  });

  testWidgets('clearing search restores portfolio without HTTP', (
    tester,
  ) async {
    final client = LookupTestClient();

    await tester.pumpWidget(lookupApp(client));
    await openLookup(tester);

    await tester.enterText(find.byType(TextField), 'SWDA');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(client.queries, ['SWDA']);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(find.text('Global ETF'), findsNothing);
    expect(client.queries, ['SWDA']);
  });

  testWidgets('late HTTP response cannot overwrite restored portfolio', (
    tester,
  ) async {
    final client = LookupTestClient();
    final pending = Completer<AssetLookupResults>();
    client.pending = pending;

    await tester.pumpWidget(lookupApp(client));
    await openLookup(tester);

    await tester.enterText(find.byType(TextField), 'SWDA');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(client.queries, ['SWDA']);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('Portfolio ETF'), findsOneWidget);

    pending.complete(const AssetLookupResults([globalAsset]));
    await tester.pumpAndSettle();

    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(find.text('Global ETF'), findsNothing);
    expect(client.queries, ['SWDA']);
  });

  testWidgets('lookup without portfolio preserves original behavior', (
    tester,
  ) async {
    final client = LookupTestClient();

    await tester.pumpWidget(
      lookupApp(
        client,
        portfolioAssets: const [],
        title: 'Filter Activity by asset',
      ),
    );
    await openLookup(tester);

    expect(find.text('Filter Activity by asset'), findsOneWidget);
    expect(find.text('Search for an asset.'), findsOneWidget);
    expect(find.text('Portfolio ETF'), findsNothing);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autofocus, isTrue);
    expect(client.queries, isEmpty);
  });

  testWidgets('clearing before debounce prevents HTTP request', (tester) async {
    final client = LookupTestClient();

    await tester.pumpWidget(lookupApp(client));
    await openLookup(tester);

    await tester.enterText(find.byType(TextField), 'SWDA');
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Portfolio ETF'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(client.queries, isEmpty);
    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(find.text('Global ETF'), findsNothing);
  });
}
