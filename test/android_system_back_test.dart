import 'package:spookyfolio/cash_review_models.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'invested_earned_navigation_test.dart' as shell;

import 'package:spookyfolio/account_review_page.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/cash_review_page.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/balance_editor_page.dart';
import 'package:spookyfolio/balance_review_page.dart';
import 'package:spookyfolio/balance_write_models.dart';

import 'balance_test_support.dart' as balances;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/activity_detail_page.dart';
import 'package:spookyfolio/holding_detail.dart';
import 'package:spookyfolio/holding_detail_data.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/account_editor_page.dart';
import 'package:spookyfolio/activity_create_review_page.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_route.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_models.dart';

import 'account_detail_page_test.dart' as accounts;
import 'activity_detail_page_test.dart' as activities;
import 'holding_detail_refresh_test.dart' as holdings;
import 'account_test_support.dart' as management;
import 'cash_ui_test.dart' as cash;

Future<void> predictive(WidgetTester tester, {bool cancel = false}) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  for (final call in [
    const MethodCall('startBackGesture', {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    }),
    MethodCall(cancel ? 'cancelBackGesture' : 'commitBackGesture'),
  ]) {
    await messenger.handlePlatformMessage(
      'flutter/backgesture',
      const StandardMethodCodec().encodeMethodCall(call),
      (_) {},
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final platform = <MethodCall>[];
  setUp(() {
    platform.clear();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        platform.add(call);
        return null;
      },
    );
  });
  tearDown(
    () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  BalanceContext balanceContext() => BalanceContext(
    account: accounts.account,
    profile: balances.profile(),
    balances: [],
    managedCash: false,
  );
  Widget page(String name) => switch (name) {
    'Account review' => AccountReviewPage(
      operation: 'create',
      serverUrl: management.server,
      jwt: 'jwt',
      sessionLease: ActivitySessionLease(),
      service: management.management(
        management.AccountReader(),
        management.AccountWriter(management.AccountReader()),
      ),
      request: const AccountWriteRequest(
        name: 'New',
        currency: 'EUR',
        platformId: null,
        comment: null,
      ),
    ),
    'Cash review' => CashReviewPage(
      command: cashEventCommand(CashSnapshot(cash.Backend().data), {
        'type': 'MOVEMENT',
        'amount': '100',
        'fee': '0',
        'date': '2026-12-03',
      }),
      rows: const {
        CashReviewField.currency: 'EUR',
        CashReviewField.amount: '100',
      },
      serverUrl: management.server,
      jwt: 'jwt',
      lease: ActivitySessionLease(),
      service: cash.Backend().service,
      isContextValid: () => true,
    ),
    'Balance editor' => BalanceEditorPage(
      server: management.server,
      jwt: 'jwt',
      lease: ActivitySessionLease(),
      service: balances.Backend().service,
      contextData: balanceContext(),
      isCurrent: () => true,
      isGhostfolioNg: false,
    ),
    'Balance review' => BalanceReviewPage(
      server: management.server,
      jwt: 'jwt',
      lease: ActivitySessionLease(),
      service: balances.Backend().service,
      reviewed: balanceContext(),
      date: '2026-12-03',
      original: null,
      isCurrent: () => true,
      isGhostfolioNg: false,
      request: const BalanceWriteRequest(
        date: '2026-12-03',
        balance: '100',
        currency: 'USD',
      ),
    ),

    'Account detail' => AccountDetailPage(
      account: accounts.account,
      baseCurrency: 'EUR',
      serverUrl: accounts.serverUrl,
      jwt: 'jwt',
      client: accounts.FakeAccountClient(),
    ),
    'Holding detail' => HoldingDetailPage(
      client: holdings.RefreshHoldings(),
      financialProfile: const GhostfolioProfile(
        id: 'test-user',
        baseCurrency: 'EUR',
      ),
      holding: holdings.position,
      baseCurrency: 'EUR',
      serverUrl: 'https://example.test',
      jwt: 'jwt',
      loadDetail: () async => const HoldingDetailData(assetCurrency: 'EUR'),
    ),
    'Activity detail' => ActivityDetailPage(
      activityId: activities.activityId,
      baseCurrency: 'EUR',
      serverUrl: 'https://example.test',
      jwt: 'jwt',
      client: activities.FakeActivityDetailClient(),
    ),
    'Activity editor' => ActivityEditorPage(
      serverUrl: 'https://example.test',
      jwt: 'jwt',
      client: accounts.FakeAccountClient(),
      sessionLease: ActivitySessionLease(),
    ),
    'Account editor' => AccountEditorPage(
      serverUrl: management.server,
      jwt: 'jwt',
      sessionLease: ActivitySessionLease(),
      service: management.management(
        management.AccountReader(),
        management.AccountWriter(management.AccountReader()),
      ),
    ),
    'Cash editor' => cash.editor(cash.Backend()),
    _ => ActivityCreateReviewPage(
      payload: {
        'type': 'BUY',
        'date': '2026-12-03',
        'symbol': 'ETF',
        'currency': 'EUR',
        'quantity': 1,
        'unitPrice': 99,
        'fee': 1,
      },
    ),
  };
  for (final name in [
    'Account detail',
    'Holding detail',
    'Activity detail',
    'Activity editor',
    'Account editor',
    'Cash editor',
    'Activity review',
    'Account review',
    'Cash review',
    'Balance editor',
    'Balance review',
  ]) {
    for (final gesture in [false, true]) {
      testWidgets(
        '$name Android ${gesture ? 'predictive' : 'button'} returns to preceding route without exiting',
        (tester) async {
          final navigator = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: appLocalizationDelegates,

              navigatorKey: navigator,
              home: const Scaffold(body: Text('Previous screen')),
            ),
          );
          await tester.pumpAndSettle();
          navigator.currentState!.push<void>(
            MaterialPageRoute(builder: (_) => page(name)),
          );
          await tester.pumpAndSettle();
          expect(navigator.currentState!.canPop(), isTrue);
          expect(
            platform
                .where(
                  (c) => c.method == 'SystemNavigator.setFrameworkHandlesBack',
                )
                .last
                .arguments,
            isTrue,
          );
          if (gesture) {
            await predictive(tester);
          } else {
            expect(await binding.handlePopRoute(), isTrue);
            await tester.pumpAndSettle();
          }
          expect(find.text('Previous screen'), findsOneWidget);
          expect(
            platform.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'MobileShell section Back is handled before root exit and detail preserves section',
    (tester) async {
      await tester.pumpWidget(shell.app(shell.Api()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('main-navigation')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('section-portfolio')));
      await tester.pumpAndSettle();
      tester
          .widget<NavigationBar>(find.byType(NavigationBar))
          .onDestinationSelected!(1);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      final navigator = Navigator.of(
        tester.element(find.byType(NavigationBar)),
      );
      navigator.push<void>(
        MaterialPageRoute(builder: (_) => page('Activity detail')),
      );
      await tester.pumpAndSettle();
      await predictive(tester);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      await binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(platform.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
      expect(await binding.handlePopRoute(), isFalse);
      await tester.pumpAndSettle();
      expect(
        platform.where((c) => c.method == 'SystemNavigator.pop'),
        hasLength(1),
      );
    },
  );
  testWidgets('root permits Android exit; no permanent global interception', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: Scaffold(body: Text('Root')),
      ),
    );
    await tester.pumpAndSettle();
    expect(await binding.handlePopRoute(), isFalse);
    await tester.pumpAndSettle();
    expect(
      platform.where((c) => c.method == 'SystemNavigator.pop'),
      hasLength(1),
    );
  });
  testWidgets('predictive cancellation leaves detail mounted', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        navigatorKey: navigator,
        home: const Scaffold(body: Text('Root')),
      ),
    );
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => page('Activity detail')),
    );
    await tester.pumpAndSettle();
    await predictive(tester, cancel: true);
    expect(find.byType(ActivityDetailPage), findsOneWidget);
    expect(navigator.currentState!.canPop(), isTrue);
    expect(platform.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
  });
  for (final gesture in [false, true]) {
    testWidgets(
      'pending CREATE blocks Android Back and completed route preserves typed result gesture=$gesture',
      (tester) async {
        final pending = Completer<Map<String, dynamic>>();
        final lease = ActivitySessionLease();
        final state = GlobalKey<ActivityCreateFlowState>();
        final navigator = GlobalKey<NavigatorState>();
        ActivityEditorResult? result;
        var writes = 0;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationDelegates,

            navigatorKey: navigator,
            home: const Scaffold(body: Text('Root')),
          ),
        );
        final operation = navigator.currentState!.push<ActivityEditorResult>(
          ActivityCreateRoute(
            result: () => state.currentState?.navigationResult,
            builder: (_) => ActivityCreateFlow(
              key: state,
              sessionLease: lease,
              coordinator: ActivityCreateCoordinator(() {
                writes++;
                return pending.future;
              }),
              request: ActivityWriteRequest(
                type: 'BUY',
                date: '2026-12-03',
                currency: 'EUR',
                symbol: 'ETF',
                dataSource: 'YAHOO',
                quantity: '1',
                unitPrice: '99',
                fee: '1',
              ),
            ),
          ),
        );
        operation.then((value) => result = value);
        await tester.pumpAndSettle();
        final saving = state.currentState!.submitCreate();
        await tester.pump();
        if (gesture) {
          await binding.defaultBinaryMessenger.handlePlatformMessage(
            'flutter/backgesture',
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('commitBackGesture'),
            ),
            (_) {},
          );
        } else {
          await binding.handlePopRoute();
        }
        await tester.pump();
        expect(find.byType(ActivityCreateFlow), findsOneWidget);
        expect(writes, 1);
        expect(
          platform.where((c) => c.method == 'SystemNavigator.pop'),
          isEmpty,
        );
        pending.complete({'id': 'created'});
        await saving;
        await tester.pumpAndSettle();
        if (gesture) {
          await predictive(tester);
        } else {
          await binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        expect(result, ActivityEditorResult.created);
        expect(find.text('Root'), findsOneWidget);
        expect(writes, 1);
      },
    );
  }
}
