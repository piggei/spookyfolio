import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/markets_models.dart';
import 'package:spookyfolio/markets_page.dart';
import 'package:spookyfolio/markets_service.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/portfolio_client.dart';

class MarketsApi {
  final requests = <http.Request>[];
  String? mode = 'CNN';
  bool feature = true;
  bool permission = true;
  bool zen = false;
  bool hidden = false;
  bool stale = true;
  bool nullSentiment = false;
  bool failPortfolio = false;
  int sentimentStatus = 200;
  int benchmarkStatus = 200;
  double score = 64.2;
  String benchmarkName = 'S&P 500';
  Completer<http.Response>? pendingInfo;

  http.Response response(Object data) => http.Response(
    jsonEncode(data),
    200,
    headers: {'content-type': 'application/json'},
  );

  Map<String, Object?> get info => {
    if (mode != null) 'fearAndGreedMode': mode,
    'globalPermissions': [if (feature) 'enableFearAndGreedIndex'],
    'fearAndGreedStocksMarketPrice': score,
  };

  List<Map<String, Object>> get history => [
    {
      'date': DateTime.now().toUtc().subtract(const Duration(days: 2)).toIso8601String(),
      'value': 35,
    },
    {
      'date': DateTime.now().toUtc().subtract(const Duration(days: 1)).toIso8601String(),
      'value': score,
    },
  ];

  late final client = PortfolioClient(
    clientFactory: () => MockClient((request) async {
      requests.add(request);
      switch (request.url.path) {
        case '/api/v1/info':
          if (pendingInfo != null) return pendingInfo!.future;
          return response(info);
        case '/api/v1/user':
          return response({
            'id': 'user',
            'permissions': [if (permission) 'readMarketDataOfMarkets'],
            'scopes': ['portfolio:read:values', 'account:read'],
            'settings': {
              'baseCurrency': 'EUR',
              'performanceCalculationType': 'ROAI',
              'isRestrictedView': false,
              'viewMode': zen ? 'ZEN' : 'DEFAULT',
              'hideFearAndGreedIndex': hidden,
            },
          });
        case '/api/v1/benchmarks':
          if (benchmarkStatus != 200) return http.Response('', benchmarkStatus);
          return response({
            'benchmarks': [
              {
                'name': benchmarkName,
                'symbol': '^GSPC',
                'dataSource': 'YAHOO',
                'marketCondition': 'NEUTRAL_MARKET',
                'trend50d': 'UP',
                'trend200d': 'UNKNOWN',
                'performances': {
                  'allTimeHigh': {'performancePercent': -0.0142},
                },
              },
            ],
          });
        case '/api/v1/market-data/sentiment':
          if (sentimentStatus != 200) return http.Response('', sentimentStatus);
          return response({
            'sentiment': nullSentiment
                ? null
                : {
                    'score': score,
                    'source': 'FEAR_GREED_FLOW',
                    'updatedAt': DateTime.now().toUtc().toIso8601String(),
                    'stale': stale,
                    'historicalData': history,
                  },
          });
        case '/api/v1/market-data/markets':
          return response({
            'fearAndGreedIndex': {
              'STOCKS': {'marketPrice': score, 'historicalData': history},
            },
          });
        case '/api/v1/portfolio/details':
          if (failPortfolio) return http.Response('', 500);
          return response({'holdings': []});
        case '/api/v2/portfolio/performance':
          return response({
            'performance': {'currentValueInBaseCurrency': 1000},
            'chart': [
              {
                'date': '2026-01-01',
                'netPerformanceInPercentageWithCurrencyEffect': 0,
              },
            ],
          });
        default:
          throw StateError('Unexpected market test endpoint');
      }
    }),
  );

  int count(String path) => requests.where((r) => r.url.path == path).length;
  Future<MarketSentimentRead> read({bool ng = true, bool localZen = false}) =>
      MarketsService(client).loadSentiment(
        serverUrl: 'https://example.test',
        jwt: 'jwt',
        zen: localZen,
        isGhostfolioNg: ng,
      );
}

Widget marketsApp(
  MarketsApi api, {
  bool active = true,
  bool hidden = false,
  ActivitySessionLease? lease,
  int revision = 0,
  String jwt = 'jwt',
}) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: appLocalizationDelegates,
  home: Scaffold(
    body: MarketsPage(
      serverUrl: 'https://example.test',
      jwt: jwt,
      isGhostfolioNg: true,
      active: active,
      hideSentiment: hidden,
      sessionRevision: revision,
      client: api.client,
      sessionLease: lease,
    ),
  ),
);

Widget shellApp(MarketsApi api, {required bool ng}) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: appLocalizationDelegates,
  home: MobileShell(
    serverUrl: 'https://example.test',
    jwt: 'jwt',
    isGhostfolioNg: ng,
    client: api.client,
    onSignOut: () async {},
  ),
);

Finder destination(String name) => find.byKey(ValueKey('destination-$name'));

void main() {
  test('CNN mode uses the NG endpoint and preserves the actual source', () async {
    final api = MarketsApi();
    final result = await api.read();
    expect(result.visible, isTrue);
    expect(result.data!.source, 'FEAR_GREED_FLOW');
    expect(result.data!.score, 64.2);
    expect(result.data!.stale, isTrue);
    expect(api.requests.map((r) => r.url.path), [
      '/api/v1/info',
      '/api/v1/user',
      '/api/v1/market-data/sentiment',
    ]);
    expect(api.requests.every((r) => r.method == 'GET'), isTrue);
    expect(api.requests.every((r) => r.headers['authorization'] == 'Bearer jwt'), isTrue);
    expect(api.requests.every((r) => r.url.host == 'example.test'), isTrue);
  });

  test('standard legacy mode requests 365 historical days', () async {
    final api = MarketsApi()..mode = null;
    final result = await api.read(ng: false);
    expect(result.visible, isTrue);
    expect(result.data!.score, 64.2);
    expect(result.data!.history, hasLength(2));
    expect(api.requests.last.url.path, '/api/v1/market-data/markets');
    expect(api.requests.last.url.queryParameters, {'includeHistoricalData': '365'});
    expect(api.count('/api/v1/market-data/sentiment'), 0);
  });

  test('legacy without permission retains the public score, including zero', () async {
    final api = MarketsApi()
      ..mode = null
      ..permission = false
      ..score = 0;
    final result = await api.read(ng: false);
    expect(result.data!.score, 0);
    expect(result.data!.history, isEmpty);
    expect(api.count('/api/v1/market-data/markets'), 0);
  });

  test('local Zen, server Zen, global OFF and NG hide suppress sentiment', () async {
    final local = MarketsApi();
    expect((await local.read(localZen: true)).visible, isFalse);
    expect(local.requests, isEmpty);
    final off = MarketsApi()..mode = 'OFF';
    expect((await off.read()).visible, isFalse);
    expect(off.requests, hasLength(1));
    for (final api in [MarketsApi()..zen = true, MarketsApi()..hidden = true]) {
      expect((await api.read()).visible, isFalse);
      expect(api.count('/api/v1/market-data/sentiment'), 0);
      expect(api.count('/api/v1/market-data/markets'), 0);
    }
  });

  test('enabled but unavailable is distinct from hidden', () async {
    final api = MarketsApi()..nullSentiment = true;
    final result = await api.read();
    expect(result.visible, isTrue);
    expect(result.data, isNull);
  });

  test('CNN failure does not silently select legacy data', () async {
    final api = MarketsApi()..sentimentStatus = 404;
    await expectLater(api.read(), throwsA(isA<PortfolioApiException>()));
    expect(api.count('/api/v1/market-data/markets'), 0);
  });

  testWidgets('market page is lazy, retained, and fits a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = MarketsApi();

    await tester.pumpWidget(marketsApp(api, active: false));
    await tester.pump();
    expect(api.requests, isEmpty);
    await tester.pumpWidget(marketsApp(api));
    await tester.pumpAndSettle();
    expect(find.text('S&P 500'), findsOneWidget);
    expect(find.byKey(const ValueKey('markets-gauge')), findsOneWidget);
    expect(find.byKey(const ValueKey('markets-history')), findsOneWidget);
    expect(find.textContaining('FearGreedFlow'), findsOneWidget);
    expect(find.textContaining('Data may be outdated'), findsOneWidget);
    final reads = api.requests.length;

    await tester.pumpWidget(marketsApp(api, active: false));
    await tester.pumpAndSettle();
    await tester.pumpWidget(marketsApp(api));
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(reads));

    await tester.pumpWidget(marketsApp(api, hidden: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('markets-gauge')), findsNothing);
    expect(find.text('S&P 500'), findsOneWidget);
    expect(api.requests, hasLength(reads));
    expect(tester.takeException(), isNull);
  });

  testWidgets('sentiment error does not remove indices; retry is local', (tester) async {
    final api = MarketsApi()..sentimentStatus = 503;
    await tester.pumpWidget(marketsApp(api));
    await tester.pumpAndSettle();
    expect(find.text('S&P 500'), findsOneWidget);
    expect(find.text('Fear & Greed Index unavailable'), findsOneWidget);
    expect(find.byKey(const ValueKey('markets-gauge')), findsNothing);
    api.sentimentStatus = 200;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('markets-gauge')), findsOneWidget);
    expect(api.count('/api/v1/benchmarks'), 1);
    expect(api.count('/api/v1/market-data/sentiment'), 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('benchmark error does not remove the sentiment', (tester) async {
    final api = MarketsApi()..benchmarkStatus = 500;
    await tester.pumpWidget(marketsApp(api));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('markets-gauge')), findsOneWidget);
    expect(find.text('Could not load market indices.'), findsOneWidget);
    api.benchmarkStatus = 200;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('S&P 500'), findsOneWidget);
    expect(api.count('/api/v1/market-data/sentiment'), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalidated session stops the remaining sentiment requests', (tester) async {
    final pending = Completer<http.Response>();
    final api = MarketsApi()..pendingInfo = pending;
    final lease = ActivitySessionLease();
    addTearDown(lease.dispose);
    await tester.pumpWidget(marketsApp(api, lease: lease));
    await tester.pump();
    expect(api.count('/api/v1/info'), 1);
    lease.invalidate();
    pending.complete(api.response(api.info));
    await tester.pumpAndSettle();
    expect(api.count('/api/v1/user'), 0);
    expect(api.count('/api/v1/market-data/sentiment'), 0);
    expect(find.byKey(const ValueKey('markets-page')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final ng in [false, true]) {
    testWidgets('Markets is the final dashboard tab and refreshes independently (NG=$ng)', (tester) async {
      final api = MarketsApi()..mode = ng ? 'CNN' : null;
      await tester.pumpWidget(shellApp(api, ng: ng));
      await tester.pumpAndSettle();
      final navigation = tester.widget<NavigationBar>(
        find.byKey(const ValueKey('subsections-dashboard')),
      );
      expect(navigation.destinations.last.key, const ValueKey('destination-markets'));
      expect(api.count('/api/v1/benchmarks'), 0);
      final details = api.count('/api/v1/portfolio/details');
      final histories = api.count('/api/v2/portfolio/performance');

      await tester.tap(destination('markets'));
      await tester.pumpAndSettle();
      expect(find.text('S&P 500'), findsOneWidget);
      expect(find.byTooltip('Select account'), findsNothing);
      expect(api.count('/api/v1/benchmarks'), 1);

      await tester.tap(destination('overview'));
      await tester.pumpAndSettle();
      await tester.tap(destination('markets'));
      await tester.pumpAndSettle();
      expect(api.count('/api/v1/benchmarks'), 1);

      final refresh = tester.widget<RefreshIndicator>(
        find.byKey(const ValueKey('markets-pull-refresh')),
      );
      final result = refresh.onRefresh();
      await tester.pumpAndSettle();
      await result;
      expect(api.count('/api/v1/benchmarks'), 2);
      expect(api.count('/api/v1/portfolio/details'), details);
      expect(api.count('/api/v2/portfolio/performance'), histories);
      expect(api.requests.where((r) => r.url.path == '/api/v1/benchmarks').every((r) => r.url.queryParameters.isEmpty), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Markets remains available after initial portfolio failure', (tester) async {
    final api = MarketsApi()..failPortfolio = true;
    await tester.pumpWidget(shellApp(api, ng: true));
    await tester.pumpAndSettle();
    expect(destination('markets'), findsOneWidget);
    await tester.tap(destination('markets'));
    await tester.pumpAndSettle();
    expect(find.text('S&P 500'), findsOneWidget);
    expect(find.byKey(const ValueKey('markets-gauge')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
