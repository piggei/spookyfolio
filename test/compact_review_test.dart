import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/account_review_page.dart';
import 'package:spookyfolio/account_management_service.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/balance_review_page.dart';
import 'package:spookyfolio/balance_management_service.dart';
import 'package:spookyfolio/balance_write_models.dart';
import 'package:spookyfolio/cash_review_page.dart';
import 'package:spookyfolio/cash_review_models.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/portfolio_client.dart';

const accountId = '11111111-2222-4333-8444-555555555555';
const eventId = '22222222-3333-4444-8555-666666666666';
const server = 'https://example.test';
const token = 'test-token';
const date = '2026-11-28';

const activity = ActivityWriteRequest(
  type: 'BUY',
  date: date,
  currency: 'EUR',
  symbol: 'VWCE.MI',
  dataSource: 'YAHOO',
  quantity: '5',
  unitPrice: '100',
  fee: '1',
);

const accountRequest = AccountWriteRequest(
  name: 'Brokerage',
  currency: 'EUR',
  platformId: null,
  comment: null,
);

const originalAccount = EditableAccount(
  id: accountId,
  name: 'Brokerage',
  currency: 'EUR',
  platformId: null,
  comment: null,
  activitiesCount: 0,
);

Future<void> mount(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;

  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      supportedLocales: const [Locale('en')],
      localizationsDelegates: appLocalizationDelegates,
      home: page,
    ),
  );

  await tester.pumpAndSettle();
}

void enabledButton(WidgetTester tester, String key) {
  final finder = find.byKey(ValueKey(key));

  expect(finder, findsOneWidget);
  expect(finder.hitTestable(), findsOneWidget);

  expect(tester.widget<FilledButton>(finder).onPressed, isNotNull);
}

void noStatus(String key) {
  expect(find.byKey(ValueKey(key)), findsNothing);
}

BalanceReviewPage balancePage({
  required ActivitySessionLease lease,
  bool delete = false,
  bool replace = false,
}) {
  final original = delete || replace
      ? PortfolioAccountBalance(
          id: eventId,
          accountId: accountId,
          date: DateTime.utc(2026, 11, 28),
          value: 100,
        )
      : null;

  return BalanceReviewPage(
    server: server,
    jwt: token,
    lease: lease,
    service: BalanceManagementService(),
    reviewed: BalanceContext(
      account: const PortfolioAccount(
        id: accountId,
        name: 'Brokerage',
        currency: 'EUR',
      ),
      profile: const GhostfolioProfile(
        id: 'test-user',
        baseCurrency: 'EUR',
        isRestrictedView: false,
      ),
      balances: [?original],
      managedCash: false,
    ),
    date: date,
    original: original,
    isCurrent: () => true,
    isGhostfolioNg: false,
    delete: delete,
    request: delete
        ? null
        : const BalanceWriteRequest(
            date: date,
            balance: '125',
            currency: 'EUR',
          ),
  );
}

CashReviewPage cashPage({
  required ActivitySessionLease lease,
  bool destructive = false,
}) {
  return CashReviewPage(
    command: CashCommand(
      method: destructive ? 'DELETE' : 'POST',
      path: destructive
          ? '/api/v1/account/$accountId/cash/events/$eventId'
          : '/api/v1/account/$accountId/cash/events',
      payload: {
        'expectedRevision': 1,
        if (!destructive) ...{'date': date, 'type': 'MOVEMENT', 'amount': '25'},
      },
      label: 'Save',
      kind: destructive
          ? CashCommandKind.deleteEvent
          : CashCommandKind.saveEvent,
      accounts: const {accountId: 1},
      eventId: destructive ? eventId : null,
    ),
    rows: const {
      CashReviewField.account: 'Brokerage',
      CashReviewField.currency: 'EUR',
      CashReviewField.amount: '25 EUR',
    },
    serverUrl: server,
    jwt: token,
    lease: lease,
    service: CashService(),
    isContextValid: () => true,
    destructive: destructive,
  );
}

void main() {
  testWidgets('ready CREATE hides redundant validation status', (tester) async {
    await mount(
      tester,
      ActivityCreateFlow(
        request: activity,
        sessionLease: ActivitySessionLease(),
        serverUrl: server,
        jwt: token,
        capabilities: ActivityBackendCapabilities.standard,
        service: ActivityManagementService(),
      ),
    );

    noStatus('activity-create-status');
    enabledButton(tester, 'activity-create-save');

    expect(find.byKey(const ValueKey('activity-review-back')), findsOneWidget);
  });

  testWidgets('ready UPDATE hides redundant validation status', (tester) async {
    await mount(
      tester,
      ActivityUpdateFlow(
        activityId: eventId,
        request: activity,
        serverUrl: server,
        jwt: token,
        sessionLease: ActivitySessionLease(),
        service: ActivityManagementService(),
      ),
    );

    noStatus('activity-update-status');
    enabledButton(tester, 'activity-update-save');
  });

  testWidgets('ready account review omits validation status', (tester) async {
    await mount(
      tester,
      AccountReviewPage(
        operation: 'create',
        serverUrl: server,
        jwt: token,
        sessionLease: ActivitySessionLease(),
        service: AccountManagementService(),
        request: accountRequest,
      ),
    );

    noStatus('account-write-status');
    enabledButton(tester, 'account-write-confirm');
  });

  testWidgets('account deletion preserves permanent deletion warning', (
    tester,
  ) async {
    await mount(
      tester,
      AccountReviewPage(
        operation: 'delete',
        serverUrl: server,
        jwt: token,
        sessionLease: ActivitySessionLease(),
        service: AccountManagementService(),
        original: originalAccount,
      ),
    );

    expect(
      find.text(
        'This account and its balance history will be permanently deleted.',
      ),
      findsOneWidget,
    );

    enabledButton(tester, 'account-write-confirm');
  });

  for (final scenario in ['create', 'replace', 'delete']) {
    testWidgets('balance $scenario preserves operation information', (
      tester,
    ) async {
      await mount(
        tester,
        balancePage(
          lease: ActivitySessionLease(),
          replace: scenario == 'replace',
          delete: scenario == 'delete',
        ),
      );

      noStatus('balance-review-status');

      expect(
        find.byKey(const ValueKey('balance-review-information')),
        findsOneWidget,
      );

      enabledButton(tester, 'balance-review-save');
    });
  }

  testWidgets('ready Cash review hides redundant prompt', (tester) async {
    await mount(tester, cashPage(lease: ActivitySessionLease()));

    noStatus('cash-review-status');
    enabledButton(tester, 'cash-review-save');
  });

  testWidgets('Cash deletion retains its destructive warning', (tester) async {
    await mount(
      tester,
      cashPage(lease: ActivitySessionLease(), destructive: true),
    );

    noStatus('cash-review-status');

    expect(
      find.text(
        'This manual event will be permanently deleted. '
        'Balances will be rebuilt by the server.',
      ),
      findsOneWidget,
    );

    enabledButton(tester, 'cash-review-save');
  });

  testWidgets('expired Cash session restores status and removes save', (
    tester,
  ) async {
    final lease = ActivitySessionLease();

    await mount(tester, cashPage(lease: lease));

    noStatus('cash-review-status');

    lease.invalidate();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cash-review-status')), findsOneWidget);

    expect(find.byKey(const ValueKey('cash-review-save')), findsNothing);
  });

  testWidgets('expired balance session restores status and removes save', (
    tester,
  ) async {
    final lease = ActivitySessionLease();

    await mount(tester, balancePage(lease: lease));

    noStatus('balance-review-status');

    lease.invalidate();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('balance-review-status')), findsOneWidget);

    expect(find.byKey(const ValueKey('balance-review-save')), findsNothing);
  });
}
