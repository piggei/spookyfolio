import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/localized_activity.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/cash_event_label.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'cash_contract_test.dart' as contract;
import 'cash_ui_test.dart' as cash;
import 'account_test_support.dart' as accounts;
import 'cash_review_fixes_test.dart' as fixes;

CashEvent event({
  String amount = '100',
  String? classification,
  String? orderId,
  String? transferId,
  String type = 'MOVEMENT',
}) => CashEvent({
  'id': contract.eventId,
  'type': type,
  if (type == 'CHECKPOINT') 'balance': amount,
  if (type == 'MOVEMENT') 'amount': amount,
  'date': '2026-01-02',
  'sequence': 1,
  'economicClassification': ?classification,
  'orderId': ?orderId,
  'transferId': ?transferId,
});

class LabelsReader extends cash.Reader {
  int calls = 0, active = 0, maximum = 0;
  bool fail = false;
  Completer<PortfolioActivity>? pending;
  @override
  Future<PortfolioActivity> getActivityById({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) async {
    calls++;
    active++;
    if (active > maximum) maximum = active;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    active--;
    if (pending != null) return pending!.future;
    if (fail) {
      throw const PortfolioApiException(
        'Synthetic refused lookup',
        statusCode: 403,
      );
    }
    return PortfolioActivity(
      id: activityId,
      date: DateTime(2026, 1, 2),
      type: 'BUY',
    );
  }
}

void main() {
  for (final row in <(String?, String, String)>[
    (null, '100', 'Cash movement'),
    (null, '-100', 'Cash movement'),
    ('EXTERNAL_CAPITAL', '100', 'Deposit'),
    ('EXTERNAL_CAPITAL', '-100', 'Withdrawal'),
    ('EXTERNAL_CAPITAL', '-0.00', 'Cash movement'),
    ('INCOME', '100', 'Income'),
    ('INCOME', '-100', 'Income'),
    ('EXPENSE', '-100', 'Expense'),
    ('EXPENSE', '100', 'Expense'),
  ]) {
    test(
      'Cash label classification ${row.$1} amount ${row.$2} is ${row.$3} without mutation',
      () {
        final e = event(amount: row.$2, classification: row.$1);
        final original = jsonEncode(e.json);
        expect(cashEventLabel(e), row.$3);
        expect(jsonEncode(e.json), original);
      },
    );
  }
  for (final row in <(String, String)>[
    ('100', 'Transfer in'),
    ('-100', 'Transfer out'),
    ('0', 'Transfer'),
  ]) {
    test(
      'Cash transfer ${row.$1} direction from proven transfer link',
      () => expect(
        cashEventLabel(event(amount: row.$1, transferId: contract.eventId)),
        row.$2,
      ),
    );
  }
  for (final row in <(String?, String)>[
    ('BUY', 'Buy'),
    ('SELL', 'Sell'),
    ('DIVIDEND', 'Dividend'),
    ('INTEREST', 'Interest'),
    ('FEE', 'Fee'),
    ('LIABILITY', 'Liability'),
    ('VALUABLE', 'Valuable'),
    ('FUTURE', 'Cash movement'),
    (null, 'Cash movement'),
  ]) {
    test(
      'Linked activity label ${row.$1} uses authoritative type not negative sign',
      () => expect(
        cashEventLabel(
          event(amount: '-100', orderId: contract.eventId),
          activityType: row.$1,
        ),
        row.$2,
      ),
    );
  }
  test('Checkpoint is reconciliation and counterparty-only transfers remain linked', () {
    expect(
      cashEventLabel(event(type: 'CHECKPOINT', amount: '-100')),
      'Reconciliation',
    );
    final e = event();
    e.json['transferCounterparty'] = {'accountId': contract.account};
    expect(cashEventLabel(e), 'Transfer in');
    expect(e.linked, isTrue);
  });
  for (final type in ['BUY', 'SELL', 'DIVIDEND', 'INTEREST']) {
    testWidgets(
      'Shared $type card orders identity charges and final amount without technical ID',
      (tester) async {
        var opens = 0;
        final a = PortfolioActivity(
          id: 'technical-activity-id',
          date: DateTime(2026, 1, 2),
          type: type,
          name: 'Instrument name',
          symbol: 'TEST',
          currency: 'GBp',
          quantity: 1,
          unitPrice: 99,
          fee: 1,
          tax: 2,
          value: 99,
          accountName: 'Test account',
          comment: 'Important note',
        );
        await fixes.mount(
          tester,
          Scaffold(
            body: ActivityCard(activity: a, onTap: () => opens++),
          ),
        );
        fixes.ordered(tester, [
          find.byKey(const ValueKey('activity-card-header')),
          find.byKey(const ValueKey('activity-card-instrument')),
          find.byKey(const ValueKey('activity-card-charges')),
          find.byKey(const ValueKey('activity-card-economic')),
        ]);
        expect(
          tester.getTopLeft(find.text('1/2/2026')).dx,
          lessThan(
            tester
                .getTopLeft(
                  find.text(
                    localizeActivityType(
                      AppLocalizations.of(
                        tester.element(find.byType(ActivityCard)),
                      )!,
                      type,
                    ),
                  ),
                )
                .dx,
          ),
        );
        expect(find.text('technical-activity-id'), findsNothing);
        expect(find.text('Fee: 1.00 GBp'), findsOneWidget);
        expect(find.text('Tax: 2.00 GBp'), findsOneWidget);
        expect(find.text('Unit price: 99.00 GBp'), findsOneWidget);
        expect(find.text('Activity value: 99.00 GBp'), findsOneWidget);
        expect(find.text('Note: Important note'), findsOneWidget);
        expect(find.text('Account: Test account'), findsOneWidget);
        await tester.tap(find.byType(ActivityCard));
        expect(opens, 1);
        expect(a.id, 'technical-activity-id');
        expect(a.fee, 1);
        expect(a.tax, 2);
      },
    );
  }
  testWidgets(
    'Opaque instrument/activity identifiers do not become ordinary card descriptions',
    (tester) async {
      await fixes.mount(
        tester,
        Scaffold(
          body: ActivityCard(
            activity: PortfolioActivity(
              id: contract.eventId,
              date: DateTime(2026, 1, 2),
              type: 'FEE',
              name: contract.eventId,
              symbol: contract.eventId,
              quantity: 0,
              unitPrice: 0,
              fee: 1,
              currency: 'EUR',
            ),
          ),
        ),
      );
      expect(find.textContaining(contract.eventId), findsNothing);
      expect(
        find.text(
          AppLocalizations.of(tester.element(find.byType(ActivityCard)))!
              .activityTypeFee,
        ),
        findsOneWidget,
      );
    },
  );
  for (final ng in [false, true]) {
    testWidgets(
      'Account actions remain exclusive to Overview and Daily Balances preserves short navigation NG=$ng',
      (tester) async {
        final reader = fixes.BalanceReader()..profile = cash.profile();
        final writer = accounts.AccountWriter(reader);
        final b = cash.Backend();
        await fixes.mount(
          tester,
          AccountDetailPage(
            account: PortfolioAccount.fromJson(reader.data),
            baseCurrency: 'EUR',
            serverUrl: accounts.server,
            jwt: 'jwt',
            client: reader,
            profile: cash.profile(),
            sessionLease: ActivitySessionLease(),
            accountService: accounts.management(reader, writer),
            isGhostfolioNg: ng,
            cashService: b.service,
          ),
        );
        expect(find.byTooltip('Edit account'), findsOneWidget);
        expect(find.byTooltip('Delete account'), findsOneWidget);
        for (final tab in ['Balances', 'Activity', if (ng) 'Cash']) {
          await tester.tap(find.text(tab).last);
          await tester.pumpAndSettle();
          expect(find.byTooltip('Edit account'), findsNothing);
          expect(find.byTooltip('Delete account'), findsNothing);
          if (tab == 'Balances') {
            expect(find.text('Daily Balances (1)'), findsOneWidget);
            expect(find.text('Balances'), findsOneWidget);
          }
          if (tab == 'Cash') {
            expect(find.textContaining('Cash Movements ('), findsOneWidget);
          }
        }
        await tester.tap(find.text('Overview').last);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Edit account'), findsOneWidget);
        expect(find.byTooltip('Delete account'), findsOneWidget);
        expect(writer.writes, 0);
        expect(b.writes, isEmpty);
      },
    );
  }
  for (final fail in [false, true]) {
    testWidgets(
      'Cash linked activity names use lazy bounded authenticated read and safely tolerate failure=$fail',
      (tester) async {
        final b = cash.Backend();
        final reader = LabelsReader()..fail = fail;
        b.data = contract.snapshotJson(
          events: [
            for (var i = 1; i <= 3; i++)
              {
                'id': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeee$i',
                'type': 'MOVEMENT',
                'amount': '-100',
                'fee': '0',
                'date': '2026-01-02',
                'sequence': i,
                'orderId': contract.eventId,
              },
          ],
        );
        final profile = cash.profile();
        await fixes.mount(
          tester,
          CashPage(
            serverUrl: accounts.server,
            jwt: 'jwt',
            accountId: contract.account,
            baseCurrency: 'EUR',
            lease: ActivitySessionLease(),
            profile: GhostfolioProfile(
              id: 'owner',
              permissions: profile.permissions,
              scopes: [...profile.scopes, 'activity:read'],
              isRestrictedView: false,
            ),
            service: CashService(client: b.service.client, reader: reader),
            onChanged: () {},
            isContextValid: () => true,
          ),
        );
        expect(reader.calls, 1);
        expect(reader.maximum, lessThanOrEqualTo(2));
        final l10n = AppLocalizations.of(
          tester.element(find.byType(CashPage)),
        )!;
        expect(
          find.text(fail ? l10n.cashMovement : l10n.activityTypeBuy),
          findsNWidgets(3),
        );
        expect(b.writes, isEmpty);
        expect(find.byTooltip('Edit Cash event'), findsNothing);
        expect(find.byTooltip('Delete Cash event'), findsNothing);
      },
    );
  }
  testWidgets(
    'Cash source labels limit unique lookups to two concurrent reads',
    (tester) async {
      final b = cash.Backend();
      final reader = LabelsReader();
      b.data = contract.snapshotJson(
        events: [
          for (var i = 1; i <= 3; i++)
            {
              'id': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeee$i',
              'type': 'MOVEMENT',
              'amount': '-100',
              'date': '2026-01-02',
              'sequence': i,
              'orderId': 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeee$i',
            },
        ],
      );
      final profile = cash.profile();
      await fixes.mount(
        tester,
        CashPage(
          serverUrl: accounts.server,
          jwt: 'jwt',
          accountId: contract.account,
          baseCurrency: 'EUR',
          lease: ActivitySessionLease(),
          profile: GhostfolioProfile(
            id: 'owner',
            permissions: profile.permissions,
            scopes: [...profile.scopes, 'activity:read'],
            isRestrictedView: false,
          ),
          service: CashService(client: b.service.client, reader: reader),
          onChanged: () {},
          isContextValid: () => true,
        ),
      );
      expect(reader.calls, 3);
      expect(reader.maximum, 2);
      expect(
        find.text(
          AppLocalizations.of(tester.element(find.byType(CashPage)))!
              .activityTypeBuy,
        ),
        findsNWidgets(3),
      );
      expect(b.writes, isEmpty);
    },
  );
  testWidgets(
    'Late activity-label result cannot cross an invalidated Cash session',
    (tester) async {
      final b = cash.Backend();
      final reader = LabelsReader()..pending = Completer<PortfolioActivity>();
      final lease = ActivitySessionLease();
      b.data = contract.snapshotJson(
        events: [
          {
            'id': contract.eventId,
            'type': 'MOVEMENT',
            'amount': '-100',
            'date': '2026-01-02',
            'sequence': 1,
            'orderId': contract.eventId,
          },
        ],
      );
      final profile = cash.profile();
      await fixes.mount(
        tester,
        CashPage(
          serverUrl: accounts.server,
          jwt: 'jwt',
          accountId: contract.account,
          baseCurrency: 'EUR',
          lease: lease,
          profile: GhostfolioProfile(
            id: 'owner',
            permissions: profile.permissions,
            scopes: [...profile.scopes, 'activity:read'],
            isRestrictedView: false,
          ),
          service: CashService(client: b.service.client, reader: reader),
          onChanged: () {},
          isContextValid: () => true,
        ),
      );
      expect(find.text('Cash movement'), findsOneWidget);
      lease.invalidate();
      reader.pending!.complete(
        PortfolioActivity(
          id: contract.eventId,
          date: DateTime(2026, 1, 2),
          type: 'BUY',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Session expired.'), findsOneWidget);
      expect(
        find.text(
          AppLocalizations.of(tester.element(find.byType(CashPage)))!
              .activityTypeBuy,
        ),
        findsNothing,
      );
      expect(b.writes, isEmpty);
    },
  );
}
