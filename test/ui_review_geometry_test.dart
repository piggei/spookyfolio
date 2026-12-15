import 'package:spookyfolio/cash_review_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_review_page.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:spookyfolio/activity_delete_flow.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/cash_review_page.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/balance_review_page.dart';
import 'package:spookyfolio/balance_write_models.dart';

import 'account_test_support.dart' as accounts;
import 'balance_test_support.dart' as balances;
import 'cash_ui_test.dart' as cash;
import 'cash_contract_test.dart' as contract;
import 'activity_update_flow_test.dart' as update;
import 'support/ui_layout_checks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAuditFont);
  testWidgets(
    'Cash negative-balance warning remains before adjacent confirmation buttons',
    (tester) async {
      final b = cash.Backend()..negative = true;
      final command = cashEventCommand(CashSnapshot(b.data), {
        'type': 'MOVEMENT',
        'amount': '-100',
        'fee': '0',
        'date': '2026-01-02',
      });
      await mountAudit(
        tester,
        CashReviewPage(
          command: command,
          rows: const {CashReviewField.amount: '-100 EUR'},
          serverUrl: accounts.server,
          jwt: 'jwt',
          lease: ActivitySessionLease(),
          service: b.service,
          isContextValid: () => true,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('cash-review-save')));
      await tester.pumpAndSettle();
      await reviewGeometry(
        tester,
        status: find.text(
          'Confirm only if you accept the negative Cash balance at the reviewed revisions.',
        ),
        back: find.byKey(const ValueKey('cash-review-back')),
        action: find.byKey(const ValueKey('cash-review-confirm-negative')),
      );
      expect(b.writes, hasLength(1));
    },
  );
  testWidgets(
    'Cash reconciliation uses the actual editor review rows and adjacent actions',
    (tester) async {
      final b = cash.Backend();
      await mountAudit(tester, cash.editor(b, mode: 'CHECKPOINT'), scale: 1.3);
      await tester.enterText(find.byKey(const ValueKey('cash-amount')), '100');
      final review = find.byKey(const ValueKey('cash-editor-review'));
      await tester.scrollUntilVisible(
        review,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Balance'), findsOneWidget);
      await reviewGeometry(
        tester,
        absentStatus: find.byKey(const ValueKey('cash-review-status')),
        back: find.byKey(const ValueKey('cash-review-back')),
        action: find.byKey(const ValueKey('cash-review-save')),
      );
      expect(b.writes, isEmpty);
      await captureAudit(tester, 'cash-reconciliation-review');
    },
  );
  for (final width in [360.0, 412.0]) {
    for (final operation in ['create', 'update', 'delete']) {
      testWidgets(
        'Account $operation messages precede adjacent buttons width=$width',
        (tester) async {
          final reader = accounts.AccountReader();
          final writer = accounts.AccountWriter(reader);
          await mountAudit(
            tester,
            AccountReviewPage(
              operation: operation,
              serverUrl: accounts.server,
              jwt: 'jwt',
              sessionLease: ActivitySessionLease(),
              service: accounts.management(reader, writer),
              original: operation == 'create'
                  ? null
                  : EditableAccount.fromJson(reader.data),
              request: operation == 'delete'
                  ? null
                  : const AccountWriteRequest(
                      name: 'Brokerage',
                      currency: 'EUR',
                      platformId: null,
                      comment: null,
                    ),
            ),
            width: width,
            scale: width == 360 ? 1.3 : 1,
          );
          await reviewGeometry(
            tester,
            status: operation == 'delete'
                ? find.byKey(const ValueKey('account-write-status'))
                : null,
            absentStatus: operation != 'delete'
                ? find.byKey(const ValueKey('account-write-status'))
                : null,
            back: find.byKey(const ValueKey('account-review-back')),
            action: find.byKey(const ValueKey('account-write-confirm')),
          );
          if (width == 360) {
            await captureAudit(tester, 'account-$operation-review');
          }
          expect(writer.writes, 0);
        },
      );
    }
    for (final operation in ['create', 'update', 'delete']) {
      testWidgets(
        'Activity $operation messages precede adjacent buttons width=$width',
        (tester) async {
          final lease = ActivitySessionLease();
          final service = ActivityManagementService();
          final Widget page = operation == 'create'
              ? ActivityCreateFlow(
                  request: update.request,
                  sessionLease: lease,
                  serverUrl: accounts.server,
                  jwt: 'jwt',
                  capabilities: ActivityBackendCapabilities.standard,
                  service: service,
                )
              : operation == 'update'
              ? ActivityUpdateFlow(
                  activityId: update.activityId,
                  request: update.request,
                  serverUrl: accounts.server,
                  jwt: 'jwt',
                  sessionLease: lease,
                  service: service,
                )
              : ActivityDeleteFlow(
                  activityId: update.activityId,
                  serverUrl: accounts.server,
                  jwt: 'jwt',
                  sessionLease: lease,
                  service: service,
                  activityLabel: 'Buy',
                  activity: PortfolioActivity(
                    id: update.activityId,
                    date: DateTime.utc(2026, 12, 2),
                    type: 'BUY',
                    symbol: 'ETF',
                    currency: 'EUR',
                    quantity: 1,
                    unitPrice: 99,
                    fee: 1,
                    tax: 2,
                    value: 99,
                  ),
                );
          await mountAudit(
            tester,
            page,
            width: width,
            scale: width == 360 ? 1.3 : 1,
          );
          final prefix = operation == 'create'
              ? 'activity-create'
              : operation == 'update'
              ? 'activity-update'
              : 'activity-delete';
          await reviewGeometry(
            tester,
            status: operation == 'delete'
                ? find.byKey(ValueKey('$prefix-status'))
                : null,
            absentStatus: operation != 'delete'
                ? find.byKey(ValueKey('$prefix-status'))
                : null,
            back: operation == 'delete'
                ? find.byKey(const ValueKey('activity-delete-back'))
                : find.widgetWithText(OutlinedButton, 'Back to editor'),
            action: find.byKey(
              ValueKey(
                operation == 'delete'
                    ? 'activity-delete-confirm'
                    : '$prefix-save',
              ),
            ),
          );
          if (width == 360) {
            await captureAudit(tester, 'activity-$operation-review');
          }
        },
      );
    }
    for (final operation in [
      'create',
      'update',
      'delete',
      'transfer',
      'checkpoint',
      'preferences',
    ]) {
      testWidgets(
        'Cash $operation messages precede adjacent buttons width=$width',
        (tester) async {
          final b = cash.Backend();
          final snapshot = CashSnapshot(b.data);
          final command = operation == 'transfer'
              ? CashCommand(
                  method: 'POST',
                  path: '/api/v1/account/transfer-balance',
                  payload: {
                    'accountIdFrom': contract.account,
                    'accountIdTo': 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
                    'balance': 100,
                    'cashRevisions': {
                      contract.account: 3,
                      'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee': 3,
                    },
                  },
                  label: 'Transfer balance',
                  accounts: {
                    contract.account: 3,
                    'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee': 3,
                  },
                  allowEmpty: true,
                )
              : operation == 'preferences'
              ? CashCommand(
                  method: 'PUT',
                  path: '/api/v1/account/${contract.account}/cash/preferences',
                  payload: {
                    'expectedRevision': 3,
                    'defaultUpdateCash': true,
                    'includeCashInPortfolio': true,
                  },
                  label: 'Cash preferences',
                  accounts: {contract.account: 3},
                )
              : operation == 'delete'
              ? CashCommand(
                  method: 'DELETE',
                  path:
                      '/api/v1/account/${contract.account}/cash/events/${contract.eventId}',
                  payload: {'expectedRevision': 3},
                  label: 'Delete Cash event',
                  accounts: {contract.account: 3},
                  eventId: contract.eventId,
                )
              : cashEventCommand(snapshot, {
                  'type': operation == 'checkpoint' ? 'CHECKPOINT' : 'MOVEMENT',
                  'date': '2026-01-02',
                  if (operation == 'checkpoint') 'balance': '100',
                  if (operation != 'checkpoint') 'amount': '100',
                  'fee': '0',
                }, eventId: operation == 'update' ? contract.eventId : null);
          await mountAudit(
            tester,
            CashReviewPage(
              command: command,
              rows: {
                CashReviewField.operation: operation,
                CashReviewField.amount: '100 EUR',
              },
              serverUrl: accounts.server,
              jwt: 'jwt',
              lease: ActivitySessionLease(),
              service: b.service,
              isContextValid: () => true,
              destructive: operation == 'delete',
            ),
            width: width,
            scale: width == 360 ? 1.3 : 1,
          );
          await reviewGeometry(
            tester,
            status: operation == 'delete'
                ? find.text(
                    'This manual event will be permanently deleted. '
                    'Balances will be rebuilt by the server.',
                  )
                : null,
            absentStatus: find.byKey(const ValueKey('cash-review-status')),
            back: find.byKey(const ValueKey('cash-review-back')),
            action: find.byKey(const ValueKey('cash-review-save')),
          );
          expect(b.writes, isEmpty);
        },
      );
    }
    for (final operation in ['create', 'update', 'delete']) {
      testWidgets(
        'Daily Balance $operation messages precede adjacent buttons width=$width',
        (tester) async {
          final b = balances.Backend();
          final original = operation == 'create' ? null : b.reader.rows.first;
          final context = await b.service.load(
            server: accounts.server,
            jwt: 'jwt',
            accountId: balances.id,
            isGhostfolioNg: false,
            isCurrent: () => true,
          );
          final day = operation == 'create' ? '2026-01-03' : '2026-01-01';
          await mountAudit(
            tester,
            BalanceReviewPage(
              server: accounts.server,
              jwt: 'jwt',
              lease: ActivitySessionLease(),
              service: b.service,
              reviewed: context,
              date: day,
              original: original == null ? null : context.balances.first,
              isCurrent: () => true,
              isGhostfolioNg: false,
              delete: operation == 'delete',
              request: operation == 'delete'
                  ? null
                  : BalanceWriteRequest(
                      date: day,
                      balance: '20',
                      currency: 'EUR',
                    ),
            ),
            width: width,
            scale: width == 360 ? 1.3 : 1,
          );
          await reviewGeometry(
            tester,
            status: find.byKey(const ValueKey('balance-review-information')),
            absentStatus: find.byKey(const ValueKey('balance-review-status')),
            back: find.byKey(const ValueKey('balance-review-back')),
            action: find.byKey(const ValueKey('balance-review-save')),
          );
          if (width == 360 && operation == 'update') {
            await captureAudit(tester, 'balance-edit-review');
          }
          expect(b.writes, isEmpty);
        },
      );
    }
  }
}
