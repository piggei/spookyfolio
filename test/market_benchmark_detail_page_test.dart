import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/display_format.dart';
import 'package:spookyfolio/holding_price_chart.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/market_benchmark_detail.dart';
import 'package:spookyfolio/markets_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const benchmark = MarketBenchmark(
  symbol: '^GSPC',
  name: 'S&P 500',
  dataSource: 'YAHOO',
  trend50d: MarketTrend.down,
  trend200d: MarketTrend.up,
  distanceFromHigh: -0.05,
);

final quotes = [
  for (final (date, price) in [
    ('2024-12-31', 80.0),
    ('2025-12-30', 90.0),
    ('2026-01-15', 95.0),
    ('2026-06-30', 105.0),
    ('2026-09-30', 110.0),
    ('2026-11-30', 120.0),
    ('2026-12-15', 130.0),
    ('2026-12-30', 125.0),
  ])
    MarketBenchmarkQuote(
      date: DateTime.parse('${date}T00:00:00Z'),
      price: price,
    ),
];

class DetailApi {
  String? currency;
  int status = 200;
  int requests = 0;
  bool empty = false;
  Completer<void>? pending;

  late final PortfolioClient client = PortfolioClient(
    clientFactory: () => MockClient((request) async {
      requests++;

      expect(request.method, 'GET');

      expect(request.url.pathSegments, [
        'api',
        'v1',
        'asset',
        'YAHOO',
        '^GSPC',
      ]);

      expect(request.url.queryParameters, isEmpty);

      final gate = pending;

      if (gate != null) {
        await gate.future;
      }

      if (status != 200) {
        return http.Response('', status);
      }

      return http.Response(
        jsonEncode({
          'assetProfile': {
            'name': benchmark.name,
            'symbol': benchmark.symbol,
            'dataSource': benchmark.dataSource,
            'currency': ?currency,
          },
          'marketData': [
            if (!empty)
              for (final quote in quotes)
                {
                  'date': quote.date.toIso8601String(),
                  'marketPrice': quote.price,
                },
          ],
          'splits': [],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
}

Widget detailApp(DetailApi api, {ActivitySessionLease? lease}) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: appLocalizationDelegates,
  home: MarketBenchmarkDetailPage(
    benchmark: benchmark,
    serverUrl: 'https://example.test',
    jwt: 'jwt',
    client: api.client,
    sessionLease: lease,
  ),
);

Finder keyed(String key) => find.byKey(ValueKey(key));

HoldingPriceChart chart(WidgetTester tester) =>
    tester.widget<HoldingPriceChart>(keyed('market-benchmark-chart'));

DisplayFormat formatOf(WidgetTester tester) =>
    DisplayFormat.of(tester.element(find.byType(MarketBenchmarkDetailPage)));

Future<String> valueOf(WidgetTester tester, String key) async {
  final finder = keyed(key);

  final scrollable = find.descendant(
    of: keyed('market-benchmark-detail-list'),
    matching: find.byType(Scrollable),
  );

  await tester.scrollUntilVisible(finder, 150, scrollable: scrollable);

  await tester.pumpAndSettle();

  return tester.widget<Text>(finder).data!;
}

Future<void> selectPeriod(
  WidgetTester tester,
  MarketBenchmarkPeriod period,
) async {
  final finder = keyed('market-benchmark-period-${period.name}');

  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('all calendar periods retain their inclusive boundary', () {
    final expected = {
      MarketBenchmarkPeriod.oneMonth: 3,
      MarketBenchmarkPeriod.threeMonths: 4,
      MarketBenchmarkPeriod.sixMonths: 5,
      MarketBenchmarkPeriod.oneYear: 7,
      MarketBenchmarkPeriod.maximum: 8,
    };

    for (final entry in expected.entries) {
      final result = entry.key.filter(quotes);

      expect(result, hasLength(entry.value));
      expect(result.last.date, quotes.last.date);
    }
  });

  test('month subtraction clamps to leap-year February', () {
    final observations = [
      MarketBenchmarkQuote(date: DateTime.utc(2024, 2, 28), price: 90),
      MarketBenchmarkQuote(date: DateTime.utc(2024, 2, 29), price: 100),
      MarketBenchmarkQuote(date: DateTime.utc(2024, 3, 31), price: 110),
    ];

    final filtered = MarketBenchmarkPeriod.oneMonth.filter(observations);

    expect(filtered, hasLength(2));
    expect(filtered.first.date, DateTime.utc(2024, 2, 29));
  });

  test('month subtraction clamps to non-leap-year February', () {
    final observations = [
      MarketBenchmarkQuote(date: DateTime.utc(2025, 2, 27), price: 90),
      MarketBenchmarkQuote(date: DateTime.utc(2025, 2, 28), price: 100),
      MarketBenchmarkQuote(date: DateTime.utc(2025, 3, 31), price: 110),
    ];

    final filtered = MarketBenchmarkPeriod.oneMonth.filter(observations);

    expect(filtered, hasLength(2));
    expect(filtered.first.date, DateTime.utc(2025, 2, 28));
  });

  test('all periods safely accept an empty history', () {
    for (final period in MarketBenchmarkPeriod.values) {
      expect(period.filter([]), isEmpty);
    }
  });

  testWidgets('detail defaults to one year and market-only chart', (
    tester,
  ) async {
    final api = DetailApi();

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(api.requests, 1);
    expect(find.text('S&P 500'), findsOneWidget);

    final chip = tester.widget<ChoiceChip>(
      keyed('market-benchmark-period-oneYear'),
    );

    expect(chip.selected, isTrue);
    expect(chart(tester).marketOnly, isTrue);
    expect(chart(tester).points, hasLength(7));
    expect(chart(tester).currency, isNull);

    final latest = tester.widget<Text>(keyed('market-benchmark-latest')).data;

    expect(latest, formatOf(tester).price(125, null));

    expect(tester.takeException(), isNull);
  });

  testWidgets('period changes require no additional HTTP requests', (
    tester,
  ) async {
    final api = DetailApi();

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    final expected = {
      MarketBenchmarkPeriod.oneMonth: 3,
      MarketBenchmarkPeriod.threeMonths: 4,
      MarketBenchmarkPeriod.sixMonths: 5,
      MarketBenchmarkPeriod.oneYear: 7,
      MarketBenchmarkPeriod.maximum: 8,
    };

    for (final entry in expected.entries) {
      await selectPeriod(tester, entry.key);

      expect(chart(tester).points, hasLength(entry.value));
      expect(api.requests, 1);
    }

    expect(tester.takeException(), isNull);
  });

  testWidgets('period extrema follow the selected historical interval', (
    tester,
  ) async {
    final api = DetailApi();

    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    final format = formatOf(tester);

    await selectPeriod(tester, MarketBenchmarkPeriod.oneMonth);

    expect(
      await valueOf(tester, 'market-benchmark-minimum'),
      format.price(120, null),
    );

    expect(
      await valueOf(tester, 'market-benchmark-maximum'),
      format.price(130, null),
    );

    await selectPeriod(tester, MarketBenchmarkPeriod.maximum);

    expect(
      await valueOf(tester, 'market-benchmark-minimum'),
      format.price(80, null),
    );

    expect(
      await valueOf(tester, 'market-benchmark-maximum'),
      format.price(130, null),
    );

    expect(
      tester.widget<Text>(keyed('market-benchmark-latest')).data,
      format.price(125, null),
    );

    expect(api.requests, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit asset currency is retained', (tester) async {
    final api = DetailApi()..currency = 'EUR';

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(chart(tester).currency, 'EUR');

    expect(
      tester.widget<Text>(keyed('market-benchmark-latest')).data,
      formatOf(tester).price(125, 'EUR'),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('empty history retains benchmark metadata', (tester) async {
    final api = DetailApi()..empty = true;

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    expect(find.text('S&P 500'), findsOneWidget);
    expect(keyed('market-benchmark-ath'), findsOneWidget);
    expect(keyed('market-benchmark-latest'), findsNothing);
    expect(keyed('market-benchmark-chart'), findsNothing);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MarketBenchmarkDetailPage)),
    )!;

    expect(find.text(l10n.holdingPriceHistoryUnavailable), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  for (final status in [401, 403, 404, 503]) {
    testWidgets('HTTP $status can recover through retry', (tester) async {
      final api = DetailApi()..status = status;

      await tester.pumpWidget(detailApp(api));
      await tester.pumpAndSettle();

      expect(api.requests, 1);
      expect(find.text('S&P 500'), findsOneWidget);
      expect(keyed('market-benchmark-chart'), findsNothing);
      expect(keyed('market-benchmark-latest'), findsNothing);

      final l10n = AppLocalizations.of(
        tester.element(find.byType(MarketBenchmarkDetailPage)),
      )!;

      final expectedMessage = switch (status) {
        401 => l10n.commonSessionExpired,
        403 => l10n.marketsQuotesAccessDenied,
        404 => l10n.holdingPriceHistoryUnavailable,
        _ => l10n.marketsQuotesLoadFailed,
      };

      expect(find.text(expectedMessage), findsOneWidget);

      final retry = find.widgetWithText(OutlinedButton, l10n.commonRetry);

      expect(retry, findsOneWidget);

      api.status = 200;

      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(api.requests, 2);
      expect(keyed('market-benchmark-chart'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('invalidated session discards an outstanding response', (
    tester,
  ) async {
    final api = DetailApi()..pending = Completer<void>();

    final lease = ActivitySessionLease();

    await tester.pumpWidget(detailApp(api, lease: lease));
    await tester.pump();
    await tester.pump();

    expect(api.requests, 1);

    lease.invalidate();

    await tester.pump();

    api.pending!.complete();

    await tester.pumpAndSettle();

    expect(keyed('market-benchmark-detail'), findsNothing);
    expect(keyed('market-benchmark-chart'), findsNothing);
    expect(find.text('S&P 500'), findsNothing);
    expect(api.requests, 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());

    lease.dispose();
  });

  testWidgets('session invalidation removes previously loaded data', (
    tester,
  ) async {
    final api = DetailApi();
    final lease = ActivitySessionLease();

    await tester.pumpWidget(detailApp(api, lease: lease));
    await tester.pumpAndSettle();

    expect(keyed('market-benchmark-latest'), findsOneWidget);

    lease.invalidate();

    await tester.pumpAndSettle();

    expect(keyed('market-benchmark-detail'), findsNothing);
    expect(keyed('market-benchmark-latest'), findsNothing);
    expect(keyed('market-benchmark-chart'), findsNothing);

    expect(api.requests, 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());

    lease.dispose();
  });

  testWidgets('benchmark detail fits and scrolls on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = DetailApi();

    await tester.pumpWidget(detailApp(api));
    await tester.pumpAndSettle();

    final scrollable = find.descendant(
      of: keyed('market-benchmark-detail-list'),
      matching: find.byType(Scrollable),
    );

    await tester.scrollUntilVisible(
      keyed('market-benchmark-chart'),
      150,
      scrollable: scrollable,
    );

    await tester.pumpAndSettle();

    expect(chart(tester).marketOnly, isTrue);

    expect(
      await valueOf(tester, 'market-benchmark-maximum'),
      formatOf(tester).price(130, null),
    );

    expect(api.requests, 1);
    expect(tester.takeException(), isNull);
  });
}
