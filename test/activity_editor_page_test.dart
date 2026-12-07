import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_review_page.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

void main() {
  testWidgets('manual draft without currency is rejected', (tester) async {
    final drafts = <ActivityWriteRequest>[];

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityEditorPage(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          accounts: const <PortfolioAccount>[],
          onDraftReady: drafts.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('BUY').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FEE').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Stamp duty',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '2.50',
    );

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

    expect(drafts, isEmpty);
    expect(find.byType(ActivityCreateReviewPage), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
