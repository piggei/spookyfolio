import 'package:spookyfolio/portfolio_client.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';

import 'account_management_shell_test.dart' as shell;
import 'account_management_ui_test.dart' as ui;
import 'account_test_support.dart' as accounts;
import 'cash_contract_test.dart' as contract;
import 'cash_ui_test.dart' as cash;

class CashShellReader extends shell.ShellAccounts {
  bool balanceError = false;
  @override
  Future<PortfolioAccountBalances> getAccountBalances({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    if (balanceError) {
      throw const PortfolioApiException(
        'Synthetic balance failure',
        statusCode: 503,
      );
    }
    return const PortfolioAccountBalances([]);
  }
}

void main() {
  for (final failedBalances in [false, true]) {
    testWidgets(
      'confirmed Cash mutation refreshes ledger portfolio and selector while preserving Cash section and account filter balancesFailure=$failedBalances',
      (tester) async {
        final reader = CashShellReader()
          ..balanceError = failedBalances
          ..profile = cash.profile()
          ..data['cashManagement'] = {
            'defaultUpdateCash': true,
            'includeCashInPortfolio': true,
            'openingDate': '1900-01-01',
          };
        final writer = accounts.AccountWriter(reader);
        var revision = 3, writes = 0;
        var balance = '1745';
        final service = CashService(
          reader: reader,
          client: CashClient(
            clientFactory: () => MockClient((r) async {
              if (r.method != 'GET') {
                writes++;
                revision++;
                balance = '1845';
                reader.data['balance'] = 1845;
              }
              return http.Response(
                jsonEncode({
                  ...contract.snapshotJson(revision: revision),
                  'balances': [
                    {'date': '2026-01-02', 'value': balance},
                  ],
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          ),
        );
        await ui.mount(
          tester,
          MobileShell(
            serverUrl: accounts.server,
            jwt: 'jwt',
            client: reader,
            accountService: accounts.management(reader, writer),
            cashService: service,
            isGhostfolioNg: true,
            sessionLease: ActivitySessionLease(),
            onSignOut: () async {},
          ),
        );
        await tester.tap(find.byTooltip('Select account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Brokerage'));
        await tester.pumpAndSettle();
        await shell.section(tester, 'Portfolio');
        await ui.tapKey(tester, 'destination-accounts');
        await ui.openDetail(tester);
        await tester.tap(find.text('Cash').last);
        await tester.pumpAndSettle();
        await cash.tap(tester, 'cash-add');
        await tester.enterText(
          find.byKey(const ValueKey('cash-amount')),
          '100',
        );
        await cash.tap(tester, 'cash-editor-review');
        await cash.tap(tester, 'cash-review-save');
        await cash.tap(tester, 'cash-review-done');
        expect(writes, 1);
        expect(writer.writes, 0);
        expect(reader.filteredDetails, [
          accounts.accountId,
          accounts.accountId,
        ]);
        expect(find.text('1,845.00 EUR'), findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar).last)
              .selectedIndex,
          3,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        final before = reader.catalogCalls;
        await tester.tap(find.byTooltip('Select account'));
        await tester.pumpAndSettle();
        // The mutation already reread the catalog; the selector shares that Future.
        expect(reader.catalogCalls, before);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
