import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/allocations_page.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'support/local_map_bundle.dart';

const account = '11111111-2222-3333-4444-555555555555';
Map<String, dynamic> body([String marker = 'Current allocation']) {
  final json = jsonDecode(
    File('test/fixtures/dashboard_portfolio.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  json['accounts'] = {
    account: {'name': marker, 'currency': 'EUR', 'valueInBaseCurrency': 1000},
  };
  return json;
}

http.Response response(Object json) => http.Response(
  jsonEncode(json),
  200,
  headers: {'content-type': 'application/json'},
);

class Api {
  final requests = <http.Request>[];
  bool failProfile = false;
  String profileCurrency = 'EUR';
  Future<http.Response> Function(http.Request)? allocations;
  late final client = PortfolioClient(
    clientFactory: () => MockClient((request) async {
      requests.add(request);
      switch (request.url.path) {
        case '/api/v1/user':
          if (failProfile) return http.Response('', 500);
          return response({
            'id': 'user',
            'settings': {
              'baseCurrency': profileCurrency,
              'performanceCalculationType': 'ROAI',
            },
          });
        case '/api/v1/portfolio/details':
          if (request.url.queryParameters['withMarkets'] == 'true') {
            return allocations?.call(request) ?? response(body());
          }
          return response(body('Ordinary snapshot'));
        case '/api/v2/portfolio/performance':
          return response({
            'performance': {'currentValueInBaseCurrency': 1000},
            'chart': [
              {
                'date': '2026-01-01',
                'netPerformanceInPercentageWithCurrencyEffect': 0,
              },
              {
                'date': '2026-02-01',
                'netPerformanceInPercentageWithCurrencyEffect': .1,
              },
            ],
          });
        case '/api/v1/accounts':
          return response({
            'accounts': [
              {
                'id': account,
                'name': 'Brokerage filter',
                'currency': 'EUR',
                'valueInBaseCurrency': 1000,
              },
            ],
          });
        case '/api/v1/activities':
          return response({'activities': [], 'count': 0});
        default:
          throw StateError('Unexpected request ${request.url}');
      }
    }),
  );
  int count(String path) => requests.where((r) => r.url.path == path).length;
  List<http.Request> get allocationRequests => requests
      .where((r) => r.url.queryParameters['withMarkets'] == 'true')
      .toList();
  int get ordinaryDetails => requests
      .where(
        (r) =>
            r.url.path == '/api/v1/portfolio/details' &&
            !r.url.queryParameters.containsKey('withMarkets'),
      )
      .length;
}

Widget app(
  Api api, {
  String jwt = 'jwt',
  String server = 'https://ghostfol.io',
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: DefaultAssetBundle(
    bundle: LocalMapBundle(),
    child: MobileShell(
      serverUrl: server,
      jwt: jwt,
      client: api.client,
      onSignOut: () async {},
    ),
  ),
);
Future<void> allocations(WidgetTester tester, {bool settle = true}) async {
  await tester.tap(find.byKey(const ValueKey('destination-allocations')));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> section(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('main-navigation')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('section-$name')));
  await tester.pumpAndSettle();
}

Future<void> refresh(WidgetTester tester, {bool settle = true}) async {
  tester
      .state<RefreshIndicatorState>(
        find.byType(RefreshIndicator).hitTestable().last,
      )
      .show()
      .ignore();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  if (settle) await tester.pumpAndSettle();
}

Future<void> chooseAccount(WidgetTester tester, {bool settle = true}) async {
  await tester.tap(find.byTooltip('Select account'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text('Brokerage filter').last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  if (settle) await tester.pumpAndSettle();
}

String currentMarker(WidgetTester tester) => tester
    .widget<AllocationsContent>(find.byType(AllocationsContent))
    .snapshot
    .accounts!
    .values
    .single
    .name!;

Future<void> pullAllocations(WidgetTester tester) async {
  final page = find.byKey(const PageStorageKey('allocations-page'));

  expect(page, findsOneWidget);

  final scrollable = find
      .descendant(
        of: page,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first;

  final position = tester.state<ScrollableState>(scrollable).position;

  position.jumpTo(position.minScrollExtent);
  await tester.pumpAndSettle();

  expect(position.pixels, position.minScrollExtent);

  final bounds = tester.getRect(page);
  final gesture = await tester.startGesture(
    Offset(bounds.left + 25, bounds.top + 55),
  );

  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(const Offset(0, 35));
    await tester.pump(const Duration(milliseconds: 20));
  }

  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('Allocations follows remote base currency', (tester) async {
    final api = Api();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);

    final content = find.byType(AllocationsContent);

    expect(tester.widget<AllocationsContent>(content).baseCurrency, 'EUR');

    api.profileCurrency = 'USD';
    api.allocations = (_) async => response(body('USD allocation'));

    await pullAllocations(tester);
    await tester.pumpAndSettle();

    expect(currentMarker(tester), 'USD allocation');
    expect(tester.widget<AllocationsContent>(content).baseCurrency, 'USD');
    expect(api.allocationRequests, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Allocations retries after a mid-read currency change', (
    tester,
  ) async {
    final api = Api();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);

    final pending = Completer<http.Response>();
    api.allocations = (_) => pending.future;

    await pullAllocations(tester);

    expect(api.allocationRequests, hasLength(2));

    api.profileCurrency = 'GBP';
    api.allocations = (_) async => response(body('Verified GBP allocation'));

    pending.complete(response(body('Discarded allocation')));

    await tester.pumpAndSettle();

    expect(api.allocationRequests, hasLength(3));
    expect(currentMarker(tester), 'Verified GBP allocation');
    expect(
      tester
          .widget<AllocationsContent>(find.byType(AllocationsContent))
          .baseCurrency,
      'GBP',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Allocations retains verified currency during refresh', (
    tester,
  ) async {
    final api = Api();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);

    api.profileCurrency = 'USD';

    final pending = Completer<http.Response>();
    api.allocations = (_) => pending.future;

    await pullAllocations(tester);

    expect(currentMarker(tester), 'Current allocation');
    expect(
      tester
          .widget<AllocationsContent>(find.byType(AllocationsContent))
          .baseCurrency,
      'EUR',
    );

    pending.complete(response(body('Updated allocation')));
    await tester.pumpAndSettle();

    expect(currentMarker(tester), 'Updated allocation');
    expect(
      tester
          .widget<AllocationsContent>(find.byType(AllocationsContent))
          .baseCurrency,
      'USD',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Allocations rejects data after final profile failure', (
    tester,
  ) async {
    final api = Api();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);

    final pending = Completer<http.Response>();
    api.allocations = (_) => pending.future;

    await pullAllocations(tester);

    api.failProfile = true;
    pending.complete(response(body('Unverified allocation')));

    await tester.pumpAndSettle();

    expect(find.byType(AllocationsContent), findsNothing);
    expect(find.text('Could not load allocations.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    api.failProfile = false;
    api.profileCurrency = 'GBP';
    api.allocations = (_) async => response(body('Recovered allocation'));

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(currentMarker(tester), 'Recovered allocation');
    expect(
      tester
          .widget<AllocationsContent>(find.byType(AllocationsContent))
          .baseCurrency,
      'GBP',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Shared snapshot refresh publishes verified allocations', (
    tester,
  ) async {
    final api = Api();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);

    await tester.tap(find.byKey(const ValueKey('destination-overview')));
    await tester.pumpAndSettle();

    final profiles = api.count('/api/v1/user');
    final histories = api.count('/api/v2/portfolio/performance');
    final enriched = api.allocationRequests.length;
    final ordinary = api.ordinaryDetails;

    api.profileCurrency = 'USD';
    api.allocations = (_) async => response(body('Shared USD allocation'));

    await refresh(tester);
    await allocations(tester);

    expect(currentMarker(tester), 'Shared USD allocation');
    expect(
      tester
          .widget<AllocationsContent>(find.byType(AllocationsContent))
          .baseCurrency,
      'USD',
    );

    expect(api.count('/api/v1/user'), profiles + 2);
    expect(api.count('/api/v2/portfolio/performance'), histories + 1);
    expect(api.allocationRequests, hasLength(enriched + 1));
    expect(api.ordinaryDetails, ordinary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('allocation gesture failure stops indicator and permits retry', (
    tester,
  ) async {
    final api = Api();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);
    final pending = Completer<http.Response>();
    api.allocations = (_) => pending.future;
    await pullAllocations(tester);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    pending.complete(http.Response('', 500));
    await tester.pumpAndSettle();
    expect(find.text('Could not load allocations.'), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
    api.allocations = (_) async => response(body('Recovered allocation'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(currentMarker(tester), 'Recovered allocation');
    expect(api.allocationRequests, hasLength(3));
    expect(api.ordinaryDetails, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('allocation gesture preserves account filter', (tester) async {
    final api = Api();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await chooseAccount(tester);
    await allocations(tester);

    expect(api.allocationRequests, hasLength(1));

    final profiles = api.count('/api/v1/user');
    final performance = api.count('/api/v2/portfolio/performance');
    final ordinary = api.ordinaryDetails;

    api.allocations = (_) async => response(body('Gesture allocation'));

    await pullAllocations(tester);
    await tester.pumpAndSettle();

    expect(api.allocationRequests, hasLength(2));
    expect(api.allocationRequests.last.url.queryParameters, {
      'withMarkets': 'true',
      'accounts': account,
    });
    expect(currentMarker(tester), 'Gesture allocation');
    expect(find.text('Account: Brokerage filter'), findsOneWidget);
    expect(api.count('/api/v1/user'), profiles + 2);
    expect(api.count('/api/v2/portfolio/performance'), performance);
    expect(api.ordinaryDetails, ordinary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('allocation gesture retains content during pending refresh', (
    tester,
  ) async {
    final api = Api();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);

    final content = find.byType(AllocationsContent);
    final originalState = tester.state(content);

    final pending = Completer<http.Response>();
    api.allocations = (_) => pending.future;

    await pullAllocations(tester);

    expect(api.allocationRequests, hasLength(2));
    expect(content, findsOneWidget);
    expect(tester.state(content), same(originalState));
    expect(currentMarker(tester), 'Current allocation');
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('allocations-loading')), findsNothing);

    pending.complete(response(body('Updated allocation')));
    await tester.pumpAndSettle();

    expect(currentMarker(tester), 'Updated allocation');
    expect(tester.state(content), same(originalState));
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(api.allocationRequests, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('allocation gesture cannot publish previous account data', (
    tester,
  ) async {
    final api = Api();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await allocations(tester);

    final old = Completer<http.Response>();
    final filtered = Completer<http.Response>();

    api.allocations = (request) =>
        request.url.queryParameters['accounts'] == account
        ? filtered.future
        : old.future;

    await pullAllocations(tester);

    expect(api.allocationRequests, hasLength(2));
    expect(currentMarker(tester), 'Current allocation');

    await chooseAccount(tester, settle: false);

    expect(api.allocationRequests, hasLength(3));

    filtered.complete(response(body('Filtered allocation')));
    await tester.pumpAndSettle();

    expect(currentMarker(tester), 'Filtered allocation');
    expect(find.text('Account: Brokerage filter'), findsOneWidget);

    old.complete(response(body('Stale allocation')));
    await tester.pumpAndSettle();

    expect(currentMarker(tester), 'Filtered allocation');
    expect(api.allocationRequests, hasLength(3));
    expect(api.ordinaryDetails, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Dashboard navigation loads lazily and retains Allocations without duplicate requests',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      expect(api.allocationRequests, isEmpty);
      expect(api.ordinaryDetails, 1);
      expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
      expect(
        tester
            .widget<NavigationBar>(find.byType(NavigationBar))
            .destinations
            .cast<NavigationDestination>()
            .map((d) => d.label),
        ['Overview', 'Earnings', 'Allocations', 'Markets'],
      );
      await allocations(tester);
      expect(api.allocationRequests, hasLength(1));
      expect(find.byType(AllocationsContent), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      await tester.tap(find.byKey(const ValueKey('destination-overview')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
      await allocations(tester);
      await section(tester, 'portfolio');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AllocationsContent), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      expect(api.allocationRequests, hasLength(1));
      expect(api.count('/api/v1/user'), 4);
    },
  );

  testWidgets('Dashboard horizontal swipes synchronize the bottom selection', (
    tester,
  ) async {
    final api = Api();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(400, 140), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(400, 140), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    expect(find.byType(AllocationsContent), findsOneWidget);
    await tester.dragFrom(const Offset(200, 140), const Offset(600, 0));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(200, 140), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(api.allocationRequests, hasLength(1));
  });

  testWidgets(
    'global filter is sent to the allocation REST request and retains the active subsection',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await chooseAccount(tester);
      await allocations(tester);
      expect(api.allocationRequests.single.url.queryParameters, {
        'withMarkets': 'true',
        'accounts': account,
      });
      expect(
        api.allocationRequests.single.headers['authorization'],
        'Bearer jwt',
      );
      expect(find.text('Account: Brokerage filter'), findsOneWidget);
      expect(currentMarker(tester), 'Current allocation');
      await refresh(tester);
      expect(api.allocationRequests, hasLength(2));
      expect(
        api.allocationRequests.every(
          (r) => r.url.queryParameters['accounts'] == account,
        ),
        isTrue,
      );
      // Initial snapshot, verified selector catalog, filtered snapshot,
      // allocations and shared refresh: five reads, two observations each.
      expect(api.count('/api/v1/user'), 10);
      expect(api.ordinaryDetails, 2);
    },
  );

  testWidgets(
    'account changes during loading discard old responses and share one enriched request',
    (tester) async {
      final old = Completer<http.Response>();
      final filtered = Completer<http.Response>();
      final api = Api();
      api.allocations = (request) =>
          request.url.queryParameters['accounts'] == account
          ? filtered.future
          : old.future;
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await allocations(tester, settle: false);
      expect(find.byKey(const ValueKey('allocations-loading')), findsOneWidget);
      await chooseAccount(tester, settle: false);
      expect(api.allocationRequests, hasLength(2));
      expect(api.ordinaryDetails, 1);
      filtered.complete(response(body('Filtered allocation')));
      await tester.pumpAndSettle();
      expect(currentMarker(tester), 'Filtered allocation');
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      old.complete(response(body('Stale allocation')));
      await tester.pumpAndSettle();
      expect(currentMarker(tester), 'Filtered allocation');
      expect(api.ordinaryDetails, 1);
      // Snapshot 2 + obsolete allocation first observation 1 + selector 2
      // + replacement snapshot 2. Superseded request makes no final call.
      expect(api.count('/api/v1/user'), 7);
    },
  );

  testWidgets(
    'pull-to-refresh updates allocations only and coalesces overlapping gestures',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await allocations(tester);
      final pending = Completer<http.Response>();
      api.allocations = (_) => pending.future;
      await refresh(tester, settle: false);
      await refresh(tester, settle: false);
      expect(api.allocationRequests, hasLength(2));
      pending.complete(response(body('Latest refresh')));
      await tester.pumpAndSettle();
      expect(currentMarker(tester), 'Latest refresh');
      expect(api.count('/api/v1/user'), 6);
      expect(api.count('/api/v2/portfolio/performance'), 1);
      expect(api.ordinaryDetails, 1);
      expect(api.allocationRequests, hasLength(2));
    },
  );

  testWidgets(
    'allocation errors have local retry and do not reload unrelated data',
    (tester) async {
      final api = Api();
      api.allocations = (_) async => http.Response('', 500);
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await allocations(tester);
      expect(find.text('Could not load allocations.'), findsOneWidget);
      api.allocations = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byType(AllocationsContent), findsOneWidget);
      expect(api.allocationRequests, hasLength(2));
      expect(api.count('/api/v1/user'), 5);
      expect(api.count('/api/v2/portfolio/performance'), 1);
    },
  );

  for (final changeServer in [false, true]) {
    testWidgets(
      'session ${changeServer ? 'server' : 'JWT'} change isolates pending allocation data',
      (tester) async {
        final old = Completer<http.Response>();
        final api = Api();
        api.allocations = (_) => old.future;
        await tester.pumpWidget(app(api));
        await tester.pumpAndSettle();
        await allocations(tester, settle: false);
        api.allocations = null;
        await tester.pumpWidget(
          app(
            api,
            jwt: changeServer ? 'jwt' : 'new-jwt',
            server: changeServer
                ? 'https://new.example'
                : 'https://ghostfol.io',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
        expect(find.byType(AllocationsContent), findsNothing);
        old.complete(response(body('Old session')));
        await tester.pumpAndSettle();
        await allocations(tester);
        expect(currentMarker(tester), 'Current allocation');
        final latest = api.allocationRequests.last;
        expect(latest.url.host, changeServer ? 'new.example' : 'ghostfol.io');
        expect(
          latest.headers['authorization'],
          changeServer ? 'Bearer jwt' : 'Bearer new-jwt',
        );
        expect(api.allocationRequests, hasLength(2));
      },
    );
  }

  testWidgets(
    'Overview range and filtered account state survive visits to Allocations',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'YTD'));
      await tester.pumpAndSettle();
      await allocations(tester);
      await chooseAccount(tester);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      expect(
        api.ordinaryDetails,
        2,
      ); // Initial + range, not a duplicate on account change.
      await tester.tap(find.byKey(const ValueKey('destination-overview')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'YTD'))
            .selected,
        isTrue,
      );
      expect(
        api.requests
            .where((r) => r.url.path == '/api/v2/portfolio/performance')
            .last
            .url
            .queryParameters,
        {'range': 'ytd', 'accounts': account},
      );
      expect(find.text('Account: Brokerage filter'), findsOneWidget);
    },
  );
  testWidgets(
    'map selection and scroll position survive navigation and the map permits subsection swipes',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await allocations(tester);
      final vertical = find
          .descendant(
            of: find.byKey(const PageStorageKey('allocations-page')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('allocation-country-selector')),
        400,
        scrollable: vertical,
        maxScrolls: 80,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('allocation-country-selector')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('DE · Germany').last);
      await tester.pumpAndSettle();
      final offset = tester.state<ScrollableState>(vertical).position.pixels;
      await section(tester, 'portfolio');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('allocation-map-selection')),
        findsOneWidget,
      );
      expect(
        tester.state<ScrollableState>(vertical).position.pixels,
        closeTo(offset, .1),
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('allocation-world-map')),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('allocation-world-map')),
        const Offset(600, 0),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      await allocations(tester);
      expect(
        find.byKey(const ValueKey('allocation-map-selection')),
        findsOneWidget,
      );
      expect(api.allocationRequests, hasLength(1));
    },
  );

  testWidgets(
    'allocation refresh never publishes previous-account history after a shared snapshot error',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await allocations(tester);
      // Warm the verified selector while profile reads still work. This case
      // tests a snapshot error after selection, not failure to read the catalog.
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'All accounts'));
      await tester.pumpAndSettle();
      api.failProfile = true;
      await chooseAccount(tester);
      expect(find.text('Could not update portfolio data.'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Could not update portfolio data.'), findsOneWidget);
      api.failProfile = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Could not update portfolio data.'), findsNothing);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );
      expect(currentMarker(tester), 'Current allocation');
      expect(
        api.requests
            .where((r) => r.url.path == '/api/v2/portfolio/performance')
            .last
            .url
            .queryParameters['accounts'],
        account,
      );
    },
  );
}
