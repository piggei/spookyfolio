import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_write_client.dart';

import 'activity_update_flow_test.dart' as update;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/portfolio_client.dart';

const account = '11111111-2222-4333-8444-555555555555';
const legacy = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
EditableActivity activity(bool? linked) => EditableActivity(
  id: account,
  type: 'BUY',
  date: '2026-01-02',
  currency: 'GBP',
  assetCurrency: 'GBp',
  symbol: 'TEST.L',
  dataSource: 'YAHOO',
  quantity: 1,
  unitPrice: 99,
  fee: 1,
  tax: 5,
  accountId: account,
  updateAccountBalance: linked,
);
Finder checkbox() => find.byKey(const ValueKey('activity-update-cash-balance'));
Future<void> mount(
  WidgetTester tester,
  List<ActivityWriteRequest> drafts, {
  bool defaultCash = true,
  EditableActivity? initial,
  bool standard = false,
}) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityEditorPage(
        serverUrl: 'https://example.test',
        jwt: 'jwt',
        baseCurrency: 'EUR',
        initialActivity: initial,
        initialAccountId: account,
        isGhostfolioNg: !standard,
        sessionLease: ActivitySessionLease(),
        onDraftReady: drafts.add,
        accounts: [
          PortfolioAccount(
            id: account,
            name: 'Managed',
            currency: 'EUR',
            cashManagement: AccountCashPreferences(
              defaultUpdateCash: defaultCash,
              includeCashInPortfolio: true,
              openingDate: '2020-01-01',
            ),
          ),
          const PortfolioAccount(id: legacy, name: 'Legacy', currency: 'EUR'),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> review(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Review changes'));
  await tester.tap(find.text('Review changes'));
  await tester.pumpAndSettle();
}

void main() {
  for (final defaultCash in [true, false]) {
    testWidgets(
      'CREATE managed preference $defaultCash is initialized and omitted on wire until explicit choice',
      (tester) async {
        final drafts = <ActivityWriteRequest>[];
        await mount(tester, drafts, defaultCash: defaultCash);
        expect(tester.widget<CheckboxListTile>(checkbox()).value, defaultCash);
        // Switch to a manual type so creation needs no external instrument lookup.
        await tester.tap(find.text('BUY').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('FEE').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Description'),
          'Test fee',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount'),
          '1',
        );
        await tester.ensureVisible(find.text('Review activity'));
        await tester.tap(find.text('Review activity'));
        await tester.pumpAndSettle();
        expect(
          drafts.single.toCreateJson().containsKey('updateAccountBalance'),
          isFalse,
        );
        expect(
          find.text('Account default (${defaultCash ? 'Yes' : 'No'})'),
          findsOneWidget,
        );
      },
    );
  }
  for (final linked in [true, false, null]) {
    testWidgets(
      'EDIT authoritative link $linked is prefilled independently of account preference and omitted unchanged',
      (tester) async {
        final drafts = <ActivityWriteRequest>[];
        await mount(
          tester,
          drafts,
          defaultCash: linked != true,
          initial: activity(linked),
        );
        expect(tester.widget<CheckboxListTile>(checkbox()).value, linked);
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Notes (optional)'),
          'Notes only',
        );
        await review(tester);
        expect(
          drafts.single
              .toUpdateJson(account)
              .containsKey('updateAccountBalance'),
          isFalse,
        );
        expect(find.text('Keep existing Cash link'), findsOneWidget);
        expect(drafts.single.currency, 'GBP');
        expect(drafts.single.unitPrice, '99');
        expect(drafts.single.fee, '1');
        expect(drafts.single.tax, '5');
      },
    );
  }
  for (final linked in [true, false]) {
    testWidgets('EDIT explicit Cash ${!linked} is sent, including false', (
      tester,
    ) async {
      final drafts = <ActivityWriteRequest>[];
      await mount(tester, drafts, initial: activity(linked));
      await tester.ensureVisible(checkbox());
      await tester.tap(checkbox());
      await tester.pumpAndSettle();
      await review(tester);
      expect(
        drafts.single.toUpdateJson(account)['updateAccountBalance'],
        !linked,
      );
    });
  }
  testWidgets('linked EDIT removing account requires explicit detachment', (
    tester,
  ) async {
    final drafts = <ActivityWriteRequest>[];
    await mount(tester, drafts, initial: activity(true));
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No account').last);
    await tester.pumpAndSettle();
    await review(tester);
    expect(drafts, isEmpty);
    expect(find.textContaining('explicitly disable the link'), findsOneWidget);
    await tester.ensureVisible(checkbox());
    await tester.tap(checkbox());
    await tester.pumpAndSettle();
    await review(tester);
    expect(
      drafts.single.toUpdateJson(account, clearAccount: true)['accountId'],
      isNull,
    );
    expect(drafts.single.updateAccountBalance, false);
  });
  testWidgets(
    'linked EDIT moving to legacy destination cannot silently discard or recreate ledger',
    (tester) async {
      final drafts = <ActivityWriteRequest>[];
      await mount(tester, drafts, initial: activity(true));
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Legacy · EUR').last);
      await tester.pumpAndSettle();
      await review(tester);
      expect(drafts, isEmpty);
    },
  );
  testWidgets(
    'linked EDIT before managed opening requires explicit detachment',
    (tester) async {
      final drafts = <ActivityWriteRequest>[];
      await mount(tester, drafts, initial: activity(true));
      await tester.enterText(
        find.byKey(const ValueKey('activity-date')),
        '2019-01-02',
      );
      await review(tester);
      expect(drafts, isEmpty);
    },
  );
  testWidgets(
    'standard EDIT does not expose or serialize unsupported PUT Cash flag',
    (tester) async {
      final drafts = <ActivityWriteRequest>[];
      await mount(tester, drafts, initial: activity(null), standard: true);
      expect(checkbox(), findsNothing);
      await review(tester);
      expect(
        drafts.single.toUpdateJson(account).containsKey('updateAccountBalance'),
        isFalse,
      );
      expect(drafts.single.toUpdateJson(account).containsKey('tax'), isFalse);
    },
  );
  testWidgets(
    'moving a linked activity can explicitly confirm distinct source and destination deficits without automatic retries',
    (tester) async {
      final service = update.FakeUpdateService()..queueRequests = true;
      final lease = ActivitySessionLease();
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,

          home: ActivityUpdateFlow(
            activityId: account,
            sourceAccountId: account,
            request: const ActivityWriteRequest(
              type: 'BUY',
              date: '2026-01-02',
              currency: 'EUR',
              symbol: 'TEST',
              dataSource: 'YAHOO',
              quantity: '1',
              unitPrice: '99',
              fee: '1',
              accountId: legacy,
            ),
            serverUrl: 'https://example.test',
            jwt: 'jwt',
            sessionLease: lease,
            service: service,
            capabilities: ActivityBackendCapabilities.ghostfolioNg,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('activity-update-save')));
      await tester.pump();
      service.pendingRequests[0].completeError(
        const ActivityWriteException(
          'Negative source',
          statusCode: 409,
          code: 'CASH_CONFIRMATION_REQUIRED',
          details: {
            'code': 'CASH_CONFIRMATION_REQUIRED',
            'accountId': account,
            'revision': 7,
            'negativeBalanceDate': '2026-01-02',
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(service.calls, 1);
      await tester.tap(
        find.byKey(const ValueKey('activity-update-confirm-cash')),
      );
      await tester.pump();
      service.pendingRequests[1].completeError(
        const ActivityWriteException(
          'Negative destination',
          statusCode: 409,
          code: 'CASH_CONFIRMATION_REQUIRED',
          details: {
            'code': 'CASH_CONFIRMATION_REQUIRED',
            'accountId': legacy,
            'revision': 9,
            'negativeBalanceDate': '2026-01-02',
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(service.calls, 2);
      expect(
        find.byKey(const ValueKey('activity-update-confirm-cash')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('activity-update-confirm-cash')),
      );
      await tester.pump();
      expect(service.calls, 3);
      expect(service.confirmations.last!.toJson()['cashRevisions'], {
        account: 7,
        legacy: 9,
      });
      service.pendingRequests[2].complete({'id': account});
      await tester.pumpAndSettle();
      expect(find.text('Activity updated successfully.'), findsOneWidget);
    },
  );
  test('older NG account metadata remains readable with unavailable preferences explicit', () {
    final a = PortfolioAccount.fromJson({
      'id': account,
      'name': 'Older',
      'currency': 'EUR',
      'cashManagement': {'defaultUpdateCash': true},
    });
    expect(a.cashManagement, isNotNull);
    expect(a.cashManagement!.defaultUpdateCash, true);
    expect(a.cashManagement!.includeCashInPortfolio, isNull);
    expect(a.cashManagement!.openingDate, isNull);
  });
  for (final selected in [true, false]) {
    testWidgets(
      'CREATE explicit $selected survives account reselection and historical managed date',
      (tester) async {
        final drafts = <ActivityWriteRequest>[];
        await mount(tester, drafts, defaultCash: !selected);
        await tester.tap(find.text('BUY').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('FEE').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(checkbox());
        await tester.tap(checkbox());
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<String?>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Legacy · EUR').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<String?>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Managed · EUR').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('activity-date')),
          '2026-01-02',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Description'),
          'Explicit choice',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount'),
          '1',
        );
        await tester.ensureVisible(find.text('Review activity'));
        await tester.tap(find.text('Review activity'));
        await tester.pumpAndSettle();
        expect(drafts.single.updateAccountBalance, selected);
      },
    );
  }
}
