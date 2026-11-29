import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_review_page.dart';

void main() {
  testWidgets('review displays validated financial payload without saving', (
    tester,
  ) async {
    final payload = <String, dynamic>{
      'type': 'BUY',
      'date': '2026-11-28',
      'symbol': 'VWCE.MI',
      'dataSource': 'YAHOO',
      'currency': 'EUR',
      'quantity': 2,
      'unitPrice': 100.25,
      'fee': 1.50,
      'tax': 0.75,
      'accountId': 'account-1',
      'comment': 'Portfolio purchase',
    };

    await tester.pumpWidget(
      MaterialApp(
        home: ActivityCreateReviewPage(
          payload: payload,
          accountName: 'Brokerage',
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Review activity'), findsOneWidget);
    expect(find.text('VWCE.MI'), findsOneWidget);
    expect(find.text('100.25'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('0.75'),
      150,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('0.75'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Brokerage (account-1)'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Brokerage (account-1)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('No'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No'), findsOneWidget);
    expect(find.text('Save activity'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('activity-review-read-only')),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.byKey(const ValueKey('activity-review-read-only')),
      findsOneWidget,
    );

    // The review must retain its own copy of the validated payload.
    payload['unitPrice'] = 999;
    await tester.pump();

    expect(find.text('100.25'), findsOneWidget);
    expect(find.text('999'), findsNothing);
  });
}
