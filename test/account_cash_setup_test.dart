import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_editor_page.dart';
import 'package:spookyfolio/account_review_page.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'cash_contract_test.dart' as contract;
import 'account_test_support.dart' as accounts;

GhostfolioProfile profile() => const GhostfolioProfile(
  id: 'owner',
  isRestrictedView: false,
  permissions: ['createAccount', 'updateAccount', 'deleteAccount'],
  scopes: [
    'account:read',
    'account:create',
    'account:update',
    'account:delete',
    'portfolio:read:values',
  ],
);
http.Response reply(Object v) => http.Response(
  jsonEncode(v),
  200,
  headers: {'content-type': 'application/json'},
);
Future<void> mount(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(800, 1500);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(localizationsDelegates: appLocalizationDelegates, home: w),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String key) async {
  final f = find.byKey(ValueKey(key));
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'account creation partial Cash failure preserves ID and recovery never POSTs the account twice',
    (tester) async {
      final reader = accounts.AccountReader()..profile = profile();
      final writer = accounts.AccountWriter(reader);
      var cashWrites = 0;
      var configured = false;
      final cash = CashService(
        reader: reader,
        client: CashClient(
          clientFactory: () => MockClient((r) async {
            if (r.method == 'GET') {
              return reply({
                ...contract.snapshotJson(revision: configured ? 1 : 0),
                'accountId': accounts.newAccountId,
              });
            }
            cashWrites++;
            if (cashWrites == 1) {
              return http.Response(
                '{}',
                503,
                headers: {'content-type': 'application/json'},
              );
            }
            configured = true;
            reader.created.single['cashManagement'] = {
              'defaultUpdateCash': true,
              'includeCashInPortfolio': true,
              'openingDate': '1900-01-01',
            };
            return reply({
              ...contract.snapshotJson(revision: 1),
              'accountId': accounts.newAccountId,
            });
          }),
        ),
      );
      await mount(
        tester,
        AccountReviewPage(
          operation: 'create',
          serverUrl: accounts.server,
          jwt: 'jwt',
          sessionLease: ActivitySessionLease(),
          service: accounts.management(reader, writer),
          cashService: cash,
          request: const AccountWriteRequest(
            name: 'New managed',
            currency: 'EUR',
            platformId: null,
            comment: null,
            cashSetup: AccountCashSetup(
              enabled: true,
              defaultUpdateCash: true,
              includeCashInPortfolio: true,
            ),
          ),
        ),
      );
      expect(writer.writes, 0);
      await tap(tester, 'account-write-confirm');
      expect(writer.creates, 1);
      expect(cashWrites, 1);
      expect(
        find.textContaining('Account saved (${accounts.newAccountId})'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
      await tap(tester, 'account-cash-resume');
      expect(writer.creates, 1);
      expect(writer.deletes, 0);
      expect(cashWrites, 2);
      expect(find.text('Account saved successfully.'), findsOneWidget);
    },
  );

  testWidgets(
    'metadata-only managed account edit performs no Cash preference mutation',
    (tester) async {
      final reader = accounts.AccountReader()
        ..profile = profile()
        ..data['cashManagement'] = {
          'defaultUpdateCash': true,
          'includeCashInPortfolio': true,
          'openingDate': '1900-01-01',
        };
      final writer = accounts.AccountWriter(reader);
      var cashWrites = 0;
      final cash = CashService(
        reader: reader,
        client: CashClient(
          clientFactory: () => MockClient((r) async {
            if (r.method != 'GET') cashWrites++;
            return reply(contract.snapshotJson());
          }),
        ),
      );
      await mount(
        tester,
        AccountEditorPage(
          serverUrl: accounts.server,
          jwt: 'jwt',
          sessionLease: ActivitySessionLease(),
          service: accounts.management(reader, writer),
          client: reader,
          original: accounts.original(reader),
          isGhostfolioNg: true,
          canConfigureCash: true,
          cashService: cash,
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Renamed',
      );
      await tap(tester, 'account-editor-review');
      final review = tester.widget<AccountReviewPage>(
        find.byType(AccountReviewPage),
      );
      expect(review.request!.cashSetup!.needsConfiguration, false);
      await tap(tester, 'account-write-confirm');
      expect(writer.updates, 1);
      expect(cashWrites, 0);
    },
  );

  for (final managed in [false, true]) {
    testWidgets(
      'NG account CREATE managed=$managed keeps settings in review and activates only after account identity is saved',
      (tester) async {
        final reader = accounts.AccountReader()..profile = profile();
        final writer = accounts.AccountWriter(reader);
        var cashWrites = 0, revision = 0;
        final cash = CashService(
          reader: reader,
          client: CashClient(
            clientFactory: () => MockClient((r) async {
              if (r.method != 'GET') {
                cashWrites++;
                revision++;
                reader.created.single['cashManagement'] = {
                  'defaultUpdateCash': true,
                  'includeCashInPortfolio': true,
                  'openingDate': '1900-01-01',
                };
              }
              return reply({
                ...contract.snapshotJson(revision: revision),
                'accountId': accounts.newAccountId,
                'defaultUpdateCash': revision > 0,
                'balances': [
                  {'date': '2026-01-02', 'value': '2000'},
                ],
              });
            }),
          ),
        );
        await mount(
          tester,
          AccountEditorPage(
            serverUrl: accounts.server,
            jwt: 'jwt',
            sessionLease: ActivitySessionLease(),
            service: accounts.management(reader, writer),
            client: reader,
            isGhostfolioNg: true,
            canConfigureCash: true,
            cashService: cash,
          ),
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const ValueKey('account-enable-cash')),
              )
              .value,
          true,
        );
        await tester.enterText(
          find.byKey(const ValueKey('account-editor-name')),
          'Synthetic NG',
        );
        await tester.enterText(
          find.byKey(const ValueKey('account-editor-balance')),
          '2000',
        );
        if (!managed) await tap(tester, 'account-enable-cash');
        await tap(tester, 'account-editor-review');
        expect(writer.writes, 0);
        expect(cashWrites, 0);
        final review = tester.widget<AccountReviewPage>(
          find.byType(AccountReviewPage),
        );
        expect(review.request!.cashSetup!.enabled, managed);
        expect(review.request!.cashSetup!.defaultUpdateCash, true);
        expect(review.request!.cashSetup!.includeCashInPortfolio, true);
        await tap(tester, 'account-write-confirm');
        expect(writer.creates, 1);
        expect(writer.payload!['balance'], 2000);
        expect(writer.payload!.containsKey('cashSetup'), false);
        expect(cashWrites, managed ? 1 : 0);
        expect(find.text('Account saved successfully.'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'partial account EDIT recovery resumes preferences without repeating metadata PUT',
    (tester) async {
      final reader = accounts.AccountReader()..profile = profile();
      final writer = accounts.AccountWriter(reader);
      var writes = 0, revision = 0;
      final cash = CashService(
        reader: reader,
        client: CashClient(
          clientFactory: () => MockClient((r) async {
            if (r.method != 'GET') {
              writes++;
              if (writes == 1) {
                return http.Response(
                  '{}',
                  503,
                  headers: {'content-type': 'application/json'},
                );
              }
              revision = 1;
              reader.data['cashManagement'] = {
                'defaultUpdateCash': true,
                'includeCashInPortfolio': true,
                'openingDate': '1900-01-01',
              };
            }
            return reply(contract.snapshotJson(revision: revision));
          }),
        ),
      );
      await mount(
        tester,
        AccountReviewPage(
          operation: 'update',
          serverUrl: accounts.server,
          jwt: 'jwt',
          sessionLease: ActivitySessionLease(),
          service: accounts.management(reader, writer),
          cashService: cash,
          original: accounts.original(reader),
          request: const AccountWriteRequest(
            name: 'Updated',
            currency: 'EUR',
            platformId: null,
            comment: 'Original notes',
            cashSetup: AccountCashSetup(
              enabled: true,
              defaultUpdateCash: true,
              includeCashInPortfolio: true,
            ),
          ),
        ),
      );
      await tap(tester, 'account-write-confirm');
      expect(writer.updates, 1);
      expect(writes, 1);
      await tap(tester, 'account-cash-resume');
      expect(writer.updates, 1);
      expect(writer.creates, 0);
      expect(writes, 2);
      expect(find.text('Account saved successfully.'), findsOneWidget);
    },
  );
}
