import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_review_page.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const accountId = '11111111-2222-3333-4444-555555555555';

const accounts = [
  PortfolioAccount(id: accountId, name: 'Cash', currency: 'EUR'),
];

Widget editor({
  bool isNg = false,
  List<PortfolioAccount> availableAccounts = accounts,
  ValueChanged<ActivityWriteRequest>? onDraftReady,
}) {
  return MaterialApp(
    localizationsDelegates: appLocalizationDelegates,

    home: ActivityEditorPage(
      serverUrl: 'https://ghostfol.io',
      jwt: 'test',
      accounts: availableAccounts,
      baseCurrency: 'EUR',
      isGhostfolioNg: isNg,
      onDraftReady: onDraftReady,
    ),
  );
}

Future<void> selectType(WidgetTester tester, String type) async {
  final dropdown = find.byWidgetPredicate(
    (widget) =>
        widget is DropdownButtonFormField<String> &&
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith('activity-type-'),
  );

  expect(dropdown, findsOneWidget);

  await tester.tap(dropdown);
  await tester.pumpAndSettle();

  await tester.tap(find.text(type).last);
  await tester.pumpAndSettle();
}

Future<void> selectAccount(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('activity-account-null')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Cash · EUR').last);
  await tester.pumpAndSettle();
}

Future<void> validate(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('Review activity'),
    200,
    scrollable: find
        .descendant(
          of: find.byType(ActivityEditorPage),
          matching: find.byType(Scrollable),
        )
        .first,
  );

  await tester.tap(find.text('Review activity'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('manual FEE produces a validated draft without saving', (
    tester,
  ) async {
    final drafts = <ActivityWriteRequest>[];

    await tester.pumpWidget(editor(onDraftReady: drafts.add));
    await tester.pumpAndSettle();

    await selectType(tester, 'FEE');
    await selectAccount(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Stamp duty',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '2.50',
    );

    await validate(tester);

    expect(drafts.length, 1);

    final payload = drafts.single.toCreateJson();

    expect(payload['type'], 'FEE');
    expect(payload['symbol'], 'Stamp duty');
    expect(payload['currency'], 'EUR');
    expect(payload['fee'], 2.5);
    expect(payload['accountId'], accountId);

    expect(find.byType(ActivityCreateReviewPage), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
  });

  testWidgets('incomplete manual draft is rejected', (tester) async {
    var drafts = 0;

    await tester.pumpWidget(editor(onDraftReady: (_) => drafts++));
    await tester.pumpAndSettle();

    await selectType(tester, 'FEE');

    await validate(tester);

    expect(drafts, 0);
    expect(find.byType(ActivityCreateReviewPage), findsNothing);
    expect(find.text('Required'), findsWidgets);
  });

  testWidgets('manual types hide technical financial fields', (tester) async {
    await tester.pumpWidget(editor());
    await tester.pumpAndSettle();

    await selectType(tester, 'FEE');

    expect(find.widgetWithText(TextFormField, 'Description'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Amount'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Quantity'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Unit price'), findsNothing);

    await selectType(tester, 'INTEREST');

    expect(find.widgetWithText(TextFormField, 'Amount'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Quantity'), findsNothing);
  });

  testWidgets('manual currency follows selected account', (tester) async {
    await tester.pumpWidget(editor());
    await tester.pumpAndSettle();

    await selectType(tester, 'FEE');

    expect(find.text('Currency: EUR'), findsOneWidget);

    await selectAccount(tester);

    expect(find.text('Currency: EUR'), findsOneWidget);
  });

  for (final isNg in [false, true]) {
    testWidgets('Tax field visibility follows backend edition: $isNg', (
      tester,
    ) async {
      await tester.pumpWidget(editor(isNg: isNg));
      await tester.pumpAndSettle();

      await selectType(tester, 'FEE');

      expect(
        find.widgetWithText(TextFormField, 'Tax (optional)'),
        isNg ? findsOneWidget : findsNothing,
      );
    });
  }
}
