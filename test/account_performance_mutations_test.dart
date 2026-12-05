import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_session_lease.dart';

import 'account_performance_test.dart' show performance, value;
import 'account_management_ui_test.dart' as accounts;
import 'account_test_support.dart' as f;
import 'balance_ui_test.dart' as balances;
import 'balance_test_support.dart' as history;

void main() {
  testWidgets('confirmed account edit reopens with authoritative performance', (
    tester,
  ) async {
    final reader = f.AccountReader()
      ..accountPerformance = performance(10, 0.1)
      ..data['valueInBaseCurrency'] = 1000;
    final writer = f.AccountWriter(reader);
    await accounts.mount(
      tester,
      accounts.accounts(reader, writer, ActivitySessionLease()),
    );
    await accounts.openDetail(tester);
    expect(value(tester, 'Change incl. FX').data, '10.00 EUR');
    expect(reader.accountPerformanceReads, 1);
    await accounts.tapKey(tester, 'account-detail-edit');
    await tester.enterText(
      find.byKey(const ValueKey('account-editor-name')),
      'Renamed',
    );
    await accounts.tapKey(tester, 'account-editor-review');
    reader.accountPerformance = performance(77, 0.77);
    await accounts.tapKey(tester, 'account-write-confirm');
    await accounts.tapKey(tester, 'account-write-done');
    await tester.tap(find.text('Renamed').first);
    await tester.pumpAndSettle();
    expect(value(tester, 'Change incl. FX').data, '77.00 EUR');
    expect(value(tester, 'Return incl. FX').data, '77.00%');
    expect(reader.accountPerformanceReads, 2);
    expect(writer.writes, 1);
  });
  for (final managed in [false, true]) {
    testWidgets(
      'confirmed ${managed ? 'NG Cash reconciliation' : 'historical balance'} refreshes performance once',
      (tester) async {
        final backend = history.Backend();
        backend.reader.accountPerformance = performance(10, 0.1);
        backend.reader.data['valueInBaseCurrency'] = 1000;
        backend.reader.managed = managed;
        backend.cashRevision = managed ? 3 : 0;
        backend.afterWrite = () =>
            backend.reader.accountPerformance = performance(-77, -0.77);
        await balances.mount(tester, balances.detail(backend, ng: managed));
        expect(backend.reader.accountPerformanceReads, 1);
        await balances.balances(tester);
        await balances.tap(tester, 'balance-create');
        if (managed) {
          await tester.enterText(
            find.byKey(const ValueKey('cash-amount')),
            '2000',
          );
          await balances.tap(tester, 'cash-editor-review');
          await balances.tap(tester, 'cash-review-save');
          await balances.tap(tester, 'cash-review-done');
        } else {
          await balances.input(tester, '2026-01-03', '2000');
          await balances.tap(tester, 'balance-review-save');
          await balances.tap(tester, 'balance-review-done');
        }
        expect(backend.writes, hasLength(1));
        expect(backend.reader.accountPerformanceReads, 2);
        await tester.tap(find.text('Overview').last);
        await tester.pumpAndSettle();
        expect(value(tester, 'Change incl. FX').data, '-77.00 EUR');
        expect(value(tester, 'Return incl. FX').data, '-77.00%');
        expect(backend.reader.accountPerformanceReads, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
