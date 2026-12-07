import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_review_page.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

void main() {
  testWidgets('review back preserves editor and revalidation updates amount', (
    tester,
  ) async {
    final drafts = <ActivityWriteRequest>[];

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityEditorPage(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          baseCurrency: 'EUR',
          accounts: const [
            PortfolioAccount(
              id: '11111111-2222-3333-4444-555555555555',
              name: 'Cash',
              currency: 'EUR',
            ),
          ],
          onDraftReady: drafts.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Select the manual FEE activity type.
    await tester.tap(find.text('BUY').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FEE').last);
    await tester.pumpAndSettle();

    // Select the EUR account.
    await tester.tap(find.byKey(const ValueKey('activity-account-null')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash · EUR').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Stamp duty',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '2.50',
    );

    Future<void> validate() async {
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

      expect(find.byType(ActivityCreateReviewPage), findsOneWidget);
    }

    Future<void> expectAmount(String amount) async {
      final review = tester.widget<ActivityCreateReviewPage>(
        find.byType(ActivityCreateReviewPage),
      );

      expect(review.payload['fee'], num.parse(amount));
      expect(review.payload['currency'], 'EUR');
      expect(review.payload['symbol'], 'Stamp duty');
      expect(
        review.payload['accountId'],
        '11111111-2222-3333-4444-555555555555',
      );
      expect(review.payload['updateAccountBalance'], isNot(true));
    }

    // First validation.
    await validate();
    await expectAmount('2.50');

    expect(drafts.length, 1);
    expect(drafts.single.toCreateJson()['fee'], 2.5);

    // Return to the same editor without losing the form state.
    await tester.scrollUntilVisible(
      find.text('Back to editor'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ActivityCreateReviewPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.tap(find.text('Back to editor'));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityCreateReviewPage), findsNothing);
    expect(find.byType(ActivityEditorPage), findsOneWidget);

    final description = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, 'Description'),
    );

    expect(description.controller!.text, 'Stamp duty');

    // Modify only the amount.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '3.75',
    );

    // Second validation must produce a new payload.
    await validate();
    await expectAmount('3.75');

    expect(drafts.length, 2);
    expect(drafts.first.toCreateJson()['fee'], 2.5);
    expect(drafts.last.toCreateJson()['fee'], 3.75);

    expect(identical(drafts.first, drafts.last), isFalse);

    final review = tester.widget<ActivityCreateReviewPage>(
      find.byType(ActivityCreateReviewPage),
    );

    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);

    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsNothing,
    );

    expect(review.payload['fee'], 3.75);

    expect(tester.takeException(), isNull);
  });
}
