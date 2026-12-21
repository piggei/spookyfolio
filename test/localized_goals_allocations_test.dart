import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/allocation_chart.dart';
import 'package:spookyfolio/allocation_world_map.dart';
import 'package:spookyfolio/allocations_page.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/localized_portfolio_labels.dart';
import 'package:spookyfolio/portfolio_allocations.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_targets_page.dart';
import 'package:spookyfolio/portfolio_targets_service.dart';

import 'portfolio_targets_service_test.dart' as fixtures;
import 'support/local_map_bundle.dart';

Widget _app(ValueNotifier<Locale> locale, Widget child) =>
    ValueListenableBuilder<Locale>(
      valueListenable: locale,
      builder: (context, value, child) => MaterialApp(
        locale: value,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: Scaffold(body: child),
      ),
      child: child,
    );

class _CountingMapBundle extends LocalMapBundle {
  int mapLoads = 0;

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    if (key == 'assets/maps/world_110m.json') mapLoads++;
    return super.loadString(key, cache: cache);
  }
}

void main() {
  testWidgets('presentation masks target total without reloading data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final locale = ValueNotifier(const Locale('en'));
    addTearDown(locale.dispose);
    final api = fixtures.FakeTargetsClient(profiles: [fixtures.makeProfile()]);
    final future = PortfolioTargetsService(api)
        .load(serverUrl: 'https://example.test', jwt: 'test-jwt');
    Widget page(bool presentation) => _app(
      locale,
      PortfolioTargetsPage(
        future: future,
        contextRevision: 1,
        presentation: presentation,
        onRetry: () => fail('Unexpected retry'),
        onAccountChanged: (_) => fail('Unexpected account change'),
      ),
    );
    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    final total = find.byKey(const ValueKey('goals-total-value'));
    final original = tester.widget<Text>(total).data!;
    expect(original, contains(' EUR'));
    final reads = (api.profileReads, api.catalogReads, api.globalReads);
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, '••••••');
    expect(find.text(original, skipOffstage: false), findsNothing);
    expect((api.profileReads, api.catalogReads, api.globalReads), reads);
    expect(tester.takeException(), isNull);
  });

  testWidgets('goals retain loaded account and do not repeat financial reads', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final locale = ValueNotifier(const Locale('en'));
    addTearDown(locale.dispose);
    final api = fixtures.FakeTargetsClient(
      profiles: [fixtures.makeProfile()],
      catalog: const [
        PortfolioAccount(
          id: fixtures.firstAccount,
          name: 'Equity',
          currency: 'EUR',
        ),
        PortfolioAccount(
          id: fixtures.secondAccount,
          name: 'My personal account',
          currency: 'EUR',
        ),
      ],
    );
    final future = PortfolioTargetsService(api).load(
      serverUrl: 'https://example.test',
      jwt: 'test-jwt',
      accountId: fixtures.firstAccount,
    );
    var selections = 0;
    var retries = 0;
    final page = PortfolioTargetsPage(
      future: future,
      contextRevision: 1,
      onRetry: () => retries++,
      onAccountChanged: (_) => selections++,
    );
    await tester.pumpWidget(_app(locale, page));
    await tester.pumpAndSettle();
    final counts = (api.profileReads, api.catalogReads, api.globalReads);
    expect(api.accountReads, [fixtures.firstAccount]);
    final selector = find.byKey(const ValueKey('goals-account-selector'));
    expect(
      tester.widget<DropdownButton<String>>(selector).value,
      fixtures.firstAccount,
    );
    expect(find.text('Moderate'), findsOneWidget);
    expect(find.text('Equity (EUR)'), findsOneWidget);

    locale.value = const Locale('it');
    await tester.pumpAndSettle();
    expect(find.text('Obiettivi'), findsOneWidget);
    expect(find.text('Obiettivo del portafoglio'), findsOneWidget);
    expect(find.text('Moderate'), findsOneWidget);
    expect(find.text('Equity (EUR)'), findsOneWidget);
    expect(
      tester.widget<DropdownButton<String>>(selector).value,
      fixtures.firstAccount,
    );
    expect((api.profileReads, api.catalogReads, api.globalReads), counts);
    expect(api.accountReads, [fixtures.firstAccount]);
    expect((selections, retries), (0, 0));
    expect(
      tester
          .widget<PortfolioTargetsPage>(find.byType(PortfolioTargetsPage))
          .future,
      same(future),
    );
  });

  testWidgets('goals read status follows the current language', (tester) async {
    final locale = ValueNotifier(const Locale('en'));
    addTearDown(locale.dispose);
    var retries = 0;
    final content = PortfolioTargetsContent(
      data: const PortfolioTargetsData(
        status: PortfolioTargetsReadStatus.valuationError,
      ),
      baseCurrency: 'EUR',
      onRetry: () => retries++,
      onAccountChanged: (_) => fail('Unexpected account change'),
    );
    await tester.pumpWidget(_app(locale, content));
    await tester.pumpAndSettle();
    expect(
      find.text('Ghostfolio reports incomplete portfolio valuations.'),
      findsOneWidget,
    );
    locale.value = const Locale('it');
    await tester.pumpAndSettle();
    expect(
      find.text('Ghostfolio segnala valutazioni incomplete del portafoglio.'),
      findsOneWidget,
    );
    expect(
      find.text('Ghostfolio reports incomplete portfolio valuations.'),
      findsNothing,
    );
    expect(retries, 0);
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(retries, 1);
  });

  testWidgets('allocation error stays semantic after changing language', (
    tester,
  ) async {
    final locale = ValueNotifier(const Locale('en'));
    addTearDown(locale.dispose);
    final pending = Completer<PortfolioSnapshot>();
    var retries = 0;
    final page = AllocationsPage(
      future: pending.future,
      baseCurrency: 'EUR',
      contextRevision: 1,
      onRetry: () => retries++,
    );
    await tester.pumpWidget(_app(locale, page));
    pending.completeError(
      const PortfolioApiException(
        'Technical server body must not become user text',
        statusCode: 401,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Session expired or access denied'), findsOneWidget);
    locale.value = const Locale('it');
    await tester.pumpAndSettle();
    final italian = lookupAppLocalizations(const Locale('it'));
    expect(find.text(italian.allocationsLoadFailed), findsOneWidget);
    expect(find.text(italian.portfolioAccessDenied), findsOneWidget);
    expect(find.textContaining('Technical server body'), findsNothing);
    expect(retries, 0);
    expect(
      tester.widget<AllocationsPage>(find.byType(AllocationsPage)).future,
      same(pending.future),
    );
  });

  testWidgets(
    'expanded categories and inspection sheet survive language change',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      final data = AllocationBreakdown(
        unit: AllocationUnit.baseCurrency,
        basis: AllocationBasis.portfolio,
        buckets: [
          for (var i = 0; i < 6; i++)
            AllocationBucket(
              id: 'USER-$i',
              label: i == 0 ? 'Equity' : 'Asset $i',
              value: 10,
            ),
        ],
      );
      final chart = AllocationChart(
        id: 'holding',
        title: 'User chart',
        data: data,
        currency: 'EUR',
      );
      await tester.pumpWidget(
        _app(locale, SingleChildScrollView(child: chart)),
      );
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(AllocationChart));
      await tester.tap(find.text('Show all 6 categories'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('allocation-row-holding-USER-5')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('allocation-row-holding-USER-0')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Identifier: USER-0'), findsOneWidget);

      locale.value = const Locale('it');
      await tester.pumpAndSettle();
      expect(find.text('Identificativo: USER-0'), findsOneWidget);
      expect(find.text('Identifier: USER-0'), findsNothing);
      expect(find.text('Equity'), findsWidgets);
      expect(tester.state(find.byType(AllocationChart)), same(state));
      await tester.tap(find.text('Chiudi'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('allocation-row-holding-USER-5')),
        findsOneWidget,
      );
      expect(find.text('Mostra meno categorie'), findsOneWidget);
    },
  );

  testWidgets('map preserves country selection and loads its asset once', (
    tester,
  ) async {
    final locale = ValueNotifier(const Locale('en'));
    addTearDown(locale.dispose);
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bundle = _CountingMapBundle();
    const data = AllocationBreakdown(
      unit: AllocationUnit.baseCurrency,
      basis: AllocationBasis.nonCashHoldings,
      buckets: [AllocationBucket(id: 'US', label: 'United States', value: 100)],
    );
    final map = DefaultAssetBundle(
      bundle: bundle,
      child: const AllocationWorldMap(data: data, currency: 'EUR'),
    );
    await tester.pumpWidget(_app(locale, map));
    await tester.pumpAndSettle();
    final selector = find.byKey(const ValueKey('allocation-country-selector'));
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('US · United States').last);
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(AllocationWorldMap));
    expect(bundle.mapLoads, 1);

    locale.value = const Locale('it');
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(AllocationWorldMap)), same(state));
    expect(tester.widget<DropdownButton<String>>(selector).value, 'US');
    expect(find.text('US · Stati Uniti'), findsOneWidget);
    expect(bundle.mapLoads, 1);
    expect(tester.takeException(), isNull);
  });

  test(
    'taxonomy lookup is scoped and preserves custom identifiers and labels',
    () {
      const namedAccount = AllocationBucket(
        id: 'EQUITY',
        label: 'Equity',
        value: 42,
      );
      const unknownCountry = AllocationBucket(
        id: 'CUSTOM',
        label: 'My region',
        value: 42,
      );
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        expect(
          allocationLabel(namedAccount, l10n: l10n, category: 'account'),
          'Equity',
        );
        expect(
          allocationLabel(namedAccount, l10n: l10n, category: 'holding'),
          'Equity',
        );
        expect(
          allocationLabel(namedAccount, l10n: l10n, category: 'asset-class'),
          l10n.taxonomyEquity,
        );
        expect(
          allocationLabel(unknownCountry, l10n: l10n, category: 'country'),
          'My region',
        );
        expect(
          localizeAssetClass(l10n, 'CUSTOM', fallback: 'My class'),
          'My class',
        );
        expect(
          localizeAssetSubclass(l10n, 'CUSTOM', fallback: 'My subclass'),
          'My subclass',
        );
        expect(localizeCountry(l10n, 'US'), l10n.countryUS);
      }
    },
  );
}
