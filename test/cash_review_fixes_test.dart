import 'package:spookyfolio/cash_review_models.dart';
import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_balance_color.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/activity_create_review_page.dart';
import 'package:spookyfolio/activity_delete_flow.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/cash_review_page.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_test_support.dart' as accounts;
import 'account_management_ui_test.dart' as account_ui;
import 'cash_contract_test.dart' as contract;
import 'cash_ui_test.dart' as cash;
import 'activity_delete_flow_test.dart' as deletion;

class BalanceReader extends accounts.AccountReader {
  @override
  Future<PortfolioAccountBalances> getAccountBalances({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async => PortfolioAccountBalances([
    PortfolioAccountBalance(
      id: 'history',
      accountId: accountId,
      date: DateTime(2026, 1, 1),
      value: data['balance'] as double?,
      valueInBaseCurrency: data['balance'] as double?,
    ),
  ]);
}

Future<void> mount(
  WidgetTester tester,
  Widget widget, {
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(900, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: brightness,
        ),
      ),
      home: widget,
    ),
  );
  await tester.pumpAndSettle();
}

void ordered(WidgetTester tester, List<Finder> items) {
  for (var i = 1; i < items.length; i++) {
    expect(
      tester.getBottomLeft(items[i - 1]).dy,
      lessThanOrEqualTo(tester.getTopLeft(items[i]).dy),
    );
  }
}

void main() {
  for (final theme in Brightness.values) {
    for (final value in <double?>[-12.5, 12.5, 0, null]) {
      testWidgets(
        'Account Cash balance colors $theme $value list detail history and unrelated values',
        (tester) async {
          final reader = BalanceReader()
            ..data['balance'] = value
            ..data['valueInBaseCurrency'] = 987.0;
          final writer = accounts.AccountWriter(reader);
          await mount(
            tester,
            account_ui.accounts(reader, writer, ActivitySessionLease()),
            brightness: theme,
          );
          final context = tester.element(find.byType(Scaffold).first);
          final colors = Theme.of(context).colorScheme;
          expect(
            accountBalanceColor(context, value),
            value != null && value < 0 ? colors.error : colors.onSurface,
          );
          for (final raw in ['-0', '-0.000', '0', '0.001']) {
            expect(accountBalanceColor(context, raw), colors.onSurface);
          }
          expect(
            accountBalanceColor(context, '-0.000000000000000000000000000001'),
            colors.error,
          );
          final text = value == null ? null : '${value.toStringAsFixed(2)} EUR';
          if (text != null) {
            expect(
              tester.widget<Text>(find.text(text)).style!.color,
              value != null && value < 0 ? colors.error : colors.onSurface,
            );
          }
          expect(
            tester.widget<Text>(find.text('987.00 EUR')).style?.color,
            isNull,
          );
          await account_ui.openDetail(tester);
          expect(find.byType(AccountDetailPage), findsOneWidget);
          if (text != null) {
            expect(
              tester.widget<Text>(find.text(text)).style!.color,
              value != null && value < 0 ? colors.error : colors.onSurface,
            );
          }
          await tester.tap(find.text('Balances').last);
          await tester.pumpAndSettle();
          final historic = find.byKey(const ValueKey('balance-history'));
          final balances = find.descendant(
            of: historic,
            matching: find.byType(Text),
          );
          final numeric = tester
              .widgetList<Text>(balances)
              .where((w) => w.data?.contains('EUR') == true || w.data == '—')
              .toList();
          expect(numeric, isNotEmpty);
          for (final t in numeric) {
            expect(
              t.style?.color,
              value != null && value < 0 ? colors.error : colors.onSurface,
            );
          }
          expect(writer.writes, 0);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  for (final theme in Brightness.values) {
    testWidgets(
      'Cash linked charges and exact manual fees remain distinct $theme',
      (tester) async {
        final b = cash.Backend();
        b.data = contract.snapshotJson(
          events: [
            {
              'id': contract.eventId,
              'type': 'MOVEMENT',
              'amount': '-100',
              'fee': '0',
              'date': '2026-01-02',
              'sequence': 1,
              'orderId': contract.eventId,
            },
            {
              'id': 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
              'type': 'MOVEMENT',
              'amount': '-99',
              'fee': '1.125',
              'date': '2026-01-02',
              'sequence': 2,
            },
          ],
        );
        b.data['balances'] = [
          {'date': '2026-01-02', 'value': '-12.5'},
        ];
        final original = jsonEncode(b.data);
        await mount(
          tester,
          CashPage(
            serverUrl: accounts.server,
            jwt: 'jwt',
            accountId: contract.account,
            baseCurrency: 'EUR',
            lease: ActivitySessionLease(),
            profile: cash.profile(),
            service: b.service,
            onChanged: () {},
            isContextValid: () => true,
          ),
          brightness: theme,
        );
        expect(find.text('Includes activity charges'), findsOneWidget);
        expect(find.textContaining('Fee 0'), findsNothing);
        expect(find.text('Value: -99.00 EUR'), findsOneWidget);
        expect(find.text('Fee: 1.13 EUR'), findsOneWidget);
        final t = tester.widget<Text>(find.text('-12.50 EUR'));
        expect(
          t.style?.color,
          Theme.of(tester.element(find.text('-12.50 EUR'))).colorScheme.error,
        );
        expect(jsonEncode(b.data), original);
        expect(b.writes, isEmpty);
      },
    );
  }
  for (final operation in ['CREATE', 'EDIT', 'DELETE', 'TRANSFER']) {
    testWidgets(
      'Cash $operation review card status adjacent Back and Save preserve payload',
      (tester) async {
        final b = cash.Backend();
        final s = CashSnapshot(b.data);
        final event = {
          'type': 'MOVEMENT',
          'date': '2026-01-02',
          'amount': '-99.000000000000000000000000000001',
          'fee': '1.125',
          'comment': 'unchanged',
        };
        final CashCommand command;
        if (operation == 'TRANSFER') {
          const destination = 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee';
          command = CashCommand(
            method: 'POST',
            path: '/api/v1/account/transfer-balance',
            payload: {
              'accountIdFrom': contract.account,
              'accountIdTo': destination,
              'balance': 99.25,
              'cashRevisions': {contract.account: 3, destination: 3},
            },
            label: 'Transfer balance',
            accounts: {contract.account: 3, destination: 3},
            allowEmpty: true,
          );
        } else if (operation == 'DELETE') {
          command = CashCommand(
            method: 'DELETE',
            path:
                '/api/v1/account/${contract.account}/cash/events/${contract.eventId}',
            payload: {'expectedRevision': 3},
            label: 'Delete Cash event',
            accounts: {contract.account: 3},
            eventId: contract.eventId,
          );
        } else {
          command = cashEventCommand(
            s,
            event,
            eventId: operation == 'EDIT' ? contract.eventId : null,
          );
        }
        final original = jsonEncode(command.payload);
        await mount(
          tester,
          CashReviewPage(
            command: command,
            rows: const {
              CashReviewField.currency: 'EUR',
              CashReviewField.amount: '-99',
              CashReviewField.fee: '1.125',
            },
            serverUrl: accounts.server,
            jwt: 'jwt',
            lease: ActivitySessionLease(),
            service: b.service,
            isContextValid: () => true,
            destructive: operation == 'DELETE',
          ),
        );
        final back = find.byKey(const ValueKey('cash-review-back')),
            save = find.byKey(const ValueKey('cash-review-save'));
        ordered(tester, [
          find.byKey(const ValueKey('cash-review-card')),
          if (operation == 'DELETE')
            find.text(
              'This manual event will be permanently deleted. '
              'Balances will be rebuilt by the server.',
            ),
          back,
          save,
        ]);
        expect(
          tester.getTopLeft(save).dy - tester.getBottomLeft(back).dy,
          closeTo(8, 0.01),
        );
        expect(tester.getSize(back).width, tester.getSize(save).width);
        expect(find.text('Review before saving.'), findsNothing);
        expect(find.byKey(const ValueKey('cash-review-status')), findsNothing);
        expect(
          find.text(operation == 'DELETE' ? 'Back to Cash' : 'Back to editor'),
          findsOneWidget,
        );
        expect(b.writes, isEmpty);
        await cash.tap(tester, 'cash-review-save');
        expect(b.writes.length, 1);
        expect(b.writes.single.method, command.method);
        expect(b.writes.single.url.path, command.path);
        expect(jsonDecode(b.writes.single.body), jsonDecode(original));
        expect(jsonEncode(command.payload), original);
      },
    );
  }
  for (final title in ['Review activity', 'Review activity changes']) {
    for (final type in ['BUY', 'SELL']) {
      testWidgets(
        '$title $type Currency follows Symbol Tax precedes final economic summary',
        (tester) async {
          final payload = {
            'type': type,
            'symbol': 'TEST',
            'currency': 'GBp',
            'quantity': 1,
            'unitPrice': 99,
            'fee': 1,
            'tax': 2,
          };
          final original = jsonEncode(payload);
          await mount(
            tester,
            ActivityCreateReviewPage(title: title, payload: payload),
          );
          ordered(tester, [
            find.text('Symbol'),
            find.text('Currency'),
            find.text('Quantity'),
            find.text('Unit price'),
            find.text('Fee'),
            find.text('Tax'),
            find.text(type == 'BUY' ? 'Total cost' : 'Net proceeds'),
          ]);
          expect(
            find.text(type == 'BUY' ? '102.00 GBp' : '96.00 GBp'),
            findsOneWidget,
          );
          expect(jsonEncode(payload), original);
        },
      );
    }
  }
  for (final type in ['BUY', 'SELL']) {
    testWidgets('DELETE $type Tax before total also without Activity value', (
      tester,
    ) async {
      final service = deletion.FakeDeleteService();
      await mount(
        tester,
        ActivityDeleteFlow(
          activityId: deletion.activityId,
          serverUrl: accounts.server,
          jwt: 'jwt',
          sessionLease: ActivitySessionLease(),
          service: service,
          activity: PortfolioActivity(
            id: deletion.activityId,
            date: DateTime(2026, 1, 1),
            type: type,
            symbol: 'TEST',
            currency: 'GBp',
            quantity: 1,
            unitPrice: 99,
            fee: 1,
            tax: 2,
          ),
        ),
      );
      ordered(tester, [
        find.text('Symbol'),
        find.text('Currency'),
        find.text('Quantity'),
        find.text('Unit price'),
        find.text('Fees'),
        find.text('Tax'),
        find.text(type == 'BUY' ? 'Total cost' : 'Net proceeds'),
      ]);
      expect(
        find.text(type == 'BUY' ? '102.00 GBp' : '96.00 GBp'),
        findsOneWidget,
      );
      expect(service.calls, 0);
    });
  }
}
