import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/accounts_page.dart';
import 'package:spookyfolio/activity_data_changes.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_targets_page.dart';
import 'package:spookyfolio/portfolio_targets_service.dart';

import 'support/local_map_bundle.dart';

const firstAccount = '11111111-1111-1111-1111-111111111111';
const secondAccount = '22222222-2222-2222-2222-222222222222';

class GoalsApi {
  final requests = <http.Request>[];

  String currency = 'EUR';
  String targetName = 'Moderate (60/40)';
  double tolerance = 0.05;
  double total = 1000;
  bool configured = true;
  bool failDetails = false;
  bool restricted = false;

  Future<http.Response> Function(http.Request)? pendingDetails;

  http.Response response(Object data) => http.Response(
    jsonEncode(data),
    200,
    headers: {'content-type': 'application/json'},
  );

  Map<String, dynamic> details() => {
    'hasError': false,
    'holdings': [
      {
        'assetProfile': {'symbol': 'STOCK', 'assetClass': 'EQUITY'},
        'valueInBaseCurrency': total * 0.68,
        'quantity': 10,
      },
      {
        'assetProfile': {'symbol': 'BOND', 'assetClass': 'FIXED_INCOME'},
        'valueInBaseCurrency': total * 0.32,
        'quantity': 10,
      },
    ],
    'accounts': {
      firstAccount: {
        'name': 'Broker EUR',
        'currency': 'EUR',
        'balance': 0,
        'valueInBaseCurrency': total,
      },
    },
    'summary': {
      'accountCashInBaseCurrency': 0,
      'filteredValueInBaseCurrency': total,
      'liabilitiesInBaseCurrency': 0,
    },
  };

  late final client = PortfolioClient(
    clientFactory: () => MockClient((request) async {
      requests.add(request);

      switch (request.url.path) {
        case '/api/v1/user':
          return response({
            'id': 'user',
            'scopes': ['portfolio:read:values', 'account:read'],
            'settings': {
              'baseCurrency': currency,
              'performanceCalculationType': 'ROAI',
              'isRestrictedView': restricted,
              if (configured)
                'portfolioTargets': {
                  'version': 1,
                  'activeProfileId': 'global',
                  'profiles': [
                    {
                      'id': 'global',
                      'name': targetName,
                      'tolerance': tolerance,
                      'allocations': {'EQUITY': 0.6, 'FIXED_INCOME': 0.4},
                    },
                  ],
                },
            },
          });

        case '/api/v1/portfolio/details':
          if (failDetails) return http.Response('', 500);

          final pending = pendingDetails;
          if (pending != null) return pending(request);

          return response(details());

        case '/api/v2/portfolio/performance':
          return response({
            'performance': {'currentValueInBaseCurrency': total},
            'chart': [
              {
                'date': '2026-01-01',
                'netPerformanceInPercentageWithCurrencyEffect': 0,
              },
              {
                'date': '2026-02-01',
                'netPerformanceInPercentageWithCurrencyEffect': 0.1,
              },
            ],
          });

        case '/api/v1/accounts':
          return response({
            'accounts': [
              {'id': firstAccount, 'name': 'Broker EUR', 'currency': 'EUR'},
              {'id': secondAccount, 'name': 'Broker USD', 'currency': 'USD'},
            ],
          });

        case '/api/v1/activities':
          return response({'activities': [], 'count': 0});

        default:
          throw StateError('Unexpected request ${request.url}');
      }
    }),
  );

  int count(String path) =>
      requests.where((request) => request.url.path == path).length;

  int get profiles => count('/api/v1/user');
  int get catalogs => count('/api/v1/accounts');
  int get histories => count('/api/v2/portfolio/performance');

  List<http.Request> get detailRequests => requests
      .where((request) => request.url.path == '/api/v1/portfolio/details')
      .toList();
}

Widget app(
  GoalsApi api, {
  bool ng = true,
  String jwt = 'jwt',
  String server = 'https://example.test',
  ActivitySessionLease? lease,
  ActivityDataChanges? changes,
}) {
  final application = MaterialApp(
    localizationsDelegates: appLocalizationDelegates,

    home: DefaultAssetBundle(
      bundle: LocalMapBundle(),
      child: MobileShell(
        serverUrl: server,
        jwt: jwt,
        edition: ng ? 'Ghostfolio-NG' : 'Ghostfolio',
        isGhostfolioNg: ng,
        sessionLease: lease,
        client: api.client,
        onSignOut: () async {},
      ),
    ),
  );

  if (changes == null) return application;

  return ActivityDataScope(changes: changes, child: application);
}

Finder destination(String name) => find.byKey(ValueKey('destination-$name'));

Finder get goalsContent => find.byType(PortfolioTargetsContent);

PortfolioTargetsContent content(WidgetTester tester) =>
    tester.widget<PortfolioTargetsContent>(goalsContent);

Future<void> select(
  WidgetTester tester,
  String name, {
  bool settle = true,
}) async {
  final section = ['goals', 'accounts'].contains(name)
      ? 'portfolio'
      : 'dashboard';
  if (find.byKey(ValueKey('subsections-$section')).evaluate().isEmpty) {
    await tester.tap(find.byKey(const ValueKey('main-navigation')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('section-$section')));
    await tester.pumpAndSettle();
  }
  await tester.tap(destination(name));

  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> openGoals(WidgetTester tester, {bool settle = true}) =>
    select(tester, 'goals', settle: settle);

Future<void> refreshGoals(WidgetTester tester, {bool settle = true}) async {
  tester
      .state<RefreshIndicatorState>(
        find.byKey(const ValueKey('goals-pull-refresh')),
      )
      .show()
      .ignore();

  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  if (settle) await tester.pumpAndSettle();
}

Future<void> openAccounts(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('main-navigation')));
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const ValueKey('section-portfolio')));
  await tester.pumpAndSettle();

  await select(tester, 'accounts');
}

Future<void> returnToDashboard(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('main-navigation')));
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const ValueKey('section-dashboard')));
  await tester.pumpAndSettle();
}

void main() {
  group('Goals mutation invalidation regressions', () {
    for (final operation in ActivityEditorResult.values) {
      testWidgets(
        'confirmed Activity ${operation.name} refreshes visited Goals',
        (tester) async {
          final api = GoalsApi();
          final lease = ActivitySessionLease();
          final changes = ActivityDataChanges();

          addTearDown(lease.dispose);
          addTearDown(changes.dispose);

          await tester.pumpWidget(app(api, lease: lease, changes: changes));
          await tester.pumpAndSettle();
          await openGoals(tester);

          final catalogs = api.catalogs;

          expect(content(tester).data.result!.totalValue, 1000);

          api.total = 2000;

          changes.confirmed(operation);

          await tester.pumpAndSettle();

          expect(content(tester).data.result!.totalValue, 2000);
          expect(api.catalogs, catalogs + 1);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('Activity mutation does not eagerly load Goals', (
      tester,
    ) async {
      final api = GoalsApi();
      final lease = ActivitySessionLease();
      final changes = ActivityDataChanges();

      addTearDown(lease.dispose);
      addTearDown(changes.dispose);

      await tester.pumpWidget(app(api, lease: lease, changes: changes));
      await tester.pumpAndSettle();

      api.total = 2000;

      changes.confirmed(ActivityEditorResult.updated);

      await tester.pumpAndSettle();

      expect(api.catalogs, 0);
      expect(goalsContent, findsNothing);

      await openGoals(tester);

      expect(api.catalogs, 1);
      expect(content(tester).data.result!.totalValue, 2000);
    });

    testWidgets('invalidated lease ignores Activity notification', (
      tester,
    ) async {
      final api = GoalsApi();
      final lease = ActivitySessionLease();
      final changes = ActivityDataChanges();

      addTearDown(lease.dispose);
      addTearDown(changes.dispose);

      await tester.pumpWidget(app(api, lease: lease, changes: changes));
      await tester.pumpAndSettle();
      await openGoals(tester);

      lease.invalidate();
      await tester.pumpAndSettle();

      final requests = api.requests.length;

      changes.confirmed(ActivityEditorResult.updated);

      await tester.pumpAndSettle();

      expect(api.requests.length, requests);
      expect(tester.takeException(), isNull);
    });

    testWidgets('confirmed Account mutation refreshes visited Goals', (
      tester,
    ) async {
      final api = GoalsApi();

      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await openGoals(tester);
      await openAccounts(tester);

      final accountsPage = tester.widget<AccountsPage>(
        find.byType(AccountsPage),
      );

      final catalogs = api.catalogs;

      api.total = 3000;

      accountsPage.onAccountChanged!(
        const AccountMutationResult(
          firstAccount,
          'update',
          name: 'Updated broker',
        ),
      );

      await tester.pumpAndSettle();
      await returnToDashboard(tester);
      await openGoals(tester);

      expect(content(tester).data.result!.totalValue, 3000);
      expect(api.catalogs, greaterThan(catalogs));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Account mutation does not eagerly load Goals', (tester) async {
      final api = GoalsApi();

      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await openAccounts(tester);

      final accountsPage = tester.widget<AccountsPage>(
        find.byType(AccountsPage),
      );

      final catalogs = api.catalogs;

      api.total = 3000;

      accountsPage.onAccountChanged!(
        const AccountMutationResult(
          firstAccount,
          'update',
          name: 'Updated broker',
        ),
      );

      await tester.pumpAndSettle();

      expect(api.catalogs, catalogs);

      await returnToDashboard(tester);
      await openGoals(tester);

      expect(api.catalogs, catalogs + 1);
      expect(content(tester).data.result!.totalValue, 3000);
    });
  });

  group('Goals integration final regressions', () {
    testWidgets('overlapping Goals refreshes share one request', (
      tester,
    ) async {
      final api = GoalsApi();

      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await openGoals(tester);

      final pending = Completer<http.Response>();
      final details = api.detailRequests.length;
      final profiles = api.profiles;
      final catalogs = api.catalogs;

      api.pendingDetails = (_) => pending.future;

      final refresh = content(tester).onRefresh!;

      final first = refresh();

      await tester.pump();

      final second = refresh();

      await tester.pump();

      expect(api.detailRequests, hasLength(details + 1));
      expect(api.catalogs, catalogs + 1);
      expect(api.profiles, profiles + 1);

      api.total = 2000;
      api.pendingDetails = null;
      pending.complete(api.response(api.details()));

      await tester.pumpAndSettle();
      await first;
      await second;

      expect(content(tester).data.result!.totalValue, 2000);
      expect(api.detailRequests, hasLength(details + 1));
      expect(api.profiles, profiles + 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('new account selection supersedes pending Goals read', (
      tester,
    ) async {
      final api = GoalsApi();

      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await openGoals(tester);

      final selectAccount = content(tester).onAccountChanged;
      final pending = Completer<http.Response>();
      final oldResponse = api.response(api.details());

      api.pendingDetails = (request) {
        if (request.url.toString().contains(firstAccount)) {
          return pending.future;
        }

        return Future.value(api.response(api.details()));
      };

      selectAccount(firstAccount);
      await tester.pump();

      expect(api.detailRequests.last.url.toString(), contains(firstAccount));

      api.total = 3000;

      selectAccount(secondAccount);
      await tester.pumpAndSettle();

      expect(content(tester).data.accountId, secondAccount);
      expect(content(tester).data.result!.totalValue, 3000);

      final profiles = api.profiles;

      pending.complete(oldResponse);

      await tester.pumpAndSettle();

      expect(content(tester).data.accountId, secondAccount);
      expect(content(tester).data.result!.totalValue, 3000);
      expect(api.profiles, profiles);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Goals remains usable after Overview refresh failure', (
      tester,
    ) async {
      final api = GoalsApi();

      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();
      await openGoals(tester);

      await select(tester, 'overview');

      api.failDetails = true;

      tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator).first)
          .show()
          .ignore();

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      api.failDetails = false;
      api.total = 2500;

      await openGoals(tester);
      await refreshGoals(tester);

      expect(content(tester).data.result!.totalValue, 2500);
      expect(tester.takeException(), isNull);
    });

    testWidgets('NG to standard transition stops pending Goals read', (
      tester,
    ) async {
      final api = GoalsApi();

      await tester.pumpWidget(app(api));
      await tester.pumpAndSettle();

      final pending = Completer<http.Response>();

      api.pendingDetails = (_) => pending.future;

      await openGoals(tester, settle: false);

      expect(api.detailRequests, hasLength(2));

      api.pendingDetails = null;

      await tester.pumpWidget(app(api, ng: false));
      await tester.pumpAndSettle();

      final profiles = api.profiles;

      pending.complete(api.response(api.details()));

      await tester.pumpAndSettle();

      expect(api.profiles, profiles);
      expect(destination('goals'), findsNothing);
      expect(goalsContent, findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('G01 Allocations observes changed target', (tester) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    expect(content(tester).data.target!.name, 'Moderate (60/40)');

    await select(tester, 'allocations');

    final catalogs = api.catalogs;

    api.targetName = 'Updated from web';
    api.tolerance = 0.15;

    tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator).first)
        .show()
        .ignore();

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    await openGoals(tester);

    expect(content(tester).data.target!.name, 'Updated from web');
    expect(content(tester).data.target!.tolerance, 0.15);
    expect(content(tester).data.result!.outOfToleranceCount, 0);
    expect(api.catalogs, catalogs + 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('G02 obsolete session stops before final profile read', (
    tester,
  ) async {
    final oldApi = GoalsApi();

    await tester.pumpWidget(app(oldApi));
    await tester.pumpAndSettle();

    final pending = Completer<http.Response>();

    oldApi.pendingDetails = (_) => pending.future;

    await openGoals(tester, settle: false);

    expect(oldApi.detailRequests, hasLength(2));

    final oldProfiles = oldApi.profiles;
    final oldCatalogs = oldApi.catalogs;

    final newApi = GoalsApi()
      ..currency = 'USD'
      ..total = 4000
      ..targetName = 'New authenticated target';

    await tester.pumpWidget(app(newApi, jwt: 'replacement'));
    await tester.pumpAndSettle();

    await openGoals(tester);

    expect(content(tester).data.result!.totalValue, 4000);

    pending.complete(oldApi.response(oldApi.details()));

    await tester.pumpAndSettle();

    expect(oldApi.profiles, oldProfiles);
    expect(oldApi.catalogs, oldCatalogs);
    expect(content(tester).data.result!.totalValue, 4000);
    expect(content(tester).baseCurrency, 'USD');
    expect(tester.takeException(), isNull);
  });

  testWidgets('standard Ghostfolio has no Goals destination', (tester) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api, ng: false));
    await tester.pumpAndSettle();

    expect(destination('goals'), findsNothing);
    expect(destination('pnl'), findsNothing);
    expect(destination('allocations'), findsOneWidget);
    expect(api.profiles, 2);
    expect(api.catalogs, 0);
    expect(api.detailRequests, hasLength(1));
    expect(api.histories, 1);
  });

  testWidgets('NG Goals is last in Portfolio and loads only when selected', (tester) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    final navigation = tester.widget<NavigationBar>(
      find.byKey(const ValueKey('subsections-dashboard')),
    );

    expect(
      navigation.destinations.cast<NavigationDestination>().map(
        (item) => item.label,
      ),
      ['Overview', 'Earnings', 'PnL', 'Allocations', 'Markets'],
    );
    expect(destination('goals'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('main-navigation')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('section-portfolio')));
    await tester.pumpAndSettle();
    final portfolio = tester.widget<NavigationBar>(
      find.byKey(const ValueKey('subsections-portfolio')),
    );
    expect(
      portfolio.destinations.cast<NavigationDestination>().map(
        (item) => item.key,
      ),
      [
        const ValueKey('destination-holdings'),
        const ValueKey('destination-activity'),
        const ValueKey('destination-accounts'),
        const ValueKey('destination-goals'),
      ],
    );

    expect(api.profiles, 2);
    expect(api.catalogs, 0);
    expect(api.detailRequests, hasLength(1));

    await openGoals(tester);

    expect(goalsContent, findsOneWidget);
    expect(content(tester).data.target!.name, api.targetName);
    expect(content(tester).data.result!.totalValue, 1000);
    expect(api.profiles, 4);
    expect(api.catalogs, 1);
    expect(api.detailRequests, hasLength(2));
    expect(api.histories, 1);
    expect(find.byTooltip('Select account'), findsNothing);
  });

  testWidgets('returning to Goals retains its verified result', (tester) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    final requests = api.requests.length;

    await select(tester, 'overview');
    expect(find.byTooltip('Select account'), findsOneWidget);

    await openGoals(tester);

    expect(api.requests.length, requests);
    expect(content(tester).data.result!.totalValue, 1000);
  });

  testWidgets('Goals refresh does not reload portfolio history', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    final histories = api.histories;
    final details = api.detailRequests.length;
    final profiles = api.profiles;

    api.total = 2000;

    await refreshGoals(tester);

    expect(content(tester).data.result!.totalValue, 2000);
    expect(api.histories, histories);
    expect(api.detailRequests, hasLength(details + 1));
    expect(api.profiles, profiles + 2);
  });

  testWidgets('Goals refresh observes changed remote target', (tester) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    expect(content(tester).data.result!.outOfToleranceCount, 2);

    api.targetName = 'Updated target';
    api.tolerance = 0.1;

    await refreshGoals(tester);

    expect(content(tester).data.target!.name, 'Updated target');
    expect(content(tester).data.target!.tolerance, 0.1);
    expect(content(tester).data.result!.outOfToleranceCount, 0);
  });

  testWidgets('Goals refresh coordinates a remote currency change', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    api.currency = 'USD';
    api.total = 2000;

    await refreshGoals(tester);

    expect(content(tester).baseCurrency, 'USD');
    expect(content(tester).data.result!.totalValue, 2000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Goals account selection leaves global filter unchanged', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    final histories = api.histories;

    await tester.tap(find.byKey(const ValueKey('goals-account-selector')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Broker USD (USD)').last);
    await tester.pumpAndSettle();

    expect(content(tester).data.accountId, secondAccount);
    expect(api.detailRequests.last.url.toString(), contains(secondAccount));
    expect(api.histories, histories);

    await select(tester, 'overview');

    expect(find.text('Account: Broker USD'), findsNothing);

    await openGoals(tester);

    expect(content(tester).data.accountId, secondAccount);
  });

  testWidgets('global account filter does not filter Goals', (tester) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Select account'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Broker EUR').last);
    await tester.pumpAndSettle();

    expect(find.text('Account: Broker EUR'), findsOneWidget);

    await openGoals(tester);

    expect(content(tester).data.accountId, isNull);
    expect(
      api.detailRequests.last.url.toString(),
      isNot(contains(firstAccount)),
    );
  });

  testWidgets('Goals request failure is local and retry recovers', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    api.failDetails = true;

    await openGoals(tester);

    expect(find.text('Could not load portfolio goals.'), findsOneWidget);
    expect(goalsContent, findsNothing);

    final histories = api.histories;

    api.failDetails = false;

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(goalsContent, findsOneWidget);
    expect(api.histories, histories);
  });

  testWidgets('unconfigured Goals does not request financial details', (
    tester,
  ) async {
    final api = GoalsApi()..configured = false;

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    expect(
      content(tester).data.status,
      PortfolioTargetsReadStatus.notConfigured,
    );
    expect(api.detailRequests, hasLength(1));
    expect(api.catalogs, 0);
  });

  testWidgets('revoked permission removes displayed financial values', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    api.restricted = true;

    await refreshGoals(tester);

    expect(content(tester).data.status, PortfolioTargetsReadStatus.restricted);
    expect(content(tester).data.result, isNull);
    expect(content(tester).data.accounts, isEmpty);
  });

  testWidgets('switching from NG to standard removes Goals safely', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();
    await openGoals(tester);

    await tester.pumpWidget(app(api, ng: false));
    await tester.pumpAndSettle();

    expect(destination('goals'), findsNothing);
    expect(goalsContent, findsNothing);
    expect(find.byKey(const ValueKey('overview-page')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching from standard to NG adds Goals lazily', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api, ng: false));
    await tester.pumpAndSettle();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    expect(destination('goals'), findsNothing);
    expect(api.catalogs, 0);

    await openGoals(tester);

    expect(goalsContent, findsOneWidget);
    expect(api.catalogs, 1);
  });

  testWidgets('old session response cannot replace new Goals data', (
    tester,
  ) async {
    final oldApi = GoalsApi();

    await tester.pumpWidget(app(oldApi));
    await tester.pumpAndSettle();

    final pending = Completer<http.Response>();
    oldApi.pendingDetails = (_) => pending.future;

    await openGoals(tester, settle: false);

    final newApi = GoalsApi()
      ..currency = 'USD'
      ..total = 3000
      ..targetName = 'New session target';

    await tester.pumpWidget(app(newApi, jwt: 'new-jwt'));
    await tester.pumpAndSettle();

    await openGoals(tester);

    expect(content(tester).data.result!.totalValue, 3000);
    expect(content(tester).baseCurrency, 'USD');

    pending.complete(oldApi.response(oldApi.details()));

    await tester.pumpAndSettle();

    expect(content(tester).data.result!.totalValue, 3000);
    expect(content(tester).data.target!.name, 'New session target');
    expect(content(tester).baseCurrency, 'USD');
    expect(tester.takeException(), isNull);
  });

  testWidgets('horizontal swipe from Accounts reaches Goals', (
    tester,
  ) async {
    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    await select(tester, 'accounts');

    await tester.drag(
      find.byKey(const ValueKey('portfolio-swipe-pages')),
      const Offset(-650, 0),
    );

    await tester.pumpAndSettle();

    final navigation = tester.widget<NavigationBar>(
      find.byKey(const ValueKey('subsections-portfolio')),
    );

    expect(navigation.selectedIndex, 3);
    expect(goalsContent, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Portfolio destinations fit a narrow smartphone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = GoalsApi();

    await tester.pumpWidget(app(api));
    await tester.pumpAndSettle();

    expect(destination('goals'), findsNothing);
    expect(tester.takeException(), isNull);

    await openGoals(tester);
    expect(destination('goals'), findsOneWidget);

    expect(goalsContent, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
