import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/accounts_page.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/account_editor_page.dart';
import 'package:spookyfolio/account_review_page.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/account_write_client.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_test_support.dart';

Future<void> mount(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(700, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(localizationsDelegates: appLocalizationDelegates, home: widget),
  );
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget accounts(
  AccountReader reader,
  AccountWriter writer,
  ActivitySessionLease lease, {
  List<String> operations = const ['create', 'update', 'delete'],
  void Function(AccountMutationResult)? onChanged,
}) => AccountsPage(
  serverUrl: server,
  jwt: 'jwt',
  baseCurrency: 'EUR',
  client: reader,
  profile: writeProfile(operations: operations),
  sessionLease: lease,
  accountService: management(reader, writer),
  onAccountChanged: onChanged,
);
Future<void> openDetail(WidgetTester tester) async {
  await tester.tap(find.text('Brokerage').first);
  await tester.pumpAndSettle();
  expect(find.byType(AccountDetailPage), findsOneWidget);
}

void main() {
  testWidgets('presentation masks account amounts and prevents management', (
    tester,
  ) async {
    final reader = AccountReader()
      ..data['balance'] = 987654.32
      ..data['valueInBaseCurrency'] = 123456.78
      ..data['allocationInPercentage'] = .25;
    final writer = AccountWriter(reader);
    final lease = ActivitySessionLease();
    Widget page(bool presentation) => AccountsPage(
      serverUrl: server,
      jwt: 'jwt',
      baseCurrency: 'EUR',
      client: reader,
      profile: writeProfile(),
      sessionLease: lease,
      accountService: management(reader, writer),
      presentation: presentation,
    );
    await mount(tester, page(false));
    final balance = find.text('987,654.32 EUR', skipOffstage: false);
    final value = find.text('123,456.78 EUR', skipOffstage: false);
    expect(balance, findsOneWidget);
    expect(value, findsOneWidget);
    expect(find.byKey(const ValueKey('account-create')), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: page(true),
      ),
    );
    await tester.pumpAndSettle();
    expect(balance, findsNothing);
    expect(value, findsNothing);
    expect(find.text('••••••'), findsWidgets);
    expect(find.byKey(const ValueKey('account-create')), findsNothing);
    final reads = (
      reader.catalogCalls,
      reader.editableCalls,
      reader.accountPerformanceReads,
    );
    await tester.tap(find.text('Brokerage').first);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('presentation-account-detail')),
      findsOneWidget,
    );
    expect(find.byType(AccountDetailPage, skipOffstage: false), findsNothing);
    expect(balance, findsNothing);
    expect(value, findsNothing);
    expect(find.byKey(const ValueKey('account-detail-edit')), findsNothing);
    expect(find.byKey(const ValueKey('account-detail-delete')), findsNothing);
    expect((
      reader.catalogCalls,
      reader.editableCalls,
      reader.accountPerformanceReads,
    ), reads);
    expect(writer.writes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'write actions require profile and live session; read-only navigation remains available',
    (tester) async {
      final reader = AccountReader();
      await mount(
        tester,
        AccountsPage(
          serverUrl: server,
          jwt: 'jwt',
          baseCurrency: 'EUR',
          client: reader,
        ),
      );
      expect(find.byKey(const ValueKey('account-create')), findsNothing);
      await openDetail(tester);
      expect(find.byKey(const ValueKey('account-detail-edit')), findsNothing);
      expect(find.byKey(const ValueKey('account-detail-delete')), findsNothing);
    },
  );
  testWidgets(
    'CREATE preview and cancel perform no mutation; confirmed save refreshes catalog',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      final results = <AccountMutationResult>[];
      await mount(
        tester,
        accounts(
          reader,
          writer,
          ActivitySessionLease(),
          onChanged: results.add,
        ),
      );
      await tapKey(tester, 'account-create');
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Savings',
      );
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-balance')),
        '-12.345',
      );
      await tapKey(tester, 'account-editor-review');
      expect(writer.writes, 0);
      expect(find.text('-12.345 EUR'), findsOneWidget);
      await tapKey(tester, 'account-review-back');
      expect(writer.writes, 0);
      expect(find.byType(AccountEditorPage), findsOneWidget);
      await tapKey(tester, 'account-editor-review');
      await tester.tap(find.byKey(const ValueKey('account-write-confirm')));
      await tester.tap(find.byKey(const ValueKey('account-write-confirm')));
      await tester.pumpAndSettle();
      expect(writer.creates, 1);
      expect(writer.payload!['balance'], -12.345);
      expect(find.text('Account saved successfully.'), findsOneWidget);
      expect(reader.catalogCalls, 1);
      await tapKey(tester, 'account-write-done');
      expect(find.byType(AccountEditorPage), findsNothing);
      expect(reader.catalogCalls, 2);
      expect(find.text('Savings'), findsOneWidget);
      expect(find.text('Brokerage'), findsOneWidget);
      expect(results.single.operation, 'create');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'EDIT preserves original cash by default and explicitly clears notes/platform',
    (tester) async {
      final reader = AccountReader()
        ..data['platformId'] = platformId
        ..data['platform'] = {'name': 'Test Broker'};
      final writer = AccountWriter(reader);
      await mount(tester, accounts(reader, writer, ActivitySessionLease()));
      await openDetail(tester);
      await tapKey(tester, 'account-detail-edit');
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('account-editor-name')),
            )
            .controller!
            .text,
        'Brokerage',
      );
      expect(
        find.byKey(const ValueKey('account-editor-balance')),
        findsNothing,
      );
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Renamed',
      );
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-notes')),
        '',
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('None').last);
      await tester.pumpAndSettle();
      await tapKey(tester, 'account-editor-review');
      expect(find.text('Unchanged'), findsOneWidget);
      final platformRow = find
          .ancestor(of: find.text('Platform'), matching: find.byType(Row))
          .first;
      expect(
        find.descendant(of: platformRow, matching: find.text('None')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: platformRow, matching: find.text('Test Broker')),
        findsNothing,
      );
      expect(writer.writes, 0);
      await tapKey(tester, 'account-write-confirm');
      expect(writer.updates, 1);
      expect(writer.payload!.containsKey('balance'), isFalse);
      expect(writer.payload!.containsKey('tags'), isFalse);
      expect(writer.payload!['platformId'], isNull);
      expect(writer.payload!['comment'], isNull);
      await tapKey(tester, 'account-write-done');
      expect(find.byType(AccountDetailPage), findsNothing);
      expect(find.text('Renamed'), findsOneWidget);
      expect(reader.catalogCalls, 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'explicit cash update uses precise prefill and review checkpoint warning',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      await mount(tester, accounts(reader, writer, ActivitySessionLease()));
      await openDetail(tester);
      await tapKey(tester, 'account-detail-edit');
      await tapKey(tester, 'account-editor-update-balance');
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('account-editor-balance')),
            )
            .controller!
            .text,
        '0.000000001',
      );
      await tapKey(tester, 'account-editor-review');
      expect(
        find.text('The cash balance will be recorded for today.'),
        findsOneWidget,
      );
      await tapKey(tester, 'account-write-confirm');
      expect(writer.payload!['balance'], 1e-9);
      expect(writer.updates, 1);
    },
  );
  testWidgets(
    'account with activities has warning and no permanent-delete confirmation',
    (tester) async {
      final reader = AccountReader()..data['activitiesCount'] = 3;
      final writer = AccountWriter(reader);
      await mount(tester, accounts(reader, writer, ActivitySessionLease()));
      await openDetail(tester);
      await tapKey(tester, 'account-detail-delete');
      expect(
        find.text('This account contains 3 activities and cannot be deleted.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
      await tapKey(tester, 'account-review-back');
      expect(writer.deletes, 0);
      expect(reader.catalogCalls, 1);
    },
  );
  testWidgets(
    'empty account DELETE needs explicit confirmation and refreshes after Done',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      final results = <AccountMutationResult>[];
      await mount(
        tester,
        accounts(
          reader,
          writer,
          ActivitySessionLease(),
          onChanged: results.add,
        ),
      );
      await openDetail(tester);
      await tapKey(tester, 'account-detail-delete');
      expect(writer.deletes, 0);
      await tapKey(tester, 'account-review-back');
      expect(writer.deletes, 0);
      await tapKey(tester, 'account-detail-delete');
      await tapKey(tester, 'account-write-confirm');
      expect(writer.deletes, 1);
      await tapKey(tester, 'account-write-done');
      expect(find.text('No accounts found.'), findsOneWidget);
      expect(results.single.operation, 'delete');
      expect(reader.catalogCalls, 2);
    },
  );
  testWidgets(
    'activity added after preview blocks DELETE on final fresh check',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      await mount(tester, accounts(reader, writer, ActivitySessionLease()));
      await openDetail(tester);
      await tapKey(tester, 'account-detail-delete');
      reader.data['activitiesCount'] = 1;
      await tapKey(tester, 'account-write-confirm');
      expect(writer.deletes, 0);
      expect(
        find.text('This account contains 1 activity and cannot be deleted.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('missing activity count fails closed without DELETE', (
    tester,
  ) async {
    final reader = AccountReader()..data.remove('activitiesCount');
    final writer = AccountWriter(reader);
    await mount(tester, accounts(reader, writer, ActivitySessionLease()));
    await openDetail(tester);
    await tapKey(tester, 'account-detail-delete');
    expect(
      find.textContaining('Could not verify linked activities'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
    expect(writer.writes, 0);
  });
  testWidgets('DELETE permission does not require UPDATE permission', (
    tester,
  ) async {
    final reader = AccountReader()
      ..profile = writeProfile(operations: ['delete']);
    final writer = AccountWriter(reader);
    await mount(
      tester,
      accounts(reader, writer, ActivitySessionLease(), operations: ['delete']),
    );
    expect(find.byKey(const ValueKey('account-create')), findsNothing);
    await openDetail(tester);
    expect(find.byKey(const ValueKey('account-detail-edit')), findsNothing);
    expect(find.byKey(const ValueKey('account-detail-delete')), findsOneWidget);
  });
  testWidgets(
    'uncertain save cannot retry and returns a reconciliation result',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader)
        ..error = const AccountWriteOutcomeUnknownException(
          'Result uncertain. Refresh accounts.',
        );
      final results = <AccountMutationResult>[];
      await mount(
        tester,
        accounts(
          reader,
          writer,
          ActivitySessionLease(),
          onChanged: results.add,
        ),
      );
      await tapKey(tester, 'account-create');
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Savings',
      );
      await tapKey(tester, 'account-editor-review');
      await tapKey(tester, 'account-write-confirm');
      expect(writer.creates, 1);
      expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
      expect(find.text('Account saved successfully.'), findsNothing);
      await tapKey(tester, 'account-write-reconcile');
      expect(results.single.operation, 'reconcile');
      expect(reader.catalogCalls, 2);
      expect(writer.creates, 1);
    },
  );
  testWidgets(
    'fresh authorization revocation prevents save despite initial UI permission',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      await mount(tester, accounts(reader, writer, ActivitySessionLease()));
      await tapKey(tester, 'account-create');
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Savings',
      );
      await tapKey(tester, 'account-editor-review');
      reader.profile = writeProfile(operations: []);
      await tapKey(tester, 'account-write-confirm');
      expect(writer.writes, 0);
      expect(find.text('Session expired or access denied'), findsOneWidget);
    },
  );
  testWidgets('invalidated session hides editor form and cannot save', (
    tester,
  ) async {
    final reader = AccountReader();
    final writer = AccountWriter(reader);
    final lease = ActivitySessionLease();
    await mount(tester, accounts(reader, writer, lease));
    await tapKey(tester, 'account-create');
    lease.invalidate();
    await tester.pumpAndSettle();
    expect(
      find.text('Session expired. Return to the connection screen.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('account-editor-review')), findsNothing);
    expect(writer.writes, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('invalidated session ignores a pending mutation completion', (
    tester,
  ) async {
    final reader = AccountReader();
    final writer = AccountWriter(reader)..pending = Completer();
    final lease = ActivitySessionLease();
    await mount(
      tester,
      AccountReviewPage(
        operation: 'create',
        serverUrl: server,
        jwt: 'jwt',
        sessionLease: lease,
        service: management(reader, writer),
        request: draft,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('account-write-confirm')));
    await tester.pump();
    expect(writer.creates, 1);
    lease.invalidate();
    writer.pending!.complete({'id': newAccountId});
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-write-done')), findsNothing);
    expect(
      find.text('Session expired. Return to the connection screen.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'changed parent context prevents a previously opened review from writing',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      var valid = true;
      await mount(
        tester,
        AccountEditorPage(
          serverUrl: server,
          jwt: 'jwt',
          sessionLease: ActivitySessionLease(),
          service: management(reader, writer),
          client: reader,
          isContextValid: () => valid,
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-name')),
        'Savings',
      );
      await tapKey(tester, 'account-editor-review');
      valid = false;
      await tester.tap(find.byKey(const ValueKey('account-write-confirm')));
      await tester.pump();
      expect(writer.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('late old-context account GET cannot navigate to editor', (
    tester,
  ) async {
    final reader = AccountReader();
    final writer = AccountWriter(reader);
    final lease = ActivitySessionLease();
    await mount(tester, accounts(reader, writer, lease));
    await openDetail(tester);
    reader.pendingAccount = Completer();
    await tester.tap(find.byKey(const ValueKey('account-detail-edit')));
    await tester.pump();
    lease.invalidate();
    reader.pendingAccount!.complete(reader.data);
    await tester.pumpAndSettle();
    expect(find.byType(AccountEditorPage), findsNothing);
    expect(writer.writes, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('NG managed Cash keeps currency and balance controls locked', (
    tester,
  ) async {
    final reader = AccountReader()
      ..data['cashManagement'] = {'defaultUpdateCash': true};
    final writer = AccountWriter(reader);
    await mount(tester, accounts(reader, writer, ActivitySessionLease()));
    await openDetail(tester);
    await tapKey(tester, 'account-detail-edit');
    final currency = tester.widget<DropdownButtonFormField<String>>(
      find.byKey(const ValueKey('account-editor-currency')),
    );
    expect(currency.onChanged, isNull);
    expect(
      find.byKey(const ValueKey('account-editor-update-balance')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('account-editor-balance')), findsNothing);
    expect(find.textContaining('Use Cash reconciliation'), findsOneWidget);
    expect(writer.writes, 0);
  });

  for (final operation in ['create', 'update', 'delete']) {
    testWidgets(
      'Back after confirmed $operation returns outcome and refreshes catalog',
      (tester) async {
        final reader = AccountReader();
        final writer = AccountWriter(reader);
        final results = <AccountMutationResult>[];
        await mount(
          tester,
          accounts(
            reader,
            writer,
            ActivitySessionLease(),
            onChanged: results.add,
          ),
        );
        if (operation == 'create') {
          await tapKey(tester, 'account-create');
          await tester.enterText(
            find.byKey(const ValueKey('account-editor-name')),
            'Savings',
          );
          await tapKey(tester, 'account-editor-review');
        } else {
          await openDetail(tester);
          await tapKey(
            tester,
            operation == 'delete'
                ? 'account-detail-delete'
                : 'account-detail-edit',
          );
          if (operation == 'update') {
            await tester.enterText(
              find.byKey(const ValueKey('account-editor-name')),
              'Renamed',
            );
            await tapKey(tester, 'account-editor-review');
          }
        }
        await tapKey(tester, 'account-write-confirm');
        expect(writer.writes, 1);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(results.single.operation, operation);
        expect(reader.catalogCalls, 2);
        expect(find.byType(AccountEditorPage), findsNothing);
        expect(find.byType(AccountDetailPage), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('initially expired editor performs no option reads or writes', (
    tester,
  ) async {
    final reader = AccountReader();
    final writer = AccountWriter(reader);
    final lease = ActivitySessionLease()..invalidate();
    await mount(
      tester,
      AccountEditorPage(
        serverUrl: server,
        jwt: 'jwt',
        sessionLease: lease,
        service: management(reader, writer),
        client: reader,
      ),
    );
    expect(reader.optionCalls, 0);
    expect(writer.writes, 0);
    expect(
      find.text('Session expired. Return to the connection screen.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('account form and review fit narrow screen with larger text', (
    tester,
  ) async {
    final reader = AccountReader()
      ..data['platformId'] = platformId
      ..data['platform'] = {
        'name': 'A very long existing broker platform name',
      };
    reader.pendingOptions = Completer<AccountEditorOptions>()
      ..complete(
        const AccountEditorOptions(
          ['EUR', 'USD'],
          [
            AccountPlatform(
              platformId,
              'A very long existing broker platform name',
            ),
          ],
        ),
      );
    final writer = AccountWriter(reader);
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: AccountEditorPage(
          serverUrl: server,
          jwt: 'jwt',
          sessionLease: ActivitySessionLease(),
          service: management(reader, writer),
          client: reader,
          original: original(reader),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final review = find.byKey(const ValueKey('account-editor-review'));
    await tester.scrollUntilVisible(
      review,
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.byType(AccountReviewPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(writer.writes, 0);
  });
  testWidgets(
    'new lease with same JWT discards a pending old-session catalog',
    (tester) async {
      final reader = AccountReader();
      final writer = AccountWriter(reader);
      final pending = Completer<PortfolioAccountsCatalog>();
      reader.pendingCatalog = pending;
      final old = PortfolioAccount.fromJson({
        ...reader.data,
        'name': 'Previous session',
      });
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,
          home: accounts(reader, writer, ActivitySessionLease()),
        ),
      );
      await tester.pump();
      expect(reader.catalogCalls, 1);
      reader.pendingCatalog = null;
      reader.data['name'] = 'Current account';
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,
          home: accounts(reader, writer, ActivitySessionLease()),
        ),
      );
      await tester.pump();
      expect(reader.catalogCalls, 2);
      await tester.pumpAndSettle();
      expect(find.text('Current account'), findsOneWidget);
      pending.complete(PortfolioAccountsCatalog([old]));
      await tester.pumpAndSettle();
      expect(find.text('Previous session'), findsNothing);
      expect(find.text('Current account'), findsOneWidget);
      expect(writer.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'EDIT preserves derived currency GBp without scaling the balance',
    (tester) async {
      final reader = AccountReader()
        ..data['currency'] = 'GBp'
        ..data['balance'] = 100.25;
      final writer = AccountWriter(reader);
      await mount(tester, accounts(reader, writer, ActivitySessionLease()));
      await openDetail(tester);
      await tapKey(tester, 'account-detail-edit');
      await tapKey(tester, 'account-editor-review');
      expect(find.text('GBp'), findsOneWidget);
      expect(find.text('Unchanged'), findsOneWidget);
      await tapKey(tester, 'account-write-confirm');
      expect(writer.payload!['currency'], 'GBp');
      expect(writer.payload!.containsKey('balance'), isFalse);
      expect(reader.data['balance'], 100.25);
      expect(tester.takeException(), isNull);
    },
  );
}
