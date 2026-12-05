import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/account_write_client.dart';

import 'account_test_support.dart';
import 'account_management_ui_test.dart' as ui;

class ShellAccounts extends AccountReader {
  int globalDetails = 0;
  final filteredDetails = <String>[];
  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    globalDetails++;
    return const PortfolioSnapshot(holdings: []);
  }

  @override
  Future<PortfolioSnapshot> getDetailsForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    filteredDetails.add(accountId);
    return const PortfolioSnapshot(holdings: []);
  }

  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async => const PortfolioHistory([]);
  @override
  Future<PortfolioHistory> getHistoryForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    String? range,
  }) async => const PortfolioHistory([]);
}

Future<void> section(WidgetTester tester, String name) async {
  await ui.tapKey(tester, 'main-navigation');
  await ui.tapKey(tester, 'section-${name.toLowerCase()}');
}

Future<void> start(
  WidgetTester tester,
  ShellAccounts reader,
  AccountWriter writer,
) async {
  await ui.mount(
    tester,
    MobileShell(
      serverUrl: server,
      jwt: 'jwt',
      client: reader,
      accountService: management(reader, writer),
      sessionLease: ActivitySessionLease(),
      onSignOut: () async {},
    ),
  );
  await tester.tap(find.byTooltip('Select account'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Brokerage'));
  await tester.pumpAndSettle();
  expect(reader.filteredDetails, [accountId]);
  await section(tester, 'Portfolio');
  await ui.tapKey(tester, 'destination-accounts');
}

void main() {
  testWidgets(
    'confirmed rename refreshes portfolio and invalidates account-selector catalog',
    (tester) async {
      final reader = ShellAccounts();
      final writer = AccountWriter(reader);
      await start(tester, reader, writer);
      await ui.openDetail(tester);
      await ui.tapKey(tester, 'account-detail-edit');
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Renamed',
      );
      await ui.tapKey(tester, 'account-editor-review');
      await ui.tapKey(tester, 'account-write-confirm');
      await ui.tapKey(tester, 'account-write-done');
      expect(reader.filteredDetails, [accountId, accountId]);
      final before = reader.catalogCalls;
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      // The mutation already reread the catalog; the selector shares that Future.
      expect(reader.catalogCalls, before);
      expect(find.text('Brokerage'), findsNothing);
      expect(find.text('Renamed'), findsWidgets);
      Navigator.of(tester.element(find.text('Select account'))).pop();
      await tester.pumpAndSettle();
      await section(tester, 'Dashboard');
      expect(find.text('Account: Renamed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'confirmed deletion clears selected account before portfolio refresh',
    (tester) async {
      final reader = ShellAccounts();
      final writer = AccountWriter(reader);
      await start(tester, reader, writer);
      final before = reader.globalDetails;
      await ui.openDetail(tester);
      await ui.tapKey(tester, 'account-detail-delete');
      await ui.tapKey(tester, 'account-write-confirm');
      await ui.tapKey(tester, 'account-write-done');
      expect(reader.globalDetails, before + 1);
      expect(reader.filteredDetails, [accountId]);
      await section(tester, 'Dashboard');
      expect(find.textContaining('Account: '), findsNothing);
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      expect(find.text('Brokerage'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'CREATE retains active account filter while making new account selectable',
    (tester) async {
      final reader = ShellAccounts();
      final writer = AccountWriter(reader);
      await start(tester, reader, writer);
      final before = reader.globalDetails;
      await ui.tapKey(tester, 'account-create');
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Savings',
      );
      await ui.tapKey(tester, 'account-editor-review');
      await ui.tapKey(tester, 'account-write-confirm');
      await ui.tapKey(tester, 'account-write-done');
      expect(reader.globalDetails, before);
      expect(reader.filteredDetails, [accountId, accountId]);
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      expect(find.text('Savings'), findsWidgets);
      expect(find.text('Brokerage'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'uncertain deletion reconciles without retaining a possibly removed account filter',
    (tester) async {
      final reader = ShellAccounts();
      final writer = AccountWriter(reader)
        ..error = const AccountWriteOutcomeUnknownException('Result uncertain');
      await start(tester, reader, writer);
      final before = reader.globalDetails;
      await ui.openDetail(tester);
      await ui.tapKey(tester, 'account-detail-delete');
      await ui.tapKey(tester, 'account-write-confirm');
      expect(find.text('Account deleted successfully.'), findsNothing);
      await ui.tapKey(tester, 'account-write-reconcile');
      expect(reader.globalDetails, before + 1);
      expect(reader.filteredDetails, [accountId]);
      expect(writer.deletes, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
