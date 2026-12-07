import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/asset_lookup_models.dart';
import 'package:spookyfolio/asset_lookup_sheet.dart';
import 'package:spookyfolio/portfolio_client.dart';

const incomplete = AssetLookupItem(
  symbol: 'VWCE.MI',
  currency: '',
  name: 'Portfolio ETF',
);

const incompleteWithSource = AssetLookupItem(
  symbol: 'VWCE.MI',
  currency: '',
  dataSource: 'YAHOO',
  name: 'Portfolio ETF',
);

const yahoo = AssetLookupItem(
  symbol: 'VWCE.MI',
  currency: 'EUR',
  dataSource: 'YAHOO',
  name: 'Yahoo ETF',
);

const otherSource = AssetLookupItem(
  symbol: 'VWCE.MI',
  currency: 'USD',
  dataSource: 'OTHER',
  name: 'Other ETF',
);

const unrelated = AssetLookupItem(
  symbol: 'SWDA.MI',
  currency: 'EUR',
  dataSource: 'YAHOO',
  name: 'Unrelated ETF',
);

class ResolutionClient extends PortfolioClient {
  final queries = <String>[];
  final responses = <Completer<AssetLookupResults>>[];

  @override
  Future<AssetLookupResults> lookupAssets({
    required String serverUrl,
    required String jwt,
    required String query,
  }) {
    queries.add(query);
    final response = Completer<AssetLookupResults>();
    responses.add(response);
    return response.future;
  }

  void complete(int index, List<AssetLookupItem> items) {
    responses[index].complete(AssetLookupResults(items));
  }
}

class ResolutionHarness extends StatefulWidget {
  const ResolutionHarness({
    super.key,
    required this.client,
    required this.assets,
    this.enabled = true,
  });

  final ResolutionClient client;
  final List<AssetLookupItem> assets;
  final bool enabled;

  @override
  State<ResolutionHarness> createState() => _ResolutionHarnessState();
}

class _ResolutionHarnessState extends State<ResolutionHarness> {
  AssetLookupItem? selected;
  bool returned = false;

  Future<void> open() async {
    final result = await showModalBottomSheet<AssetLookupItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AssetLookupSheet(
        serverUrl: 'https://ghostfol.io',
        jwt: 'test',
        client: widget.client,
        portfolioAssets: widget.assets,
        resolveIncompletePortfolioAssets: widget.enabled,
        title: 'Select instrument',
      ),
    );

    if (!mounted) return;
    setState(() {
      selected = result;
      returned = true;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ElevatedButton(onPressed: open, child: const Text('Open lookup')),
    ),
  );
}

Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(find.text('Open lookup'));
  await tester.pumpAndSettle();
}

Future<void> resolve(WidgetTester tester) async {
  await tester.tap(find.text('Portfolio ETF'));
  await tester.pump();
}

void main() {
  testWidgets('unique exact match returns complete asset', (tester) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incomplete],
        ),
      ),
    );

    await openSheet(tester);
    expect(client.queries, isEmpty);

    await resolve(tester);
    expect(client.queries, ['VWCE.MI']);

    client.complete(0, [unrelated, yahoo]);
    await tester.pumpAndSettle();

    expect(key.currentState!.returned, isTrue);
    expect(key.currentState!.selected?.symbol, 'VWCE.MI');
    expect(key.currentState!.selected?.dataSource, 'YAHOO');
    expect(key.currentState!.selected?.currency, 'EUR');
  });

  testWidgets('identical results do not create ambiguity', (tester) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incomplete],
        ),
      ),
    );

    await openSheet(tester);
    await resolve(tester);

    client.complete(0, [yahoo, yahoo]);
    await tester.pumpAndSettle();

    expect(key.currentState!.selected?.dataSource, 'YAHOO');
    expect(key.currentState!.returned, isTrue);
  });

  testWidgets('different sources require explicit selection', (tester) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incomplete],
        ),
      ),
    );

    await openSheet(tester);
    await resolve(tester);

    client.complete(0, [yahoo, otherSource]);
    await tester.pumpAndSettle();

    expect(key.currentState!.returned, isFalse);
    expect(
      find.text('Multiple matching instruments. Select one.'),
      findsOneWidget,
    );
    expect(find.text('Yahoo ETF'), findsOneWidget);
    expect(find.text('Other ETF'), findsOneWidget);

    await tester.tap(find.text('Other ETF'));
    await tester.pumpAndSettle();

    expect(key.currentState!.selected?.dataSource, 'OTHER');
    expect(key.currentState!.selected?.currency, 'USD');
  });

  testWidgets('known source excludes other sources', (tester) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incompleteWithSource],
        ),
      ),
    );

    await openSheet(tester);
    await resolve(tester);

    client.complete(0, [otherSource, yahoo]);
    await tester.pumpAndSettle();

    expect(key.currentState!.selected?.dataSource, 'YAHOO');
    expect(key.currentState!.selected?.currency, 'EUR');
  });

  testWidgets('no exact match does not return an asset', (tester) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incomplete],
        ),
      ),
    );

    await openSheet(tester);
    await resolve(tester);

    client.complete(0, [unrelated]);
    await tester.pumpAndSettle();

    expect(key.currentState!.returned, isFalse);
    expect(
      find.text('Instrument metadata unavailable. Search manually.'),
      findsOneWidget,
    );
  });

  testWidgets('disabled resolver performs no HTTP', (tester) async {
    final client = ResolutionClient();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          client: client,
          assets: const [incomplete],
          enabled: false,
        ),
      ),
    );

    await openSheet(tester);

    final tile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Portfolio ETF'),
    );

    expect(tile.enabled, isFalse);
    expect(client.queries, isEmpty);
  });

  testWidgets('stale resolver response cannot replace a newer search', (
    tester,
  ) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incomplete],
        ),
      ),
    );

    await openSheet(tester);
    await resolve(tester);

    expect(client.queries, ['VWCE.MI']);

    await tester.enterText(find.byType(TextField), 'SWDA');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(client.queries, ['VWCE.MI', 'SWDA']);

    client.complete(0, [yahoo]);
    await tester.pump();

    expect(key.currentState!.returned, isFalse);
    expect(find.text('Yahoo ETF'), findsNothing);

    client.complete(1, [unrelated]);
    await tester.pumpAndSettle();

    expect(find.text('Unrelated ETF'), findsOneWidget);
    expect(key.currentState!.returned, isFalse);
  });

  testWidgets('closing lookup ignores late resolver response', (tester) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incomplete],
        ),
      ),
    );

    await openSheet(tester);
    await resolve(tester);

    expect(client.queries, ['VWCE.MI']);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(key.currentState!.returned, isTrue);
    expect(key.currentState!.selected, isNull);

    client.complete(0, [yahoo]);
    await tester.pumpAndSettle();

    expect(key.currentState!.selected, isNull);
    expect(find.byType(AssetLookupSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ambiguous resolution can return to portfolio', (tester) async {
    final client = ResolutionClient();
    final key = GlobalKey<_ResolutionHarnessState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ResolutionHarness(
          key: key,
          client: client,
          assets: const [incomplete],
        ),
      ),
    );

    await openSheet(tester);
    await resolve(tester);

    client.complete(0, [yahoo, otherSource]);
    await tester.pumpAndSettle();

    expect(
      find.text('Multiple matching instruments. Select one.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Back to portfolio'));
    await tester.pumpAndSettle();

    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(find.text('Yahoo ETF'), findsNothing);
    expect(find.text('Other ETF'), findsNothing);
    expect(key.currentState!.returned, isFalse);
    expect(client.queries, ['VWCE.MI']);
  });
}
