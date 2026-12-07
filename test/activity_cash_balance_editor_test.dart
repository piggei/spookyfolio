import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/portfolio_client.dart';

const _account = PortfolioAccount(
  id: '11111111-2222-3333-4444-555555555555',
  name: 'Brokerage',
  currency: 'EUR',
);

Future<void> openEditor(
  WidgetTester tester, {
  List<PortfolioAccount> accounts = const [],
  String? initialAccountId,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityEditorPage(
        serverUrl: 'https://ghostfol.io',
        jwt: 'test',
        accounts: accounts,
        initialAccountId: initialAccountId,
        baseCurrency: 'EUR',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

CheckboxListTile balanceCheckbox(WidgetTester tester) =>
    tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('activity-update-cash-balance')),
    );

Future<void> selectFee(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('activity-type-BUY')));
  await tester.pumpAndSettle();

  await tester.tap(find.text('FEE').last);
  await tester.pumpAndSettle();
}

Future<void> selectActivityType(WidgetTester tester, String type) async {
  final scrollable = find.byType(Scrollable).first;
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pumpAndSettle();

  final dropdown = find.byType(DropdownButtonFormField<String>).first;

  expect(dropdown, findsOneWidget);

  await tester.tap(dropdown);
  await tester.pumpAndSettle();

  await tester.tap(find.text(type).last);
  await tester.pumpAndSettle();
}

Future<void> ensureBalanceVisible(WidgetTester tester) async {
  final checkbox = find.byKey(const ValueKey('activity-update-cash-balance'));
  await tester.ensureVisible(checkbox);
  await tester.pumpAndSettle();
}

Future<void> selectBrokerage(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('activity-account-null')));
  await tester.pumpAndSettle();

  await tester.tap(find.text('Brokerage · EUR').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'BUY today with an account enables cash balance update by default off',
    (tester) async {
      await openEditor(
        tester,
        accounts: [_account],
        initialAccountId: _account.id,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('activity-update-cash-balance')),
      );
      await tester.pumpAndSettle();

      expect(balanceCheckbox(tester).onChanged, isNotNull);
      expect(balanceCheckbox(tester).value, isFalse);
    },
  );

  testWidgets('historical date disables and clears cash balance update', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openEditor(
      tester,
      accounts: [_account],
      initialAccountId: _account.id,
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey('activity-update-cash-balance')),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('activity-update-cash-balance')),
    );
    await tester.pump();

    expect(balanceCheckbox(tester).value, isTrue);

    const date = '2000-01-01';

    final dateField = find.byKey(const ValueKey('activity-date'));

    expect(dateField, findsOneWidget);

    await tester.enterText(dateField, date);
    await tester.pumpAndSettle();

    expect(balanceCheckbox(tester).onChanged, isNull);
    expect(balanceCheckbox(tester).value, isFalse);
  });

  testWidgets('FEE requires an account to enable cash balance update', (
    tester,
  ) async {
    await openEditor(tester, accounts: [_account]);
    await selectFee(tester);

    expect(balanceCheckbox(tester).onChanged, isNull);
    expect(balanceCheckbox(tester).value, isFalse);

    await tester.tap(find.byKey(const ValueKey('activity-account-null')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Brokerage · EUR').last);
    await tester.pumpAndSettle();

    expect(balanceCheckbox(tester).onChanged, isNotNull);
    expect(balanceCheckbox(tester).value, isFalse);
  });

  testWidgets('SELL and DIVIDEND allow cash balance update', (tester) async {
    await openEditor(
      tester,
      accounts: [_account],
      initialAccountId: _account.id,
    );

    for (final type in ['SELL', 'DIVIDEND']) {
      await selectActivityType(tester, type);
      await ensureBalanceVisible(tester);

      expect(
        balanceCheckbox(tester).onChanged,
        isNotNull,
        reason: '$type should allow cash balance update',
      );
      expect(balanceCheckbox(tester).value, isFalse);
    }
  });

  testWidgets('INTEREST requires an account to enable cash balance update', (
    tester,
  ) async {
    await openEditor(tester, accounts: [_account]);

    await selectActivityType(tester, 'INTEREST');
    await ensureBalanceVisible(tester);

    expect(balanceCheckbox(tester).onChanged, isNull);
    expect(balanceCheckbox(tester).value, isFalse);

    await selectBrokerage(tester);

    expect(balanceCheckbox(tester).onChanged, isNotNull);
    expect(balanceCheckbox(tester).value, isFalse);
  });

  testWidgets('changing activity type resets cash balance selection', (
    tester,
  ) async {
    await openEditor(
      tester,
      accounts: [_account],
      initialAccountId: _account.id,
    );

    await ensureBalanceVisible(tester);

    await tester.tap(
      find.byKey(const ValueKey('activity-update-cash-balance')),
    );
    await tester.pump();

    expect(balanceCheckbox(tester).value, isTrue);

    await selectActivityType(tester, 'FEE');
    await ensureBalanceVisible(tester);

    expect(balanceCheckbox(tester).onChanged, isNotNull);
    expect(balanceCheckbox(tester).value, isFalse);
  });
}
