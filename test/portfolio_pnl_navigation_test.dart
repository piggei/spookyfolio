import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_view_preferences.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_pnl_calculator.dart';
import 'package:spookyfolio/portfolio_pnl_models.dart';
import 'package:spookyfolio/portfolio_pnl_page.dart';

class PnlApi {
  final requests = <http.Request>[];
  bool zen = false;
  bool showPnl = true;
  bool showTargets = true;
  bool oldServer = false;
  int? dailyError;
  bool sparseHistory = false;
  bool unavailableToday = false;
  Completer<http.Response>? pendingDaily;
  bool restricted = false;
  bool canUpdateSettings = false;
  bool rejectSettings = false;
  String performanceMethod = 'ROAI';
  Completer<http.Response>? pendingPercent;
  final today = pnlToday();
  double dailyAmount = 10;
  int historyDays = 3;
  int? failDailyAfter;

  http.Response response(Object data) => http.Response(
    jsonEncode(data),
    200,
    headers: {'content-type': 'application/json'},
  );

  late final client = PortfolioClient(
    clientFactory: () => MockClient((request) async {
      requests.add(request);
      switch (request.url.path) {
        case '/api/v1/user':
          return response({
            'id': request.headers['authorization'],
            'scopes': ['portfolio:read:values', 'account:read'],
            'permissions': [if (canUpdateSettings) 'updateUserSettings'],
            'settings': {
              'spookyfolio': {'showPnl': showPnl, 'showTargets': showTargets},
              'baseCurrency': 'EUR',
              'performanceCalculationType': performanceMethod,
              'isRestrictedView': restricted,
              'viewMode': zen ? 'ZEN' : 'DEFAULT',
            },
          });
        case '/api/v1/user/setting':
          if (request.method != 'PUT') throw StateError('Expected PUT');
          if (!canUpdateSettings || rejectSettings) {
            return http.Response('', 403);
          }
          final settings = jsonDecode(request.body) as Map<String, dynamic>;
          final mobile = settings['spookyfolio'];
          if (mobile is Map<String, dynamic>) {
            showPnl = mobile['showPnl'] as bool? ?? showPnl;
            showTargets = mobile['showTargets'] as bool? ?? showTargets;
          }
          performanceMethod =
              settings['performanceCalculationType'] as String? ??
              performanceMethod;
          return response({});
        case '/api/v1/portfolio/details':
          return response({'holdings': []});
        case '/api/v1/accounts':
          return response({
            'accounts': [
              {
                'id': '11111111-1111-1111-1111-111111111111',
                'name': 'Broker EUR',
                'currency': 'EUR',
              },
            ],
          });
        case '/api/v2/portfolio/performance':
          return response({
            'performance': {
              'currentValueInBaseCurrency': 987654.32,
              'netPerformancePercentageWithCurrencyEffect': .01,
            },
            'chart': [
              for (var index = historyDays; index >= 0; index--)
                if (!sparseHistory || index != 1)
                  {
                    'date': pnlKey(today.subtract(Duration(days: index))),
                    'netPerformanceWithCurrencyEffect':
                        100 - index * dailyAmount,
                    'netPerformanceInPercentageWithCurrencyEffect': .01,
                  },
            ],
          });
        case '/api/v2/portfolio/performance/daily':
          if (failDailyAfter != null &&
              dailyRequests.length > failDailyAfter!) {
            return http.Response('', 500);
          }
          if (oldServer || dailyError != null) {
            return http.Response('', dailyError ?? 404);
          }
          final pending = pendingDaily;
          if (pending != null) return pending.future;
          final json = jsonDecode(request.body) as Map<String, dynamic>;
          final start = pnlDate(json['startDate'] as String)!;
          final end = pnlDate(json['endDate'] as String)!;
          return response({
            ...json,
            'userId': request.headers['authorization'],
            'baseCurrency': 'EUR',
            'days': [
              for (
                var date = start;
                !date.isAfter(end);
                date = date.add(const Duration(days: 1))
              )
                {
                  'date': pnlKey(date),
                  'pnl': {
                    'status': unavailableToday && date == today
                        ? 'unavailable'
                        : 'available',
                    'dailyPnl': unavailableToday && date == today
                        ? null
                        : dailyAmount.toString(),
                  },
                },
            ],
          });
        case '/api/v2/portfolio/performance/calendar':
          if (oldServer) return http.Response('', 404);
          final pending = pendingPercent;
          if (pending != null) return pending.future;
          final json = jsonDecode(request.body) as Map<String, dynamic>;
          return response([
            for (final period in json['periods'] as List)
              {...(period as Map<String, dynamic>), 'percentage': 1.25},
          ]);
        default:
          throw StateError('Unexpected endpoint');
      }
    }),
  );

  List<http.Request> get histories => requests
      .where((r) => r.url.path == '/api/v2/portfolio/performance')
      .toList();
  List<http.Request> get dailyRequests =>
      requests.where((r) => r.url.path.endsWith('/performance/daily')).toList();
  List<http.Request> get percentages => requests
      .where((r) => r.url.path.endsWith('/performance/calendar'))
      .toList();
}

Widget app(
  PnlApi api, {
  bool ng = true,
  String jwt = 'old',
  String serverUrl = 'https://example.test',
  Locale? locale,
  AppViewPreferences? preferences,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,
  supportedLocales: const [Locale('en'), Locale('it')],
  locale: locale,
  home: MobileShell(
    serverUrl: serverUrl,
    jwt: jwt,
    isGhostfolioNg: ng,
    client: api.client,
    viewPreferences: preferences,
    onSignOut: () async {},
  ),
);

Future<void> select(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(ValueKey('destination-$name')));
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<Finder> revealNavigationSetting(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));

  if (finder.evaluate().isEmpty) {
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey('settings-page')),
          matching: find.byType(Scrollable),
        )
        .first;

    await tester.scrollUntilVisible(
      finder,
      100,
      scrollable: scrollable,
      maxScrolls: 30,
    );
  }

  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();

  expect(finder.hitTestable(), findsOneWidget);
  return finder;
}

Future<void> tapNavigationSetting(WidgetTester tester, String key) async {
  final finder = await revealNavigationSetting(tester, key);
  await tester.tap(finder.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  AppViewPreferences createLocalPreferences() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);
    return preferences;
  }

  testWidgets('local visibility controls persist without server writes', (
    tester,
  ) async {
    final localPreferences = createLocalPreferences();
    final api = PnlApi();

    await tester.pumpWidget(app(api, preferences: localPreferences));
    await tester.pumpAndSettle();

    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-settings');

    await tapNavigationSetting(tester, 'settings-show-pnl');

    expect(localPreferences.showPnl, isFalse);
    expect(localPreferences.showTargets, isTrue);

    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey('settings-show-pnl')),
          )
          .value,
      isFalse,
    );

    await tapNavigationSetting(tester, 'settings-show-targets');

    expect(localPreferences.showPnl, isFalse);
    expect(localPreferences.showTargets, isFalse);

    expect(api.showPnl, isTrue);
    expect(api.showTargets, isTrue);
    expect(api.performanceMethod, 'ROAI');
    expect(api.requests.where((r) => r.method == 'PUT'), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    final restored = AppViewPreferences();
    addTearDown(restored.dispose);
    await restored.load();

    expect(restored.showPnl, isFalse);
    expect(restored.showTargets, isFalse);

    await tester.pumpWidget(app(api, preferences: restored));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsNothing,
    );
    expect(api.requests.where((r) => r.method == 'PUT'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('performance selection saves and reloads financial data', (
    tester,
  ) async {
    final api = PnlApi()..canUpdateSettings = true;

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-settings');

    final historyCount = api.histories.length;

    final finder = find.byKey(const ValueKey('settings-performance-method'));

    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();

    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder.hitTestable());
    await tester.pumpAndSettle();

    final option = find.text('MWR').hitTestable();
    expect(option, findsOneWidget);
    await tester.tap(option);
    await tester.pumpAndSettle();

    expect(api.performanceMethod, 'MWR');

    expect(tester.widget<DropdownButton<String>>(finder).value, 'MWR');

    final writes = api.requests
        .where((request) => request.method == 'PUT')
        .toList();

    expect(writes, hasLength(1));

    expect(jsonDecode(writes.single.body), {
      'performanceCalculationType': 'MWR',
    });

    expect(api.histories.length, greaterThan(historyCount));
    expect(api.showPnl, isTrue);
    expect(api.showTargets, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejected performance selection preserves server method', (
    tester,
  ) async {
    final api = PnlApi()
      ..canUpdateSettings = true
      ..rejectSettings = true;

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-settings');

    final finder = find.byKey(const ValueKey('settings-performance-method'));

    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();

    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder.hitTestable());
    await tester.pumpAndSettle();

    final option = find.text('MWR').hitTestable();
    expect(option, findsOneWidget);
    await tester.tap(option);
    await tester.pumpAndSettle();

    expect(api.performanceMethod, 'ROAI');

    expect(tester.widget<DropdownButton<String>>(finder).value, 'ROAI');

    expect(
      api.requests.where((request) => request.method == 'PUT'),
      hasLength(1),
    );

    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local navigation is writable without remote permission', (
    tester,
  ) async {
    final localPreferences = createLocalPreferences();
    final api = PnlApi();

    await tester.pumpWidget(app(api, preferences: localPreferences));
    await tester.pumpAndSettle();

    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-settings');

    final finder = find.byKey(const ValueKey('settings-performance-method'));
    await tester.ensureVisible(finder);

    expect(tester.widget<DropdownButton<String>>(finder).onChanged, isNull);

    for (final key in ['settings-show-pnl', 'settings-show-targets']) {
      final control = await revealNavigationSetting(tester, key);
      expect(tester.widget<SwitchListTile>(control).onChanged, isNotNull);
      await tapNavigationSetting(tester, key);
    }

    expect(localPreferences.showPnl, isFalse);
    expect(localPreferences.showTargets, isFalse);
    expect(api.requests.where((r) => r.method == 'PUT'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit display choices report server restrictions', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();

    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);

    final api = PnlApi()
      ..restricted = true
      ..zen = true;

    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();

    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-settings');

    const presentationNotice = ValueKey('settings-presentation-restriction');
    const zenNotice = ValueKey('settings-zen-restriction');

    for (final presentation in DisplayPreference.values) {
      for (final zen in DisplayPreference.values) {
        await preferences.setPresentationChoice(presentation);
        await preferences.setZenChoice(zen);
        await tester.pumpAndSettle();

        expect(
          find.byKey(presentationNotice),
          presentation == DisplayPreference.disabled
              ? findsOneWidget
              : findsNothing,
        );

        expect(
          find.byKey(zenNotice),
          zen == DisplayPreference.disabled ? findsOneWidget : findsNothing,
        );

        expect(tester.takeException(), isNull);
      }
    }

    expect(api.requests.where((request) => request.method == 'PUT'), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('disabled local display modes need no unrestricted notice', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();

    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);

    await preferences.setPresentationChoice(DisplayPreference.disabled);
    await preferences.setZenChoice(DisplayPreference.disabled);

    final api = PnlApi();

    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();

    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-settings');

    expect(
      find.byKey(const ValueKey('settings-presentation-restriction')),
      findsNothing,
    );

    expect(
      find.byKey(const ValueKey('settings-zen-restriction')),
      findsNothing,
    );

    expect(api.requests.where((request) => request.method == 'PUT'), isEmpty);

    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('presentation removes a financial route above the shell', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);
    await tester.pumpWidget(app(PnlApi(), preferences: preferences));
    await tester.pumpAndSettle();
    final navigator = Navigator.of(tester.element(find.byType(MobileShell)));
    const sentinel = 'Private detail: 765432.10 EUR';
    final route = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text(sentinel)),
    );
    final closed = navigator.push(route);
    await tester.pumpAndSettle();
    expect(find.text(sentinel), findsOneWidget);
    expect(route.isActive, isTrue);

    await preferences.setPresentation(true);
    await tester.pumpAndSettle();
    expect(route.isActive, isFalse);
    expect(find.text(sentinel, skipOffstage: false), findsNothing);
    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    expect(navigator.canPop(), isFalse);
    await closed;
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Zen and presentation remain independent in both editions', (
    tester,
  ) async {
    for (final ng in [false, true]) {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final preferences = AppViewPreferences();
      addTearDown(preferences.dispose);
      final api = PnlApi();
      await preferences.setShowTargets(false);
      await tester.pumpWidget(
        app(api, ng: ng, preferences: preferences, locale: const Locale('en')),
      );
      await tester.pumpAndSettle();
      final amount = find.text('987,654.32 EUR', skipOffstage: false);
      expect(amount, findsOneWidget);
      await preferences.setZen(true);
      await preferences.setPresentation(true);
      await tester.pumpAndSettle();
      await tapKey(tester, 'main-navigation');
      await tapKey(tester, 'section-dashboard');
      expect(amount, findsNothing);
      expect(find.text('••••••'), findsWidgets);
      expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
      expect(api.histories.last.url.queryParameters['range'], 'max');

      await preferences.setZen(false);
      await tester.pumpAndSettle();
      expect(amount, findsNothing);
      expect(preferences.forcePresentation, isTrue);
      expect(
        find.byKey(const ValueKey('destination-pnl')),
        ng ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
        findsNothing,
      );

      await preferences.setZen(true);
      await preferences.setPresentation(false);
      await tester.pumpAndSettle();
      await tapKey(tester, 'main-navigation');
      await tapKey(tester, 'section-dashboard');
      expect(amount, findsOneWidget);
      expect(preferences.forceZen, isTrue);
      expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
      expect(api.dailyRequests, isEmpty);
      expect(api.percentages, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('presentation masks a known overview amount and restores it', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);
    final api = PnlApi();
    await tester.pumpWidget(
      app(api, preferences: preferences, locale: const Locale('en')),
    );
    await tester.pumpAndSettle();
    final amount = find.text('987,654.32 EUR', skipOffstage: false);
    expect(amount, findsOneWidget);

    await preferences.setPresentation(true);
    await tester.pumpAndSettle();
    expect(amount, findsNothing);
    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-dashboard');
    expect(amount, findsNothing);
    expect(find.text('••••••'), findsWidgets);

    await preferences.setPresentation(false);
    await tester.pumpAndSettle();
    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-dashboard');
    expect(amount, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('local Zen restores the previous range and NG preferences', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);
    final api = PnlApi();
    await preferences.setShowTargets(false);
    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();
    final ytd = find.widgetWithText(ChoiceChip, 'YTD');
    await tester.ensureVisible(ytd);
    await tester.tap(ytd);
    await tester.pumpAndSettle();
    expect(api.histories.last.url.queryParameters['range'], 'ytd');

    await preferences.setZen(true);
    await tester.pumpAndSettle();
    expect(api.histories.last.url.queryParameters['range'], 'max');
    expect(ytd, findsNothing);
    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);

    await preferences.setZen(false);
    await tester.pumpAndSettle();
    expect(api.histories.last.url.queryParameters['range'], 'ytd');
    expect(tester.widget<ChoiceChip>(ytd).selected, isTrue);
    expect(find.byKey(const ValueKey('destination-pnl')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('local presentation removes an active PnL calendar', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);
    final api = PnlApi();
    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();
    await select(tester, 'pnl');
    expect(find.byType(PortfolioPnlPage), findsOneWidget);
    final dailyCount = api.dailyRequests.length;
    final percentCount = api.percentages.length;

    await preferences.setPresentation(true);
    await tester.pumpAndSettle();
    expect(find.byType(PortfolioPnlPage), findsNothing);
    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
    expect(api.dailyRequests, hasLength(dailyCount));
    expect(api.percentages, hasLength(percentCount));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('NG visibility preferences survive switching editions', (
    tester,
  ) async {
    final localPreferences = createLocalPreferences();
    final api = PnlApi();
    await localPreferences.setShowPnl(false);

    await tester.pumpWidget(app(api, preferences: localPreferences));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsOneWidget,
    );
    expect(api.dailyRequests, isEmpty);
    expect(api.percentages, isEmpty);

    await tester.pumpWidget(
      app(api, ng: false, jwt: 'standard', preferences: localPreferences),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsNothing,
    );

    await tester.pumpWidget(app(api, preferences: localPreferences));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('local visibility preserves the selected destination', (
    tester,
  ) async {
    final localPreferences = createLocalPreferences();
    final api = PnlApi();
    await tester.pumpWidget(app(api, preferences: localPreferences));
    await tester.pumpAndSettle();

    await select(tester, 'investedEarned');
    await localPreferences.setShowPnl(false);
    await tester.pumpAndSettle();

    final navigation = tester.widget<NavigationBar>(
      find.byKey(const ValueKey('subsections-dashboard')),
    );
    expect(navigation.selectedIndex, 1);
    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsOneWidget,
    );
    expect(api.dailyRequests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('locally hidden active Goals returns to Holdings', (
    tester,
  ) async {
    final preferences = createLocalPreferences();
    final api = PnlApi();
    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();
    await tapKey(tester, 'main-navigation');
    await tapKey(tester, 'section-portfolio');
    await select(tester, 'goals');

    await preferences.setShowTargets(false);
    await tester.pumpAndSettle();
    final navigation = tester.widget<NavigationBar>(
      find.byKey(const ValueKey('subsections-portfolio')),
    );
    expect(navigation.selectedIndex, 0);
    expect(find.byKey(const ValueKey('destination-goals')), findsNothing);
    expect(find.byKey(const ValueKey('destination-holdings')), findsOneWidget);

    await preferences.setShowTargets(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('destination-goals')), findsOneWidget);
    expect(
      tester
          .widget<NavigationBar>(
            find.byKey(const ValueKey('subsections-portfolio')),
          )
          .selectedIndex,
      0,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('locally hidden active PnL returns to overview', (tester) async {
    final localPreferences = createLocalPreferences();
    final api = PnlApi();
    await tester.pumpWidget(app(api, preferences: localPreferences));
    await tester.pumpAndSettle();
    await select(tester, 'pnl');

    await localPreferences.setShowPnl(false);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    final navigation = tester.widget<NavigationBar>(
      find.byKey(const ValueKey('subsections-dashboard')),
    );
    expect(navigation.selectedIndex, 0);
    expect(api.percentages, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('remote visibility changes cannot override local choices', (
    tester,
  ) async {
    final localPreferences = createLocalPreferences();
    final api = PnlApi()
      ..showPnl = false
      ..showTargets = false;

    await tester.pumpWidget(app(api, preferences: localPreferences));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsOneWidget,
    );

    await localPreferences.setShowTargets(false);
    await tester.pumpAndSettle();

    api.showPnl = false;
    api.showTargets = true;

    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator).first,
    );
    final pending = refresh.onRefresh();
    await tester.pumpAndSettle();
    await pending;

    expect(find.byKey(const ValueKey('destination-pnl')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsNothing,
    );

    await tester.pumpWidget(
      app(
        api,
        jwt: 'new-session',
        serverUrl: 'https://second.example.test',
        preferences: localPreferences,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsNothing,
    );
    expect(api.requests.where((r) => r.method == 'PUT'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local visibility does not reload financial snapshots', (
    tester,
  ) async {
    final preferences = createLocalPreferences();
    final api = PnlApi();

    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();

    final requestCount = api.requests.length;
    final historyCount = api.histories.length;

    await preferences.setShowPnl(false);
    await tester.pumpAndSettle();

    await preferences.setShowTargets(false);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsNothing,
    );

    await preferences.setShowPnl(true);
    await tester.pumpAndSettle();

    await preferences.setShowTargets(true);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
      findsOneWidget,
    );

    expect(api.requests, hasLength(requestCount));
    expect(api.histories, hasLength(historyCount));
    expect(api.dailyRequests, isEmpty);
    expect(api.percentages, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local PnL visibility discards pending Daily NAV results', (
    tester,
  ) async {
    final preferences = createLocalPreferences();
    final api = PnlApi();

    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();

    final pending = Completer<http.Response>();
    api.pendingDaily = pending;

    await tester.tap(find.byKey(const ValueKey('destination-pnl')));
    await tester.pumpAndSettle();

    expect(api.dailyRequests, hasLength(1));
    expect(pending.isCompleted, isFalse);

    final request = api.dailyRequests.single;
    final payload = jsonDecode(request.body) as Map<String, dynamic>;

    await preferences.setShowPnl(false);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(find.byKey(const ValueKey('destination-overview')), findsOneWidget);
    expect(find.byType(PortfolioPnlPage), findsNothing);

    api.pendingDaily = null;

    pending.complete(
      api.response({
        ...payload,
        'userId': request.headers['authorization'],
        'baseCurrency': 'EUR',
        'days': [
          {
            'date': payload['startDate'],
            'pnl': {'status': 'available', 'dailyPnl': '987654.32'},
          },
        ],
      }),
    );

    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(find.byType(PortfolioPnlPage), findsNothing);
    expect(api.dailyRequests, hasLength(1));
    expect(tester.takeException(), isNull);

    await preferences.setShowPnl(true);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('destination-pnl')), findsOneWidget);
    expect(find.byType(PortfolioPnlPage), findsNothing);

    await select(tester, 'pnl');

    expect(find.byType(PortfolioPnlPage), findsOneWidget);
    expect(api.dailyRequests, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('all four NG tab visibility combinations are supported', (
    tester,
  ) async {
    final localPreferences = createLocalPreferences();
    for (final pnl in [true, false]) {
      for (final targets in [true, false]) {
        final api = PnlApi()
          ..showPnl = !pnl
          ..showTargets = !targets;
        await localPreferences.setShowPnl(pnl);
        await localPreferences.setShowTargets(targets);
        await tester.pumpWidget(
          app(api, jwt: '$pnl-$targets', preferences: localPreferences),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('destination-pnl')),
          pnl ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
          targets ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('destination-overview')),
          findsOneWidget,
        );
        expect(api.dailyRequests, isEmpty);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'PnL is NG-only, lazy, unfiltered and independent of Dashboard range',
    (tester) async {
      final api = PnlApi();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioPnlPage), findsNothing);
      expect(api.histories, hasLength(1));
      expect(api.percentages, isEmpty);
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Broker EUR'));
      await tester.pumpAndSettle();
      expect(api.histories.last.url.queryParameters['accounts'], isNotNull);
      final ytd = find.widgetWithText(ChoiceChip, 'YTD');
      await tester.ensureVisible(ytd);
      await tester.tap(ytd);
      await tester.pumpAndSettle();
      expect(api.histories.last.url.queryParameters['range'], 'ytd');

      await select(tester, 'pnl');
      expect(find.byKey(const ValueKey('pnl-page')), findsOneWidget);
      expect(api.histories.last.url.queryParameters, {'range': 'max'});
      expect(api.dailyRequests, hasLength(1));
      expect(api.dailyRequests.single.url.queryParameters, isEmpty);
      expect(find.byTooltip('Select account'), findsNothing);
      final count = api.histories.length;
      await tapKey(tester, 'pnl-view-last30');
      expect(api.histories, hasLength(count));
      await tapKey(tester, 'pnl-unit-percent');
      expect(api.percentages, hasLength(1));
      expect(api.percentages.single.url.queryParameters, isEmpty);
      final totalFinder = find.byKey(const ValueKey('pnl-total'));
      await tester.scrollUntilVisible(
        totalFinder,
        100,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('pnl-page')),
          matching: find.byType(Scrollable),
        ),
      );
      final total = tester.widget<Text>(totalFinder);
      expect(total.data, '+1.25%');
      await select(tester, 'overview');
      expect(find.byTooltip('Select account'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(ytd).selected, isTrue);
      await select(tester, 'pnl');
      expect(api.histories, hasLength(count));
      expect(api.percentages, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('daily NAV covers each view without reloading MAX history', (
    tester,
  ) async {
    final api = PnlApi()..sparseHistory = true;
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await select(tester, 'pnl');
    final historyCount = api.histories.length;
    final inception = api.today.subtract(const Duration(days: 3));
    for (final view in [
      PnlView.daily,
      PnlView.weekly,
      PnlView.monthly,
      PnlView.last30,
    ]) {
      if (view != PnlView.daily) await tapKey(tester, 'pnl-view-${view.name}');
      final range = PnlCalendar(
        view,
        api.today,
        api.today,
      ).dailyRange(inception)!;
      expect(jsonDecode(api.dailyRequests.last.body), range.toJson());
      expect(api.histories, hasLength(historyCount));
    }
    expect(api.dailyRequests, hasLength(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('daily NAV errors never fall back to cumulative history', (
    tester,
  ) async {
    final api = PnlApi()..dailyError = 500;
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await select(tester, 'pnl');
    expect(api.dailyRequests, hasLength(1));
    expect(find.byKey(const ValueKey('pnl-total')), findsNothing);
    final retry = find.descendant(
      of: find.byKey(const ValueKey('pnl-page')),
      matching: find.byType(OutlinedButton),
    );
    expect(retry, findsOneWidget);
    api.dailyError = null;
    api.unavailableToday = true;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(api.dailyRequests, hasLength(2));
    final cell = find.byKey(ValueKey('pnl-cell-${pnlKey(api.today)}'));
    await tester.scrollUntilVisible(
      cell,
      100,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('pnl-page')),
        matching: find.byType(Scrollable),
      ),
    );
    final value = find.descendant(of: cell, matching: find.byType(FittedBox));
    expect(
      tester
          .widget<Text>(find.descendant(of: value, matching: find.byType(Text)))
          .data,
      '—',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('older NG server keeps monetary mode available', (tester) async {
    final api = PnlApi()..oldServer = true;
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await select(tester, 'pnl');
    await tapKey(tester, 'pnl-unit-percent');
    expect(
      find.text('This server does not support calendar returns.'),
      findsOneWidget,
    );
    await tapKey(tester, 'pnl-unit-money');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('pnl-total')),
      100,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('pnl-page')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.byKey(const ValueKey('pnl-total')), findsOneWidget);
    expect(api.dailyRequests, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Zen hides PnL and uses MAX in both editions', (tester) async {
    for (final ng in [true, false]) {
      final api = PnlApi()..zen = true;
      await tester.pumpWidget(app(api, ng: ng, jwt: 'zen-$ng'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
      expect(
        find.byKey(const ValueKey('destination-goals'), skipOffstage: false),
        ng ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('destination-allocations')),
        findsOneWidget,
      );
      await tapKey(tester, 'main-navigation');
      await tapKey(tester, 'section-portfolio');
      expect(
        find.byKey(const ValueKey('destination-activity')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('destination-accounts')),
        findsOneWidget,
      );
      await tapKey(tester, 'main-navigation');
      await tapKey(tester, 'section-dashboard');
      expect(
        find.byKey(const ValueKey('destination-investedEarned')),
        findsNothing,
      );
      expect(find.byType(PortfolioPnlPage), findsNothing);
      expect(api.histories, isNotEmpty);
      expect(
        api.histories.every(
          (request) => request.url.queryParameters['range'] == 'max',
        ),
        isTrue,
      );
      expect(api.percentages, isEmpty);
      expect(api.dailyRequests, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Presentation exposes only the percentage calendar', (
    tester,
  ) async {
    final api = PnlApi()..restricted = true;
    await tester.pumpWidget(app(api, jwt: 'restricted'));
    await tester.pumpAndSettle();
    await select(tester, 'pnl');
    expect(api.percentages, isNotEmpty);
    expect(api.dailyRequests, isEmpty);
    expect(find.byType(PortfolioPnlPage), findsOneWidget);
    expect(find.byKey(const ValueKey('pnl-unit-money')), findsNothing);
    expect(find.byKey(const ValueKey('pnl-unit-percent')), findsNothing);
    expect(find.textContaining('1.25%'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'five narrow Italian Dashboard destinations keep icon centers aligned',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app(PnlApi(), locale: const Locale('it')));
      await tester.pumpAndSettle();
      expect(find.text('Guadagni'), findsOneWidget);
      expect(find.text('Investito e guadagnato'), findsNothing);
      final centers = <Offset>[];
      for (final name in [
        'overview',
        'investedEarned',
        'pnl',
        'allocations',
        'markets',
      ]) {
        final destination = find.byKey(ValueKey('destination-$name'));
        final icon = find
            .descendant(of: destination, matching: find.byType(Icon))
            .first;
        final center = tester.getCenter(icon);
        expect(center.dx, closeTo(tester.getCenter(destination).dx, 1));
        centers.add(center);
      }
      for (final center in centers) {
        expect(center.dy, closeTo(centers.first.dy, 1));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'daily values retain all digits at narrow Italian screen widths',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = PnlApi()
        ..dailyAmount = 549.37
        ..sparseHistory = true;
      await tester.pumpWidget(app(api, locale: const Locale('it')));
      await tester.pumpAndSettle();
      await select(tester, 'pnl');
      final cell = find.byKey(ValueKey('pnl-cell-${pnlKey(api.today)}'));
      await tester.scrollUntilVisible(
        cell,
        100,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('pnl-page')),
          matching: find.byType(Scrollable),
        ),
      );
      final fitted = find.descendant(
        of: cell,
        matching: find.byType(FittedBox),
      );
      expect(fitted, findsOneWidget);
      final value = tester.widget<Text>(
        find.descendant(of: fitted, matching: find.byType(Text)),
      );
      expect(value.data, '+549,37');
      expect(value.overflow, TextOverflow.visible);
      expect(value.softWrap, isFalse);
      await tester.ensureVisible(cell);
      await tester.pumpAndSettle();
      expect(cell.hitTestable(), findsOneWidget);
      await tester.tap(cell);
      await tester.pumpAndSettle();
      final detail = find.descendant(
        of: find.byKey(const ValueKey('pnl-cell-detail')),
        matching: find.text('+549,37 EUR'),
      );
      await tester.scrollUntilVisible(
        detail,
        100,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('pnl-page')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(detail, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('presentation discards pending Daily NAV results', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);
    final api = PnlApi();
    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();
    api.pendingDaily = Completer<http.Response>();
    await tester.tap(find.byKey(const ValueKey('destination-pnl')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.dailyRequests, hasLength(1));

    await preferences.setPresentation(true);
    await tester.pump();
    final request = api.dailyRequests.single;
    final json = jsonDecode(request.body) as Map<String, dynamic>;
    final start = pnlDate(json['startDate'] as String)!;
    final end = pnlDate(json['endDate'] as String)!;
    api.pendingDaily!.complete(
      api.response({
        ...json,
        'userId': request.headers['authorization'],
        'baseCurrency': 'EUR',
        'days': [
          for (
            var date = start;
            !date.isAfter(end);
            date = date.add(const Duration(days: 1))
          )
            {
              'date': pnlKey(date),
              'pnl': {'status': 'available', 'dailyPnl': '987654.32'},
            },
        ],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PortfolioPnlPage), findsNothing);
    expect(find.byKey(const ValueKey('pnl-page')), findsNothing);
    expect(api.dailyRequests, hasLength(1));
    expect(api.percentages, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('presentation discards pending calendar percentages', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppViewPreferences();
    addTearDown(preferences.dispose);
    final api = PnlApi();
    await tester.pumpWidget(app(api, preferences: preferences));
    await tester.pumpAndSettle();
    await select(tester, 'pnl');
    api.pendingPercent = Completer<http.Response>();
    final chip = find.byKey(const ValueKey('pnl-unit-percent'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.percentages, hasLength(1));

    await preferences.setPresentation(true);
    await tester.pump();
    final json =
        jsonDecode(api.percentages.single.body) as Map<String, dynamic>;
    api.pendingPercent!.complete(
      api.response([
        for (final period in json['periods'] as List)
          {...(period as Map<String, dynamic>), 'percentage': 98.76},
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PortfolioPnlPage, skipOffstage: false), findsNothing);
    expect(
      find.byKey(const ValueKey('pnl-page'), skipOffstage: false),
      findsNothing,
    );
    expect(api.percentages, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('session replacement drops pending Daily NAV results', (
    tester,
  ) async {
    final api = PnlApi();
    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    api.pendingDaily = Completer<http.Response>();
    await tester.tap(find.byKey(const ValueKey('destination-pnl')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.dailyRequests, hasLength(1));
    await tester.pumpWidget(app(api, ng: false, jwt: 'new'));
    api.pendingDaily!.complete(api.response({}));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
    expect(find.byKey(const ValueKey('pnl-page')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'session replacement drops pending calendar results and destination',
    (tester) async {
      final api = PnlApi();
      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await select(tester, 'pnl');
      api.pendingPercent = Completer<http.Response>();
      final chip = find.byKey(const ValueKey('pnl-unit-percent'));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.percentages, hasLength(1));
      await tester.pumpWidget(app(api, ng: false, jwt: 'new'));
      api.pendingPercent!.complete(api.response([]));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('destination-pnl')), findsNothing);
      expect(find.byKey(const ValueKey('pnl-page')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('shared settings expose only methods supported by edition', (
    tester,
  ) async {
    final localPreferences = createLocalPreferences();
    for (final ng in [false, true]) {
      final api = PnlApi()..canUpdateSettings = true;
      await tester.pumpWidget(
        app(api, ng: ng, jwt: 'settings-$ng', preferences: localPreferences),
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'main-navigation');
      await tapKey(tester, 'section-settings');
      final finder = find.byKey(const ValueKey('settings-performance-method'));
      await tester.ensureVisible(finder);
      final dropdown = tester.widget<DropdownButton<String>>(finder);
      expect(
        dropdown.items!.map((item) => item.value).toList(),
        ng ? ['ROI', 'ROAI', 'TWR', 'MWR'] : ['ROI', 'ROAI'],
      );
      expect(dropdown.value, 'ROAI');
      expect(
        find.byKey(const ValueKey('settings-show-pnl')),
        ng ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings-show-targets')),
        ng ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  test('shared settings use authenticated partial PUT requests', () async {
    final api = PnlApi()..canUpdateSettings = true;
    await api.client.updateUserSettings(
      serverUrl: 'https://example.test',
      jwt: 'settings',
      settings: {'performanceCalculationType': 'ROI'},
    );
    final request = api.requests.single;
    expect(request.method, 'PUT');
    expect(request.headers['authorization'], 'Bearer settings');
    expect(jsonDecode(request.body), {'performanceCalculationType': 'ROI'});
    final profile = await api.client.getProfile(
      serverUrl: 'https://example.test',
      jwt: 'settings',
    );
    expect(profile.performanceCalculationType, 'ROI');
    expect(api.showPnl, isTrue);
    expect(api.showTargets, isTrue);
    await api.client.updateUserSettings(
      serverUrl: 'https://example.test',
      jwt: 'settings',
      settings: {'performanceCalculationType': 'TWR'},
    );
    expect(api.performanceMethod, 'TWR');
    api.rejectSettings = true;
    await expectLater(
      api.client.updateUserSettings(
        serverUrl: 'https://example.test',
        jwt: 'settings',
        settings: {'performanceCalculationType': 'MWR'},
      ),
      throwsA(isA<PortfolioApiException>()),
    );
    expect(api.performanceMethod, 'TWR');
  });
}
