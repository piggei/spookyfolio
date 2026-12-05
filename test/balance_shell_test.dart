import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/activity_session_lease.dart';

import 'account_test_support.dart' as accounts;
import 'account_management_ui_test.dart' as ui;
import 'account_management_shell_test.dart' as shell;
import 'balance_test_support.dart' as f;
import 'balance_ui_test.dart' as balance;
import 'support/local_map_bundle.dart';

void main() {
  for (final operation in ['older edit', 'create', 'delete last']) {
    testWidgets(
      'confirmed balance $operation refreshes root allocations catalog and overview preserving filter and section',
      (tester) async {
        final b = f.Backend();
        if (operation == 'delete last') {
          b.reader.rows = [f.row(f.lastId, '2026-01-02', 100)];
        }
        await ui.mount(
          tester,
          DefaultAssetBundle(
            bundle: LocalMapBundle(),
            child: MobileShell(
              serverUrl: accounts.server,
              jwt: 'jwt',
              client: b.reader,
              balanceService: b.service,
              cashService: b.cashService,
              sessionLease: ActivitySessionLease(),
              onSignOut: () async {},
            ),
          ),
        );
        await tester.tap(find.byTooltip('Select account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Brokerage'));
        await tester.pumpAndSettle();
        await ui.tapKey(tester, 'destination-allocations');
        final before = b.reader.allocationReads;
        await shell.section(tester, 'Portfolio');
        await ui.tapKey(tester, 'destination-accounts');
        await ui.openDetail(tester);
        await balance.balances(tester);
        if (operation == 'delete last') {
          b.afterWrite = () => b.reader.data['balance'] = 0;
          await balance.tap(tester, 'balance-delete-${f.lastId}');
        } else {
          if (operation == 'create') {
            b.afterWrite = () => b.reader.data['balance'] = 42;
            await balance.tap(tester, 'balance-create');
            await balance.input(tester, '2026-01-03', '42');
          } else {
            await balance.tap(tester, 'balance-edit-${f.firstId}');
            await balance.input(tester, '2026-01-01', '20');
          }
        }
        await balance.tap(tester, 'balance-review-save');
        await balance.tap(tester, 'balance-review-done');
        expect(b.writes, hasLength(1));
        expect(b.reader.allocationReads, before + 1);
        expect(b.reader.allocationAccounts.last, f.id);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar).last)
              .selectedIndex,
          1,
        );
        final expected = operation == 'older edit'
            ? '100'
            : operation == 'create'
            ? '42'
            : '0';
        await tester.tap(find.text('Overview').last);
        await tester.pumpAndSettle();
        expect(find.text('$expected.00 EUR'), findsWidgets);
        await tester.pageBack();
        await tester.pumpAndSettle();
        final catalogBefore = b.reader.catalogCalls;
        await tester.tap(find.byTooltip('Select account'));
        await tester.pumpAndSettle();
        // The mutation already reread the catalog; the selector shares that Future.
        expect(b.reader.catalogCalls, catalogBefore);
        expect(find.text('Brokerage'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
