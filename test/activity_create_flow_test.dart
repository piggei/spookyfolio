import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_create_review_page.dart';
import 'package:spookyfolio/activity_write_models.dart';

const _account = '11111111-2222-3333-4444-555555555555';

ActivityWriteRequest _request(String amount) => ActivityWriteRequest(
  type: 'FEE',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'Stamp duty',
  dataSource: 'MANUAL',
  quantity: '0',
  unitPrice: '0',
  fee: amount,
  accountId: _account,
);

void main() {
  testWidgets('Flow displays validated draft without saving', (tester) async {
    final request = _request('2.50');

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateFlow(request: request, accountName: 'Cash'),
      ),
    );

    await tester.pumpAndSettle();

    final review = tester.widget<ActivityCreateReviewPage>(
      find.byType(ActivityCreateReviewPage),
    );

    expect(review.payload['type'], 'FEE');
    expect(review.payload['fee'], 2.5);
    expect(review.payload['currency'], 'EUR');
    expect(review.payload['accountId'], _account);
    expect(review.accountName, 'Cash');

    expect(find.text('Save activity'), findsNothing);
    expect(request.toCreateJson()['fee'], 2.5);
  });

  testWidgets('each Flow owns its own validated payload', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: ActivityCreateFlow(request: _request('2.50')),
      ),
    );

    await tester.pumpAndSettle();

    final first = tester.widget<ActivityCreateReviewPage>(
      find.byType(ActivityCreateReviewPage),
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: ActivityCreateFlow(request: _request('3.75')),
      ),
    );

    await tester.pumpAndSettle();

    final second = tester.widget<ActivityCreateReviewPage>(
      find.byType(ActivityCreateReviewPage),
    );

    expect(first.payload['fee'], 2.5);
    expect(second.payload['fee'], 3.75);
    expect(identical(first.payload, second.payload), isFalse);
  });

  testWidgets('Flow retains invalidated original session lease', (
    tester,
  ) async {
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateFlow(
          request: _request('2.50'),
          sessionLease: oldLease,
        ),
      ),
    );
    await tester.pumpAndSettle();

    oldLease.invalidate();

    final flow = tester.widget<ActivityCreateFlow>(
      find.byType(ActivityCreateFlow),
    );

    expect(identical(flow.sessionLease, oldLease), isTrue);
    expect(flow.sessionLease!.isValid, isFalse);
    expect(newLease.isValid, isTrue);
    expect(find.text('Save activity'), findsNothing);
  });
}
