import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_review_page.dart';

void main() {
  testWidgets('status panel is below review content and above actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateReviewPage(
          payload: const {
            'type': 'BUY',
            'symbol': 'VWCE.MI',
            'currency': 'EUR',
            'quantity': 3,
            'unitPrice': 99,
          },
          statusContent: const Text(
            'Ready to save',
            key: ValueKey('test-review-status'),
          ),
          bottomActions: const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Save activity', key: ValueKey('test-review-save')),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final content = find.byKey(const ValueKey('activity-review-card'));
    final status = find.byKey(const ValueKey('test-review-status'));
    final save = find.byKey(const ValueKey('test-review-save'));

    await tester.scrollUntilVisible(save, 200);
    await tester.pumpAndSettle();
    expect(content, findsOneWidget);
    expect(status, findsOneWidget);
    expect(save, findsOneWidget);

    expect(
      tester.getBottomLeft(content).dy,
      lessThanOrEqualTo(tester.getTopLeft(status).dy),
    );
    expect(
      tester.getBottomLeft(status).dy,
      lessThan(tester.getTopLeft(save).dy),
    );
  });

  testWidgets('review displays validated financial payload without saving', (
    tester,
  ) async {
    final payload = <String, dynamic>{
      'type': 'BUY',
      'date': '2026-11-28',
      'symbol': 'VWCE.MI',
      'dataSource': 'YAHOO',
      'currency': 'EUR',
      'quantity': 3,
      'unitPrice': 99,
      'fee': 1.50,
      'tax': 0.75,
      'accountId': 'account-1',
      'comment': 'Portfolio purchase',
    };

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateReviewPage(
          payload: payload,
          accountName: 'Brokerage',
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Review activity'), findsOneWidget);
    expect(find.text('VWCE.MI'), findsNWidgets(2));
    expect(find.text('297.00 EUR'), findsOneWidget);
    expect(find.text('99.00 EUR'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('0.75 EUR'),
      150,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('0.75 EUR'), findsOneWidget);
    expect(find.text('Brokerage'), findsOneWidget);
    expect(find.text('account-1'), findsNothing);
    expect(find.text('YAHOO'), findsNothing);
    expect(find.text('Data source'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('No'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No'), findsOneWidget);
    expect(find.text('Save activity'), findsNothing);
    expect(
      find.byKey(const ValueKey('activity-review-read-only')),
      findsNothing,
    );
    expect(
      find.text('Preview only. No activity has been saved.'),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('activity-review-headline')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('activity-review-primary-amount')),
      findsOneWidget,
    );
    expect(find.text('Update Cash Balance'), findsOneWidget);

    // The review must retain its own copy of the validated payload.
    payload['unitPrice'] = 999;
    await tester.pump();

    expect(find.text('297.00 EUR'), findsOneWidget);
    expect(find.text('999.00 EUR'), findsNothing);
  });

  testWidgets('FEE review displays description and amount', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateReviewPage(
          payload: {
            'type': 'FEE',
            'date': '2026-11-30',
            'symbol': 'Custody fee',
            'currency': 'EUR',
            'quantity': 0,
            'unitPrice': 0,
            'fee': 12.50,
            'updateAccountBalance': true,
          },
          accountName: 'Brokerage',
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Custody fee'), findsNWidgets(2));
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('12.50 EUR'), findsNWidgets(3));
    expect(find.text('Total cost'), findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('activity-review-primary-amount')),
          )
          .data,
      '12.50 EUR',
    );
    expect(find.text('Quantity'), findsNothing);
    expect(find.text('Unit price'), findsNothing);
    expect(find.text('Update Cash Balance'), findsOneWidget);
    expect(find.text('Yes'), findsOneWidget);
  });

  testWidgets('INTEREST review displays description and amount', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateReviewPage(
          payload: {
            'type': 'INTEREST',
            'date': '2026-11-30',
            'symbol': 'Cash interest',
            'currency': 'EUR',
            'quantity': 0,
            'unitPrice': 4.25,
            'fee': 0,
            'updateAccountBalance': false,
          },
          accountName: 'Brokerage',
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Cash interest'), findsNWidgets(2));
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Quantity'), findsOneWidget);
    expect(find.text('Unit price'), findsOneWidget);
    expect(find.text('Net interest'), findsOneWidget);
    expect(find.text('4.25 EUR'), findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('activity-review-primary-amount')),
          )
          .data,
      '0.00 EUR',
    );
    expect(find.text('Update Cash Balance'), findsOneWidget);
    expect(find.text('No'), findsOneWidget);
  });

  testWidgets('DIVIDEND review identifies gross dividend per unit', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateReviewPage(
          payload: {
            'type': 'DIVIDEND',
            'date': '2026-11-30',
            'symbol': 'VWCE.MI',
            'currency': 'EUR',
            'quantity': 10,
            'unitPrice': 0.25,
            'fee': 0,
            'updateAccountBalance': true,
          },
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Gross dividend per unit'), findsOneWidget);
    expect(find.text('Unit price'), findsNothing);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('activity-review-primary-amount')),
          )
          .data,
      '2.50 EUR',
    );
    expect(find.text('Net dividend'), findsOneWidget);
    expect(find.text('2.50 EUR'), findsNWidgets(2));
    expect(find.text('0.25 EUR'), findsOneWidget);
  });
  testWidgets(
    'INTEREST with fractional quantity separates raw unit price gross and net',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,

          home: ActivityCreateReviewPage(
            payload: const {
              'type': 'INTEREST',
              'symbol': 'Interest',
              'currency': 'GBp',
              'quantity': 3,
              'unitPrice': 2.5,
              'fee': 1,
              'tax': 0.5,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('activity-review-primary-amount')),
            )
            .data,
        '7.50 GBp',
      );
      expect(find.text('2.50 GBp'), findsOneWidget);
      expect(find.text('6.00 GBp'), findsOneWidget);
      expect(find.text('Net interest'), findsOneWidget);
      expect(find.text('Fee'), findsOneWidget);
      expect(find.text('1.00 GBp'), findsOneWidget);
    },
  );
  testWidgets(
    'FEE with original nonzero gross exposes preserved quantity price and charges',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,

          home: ActivityCreateReviewPage(
            payload: const {
              'type': 'FEE',
              'symbol': 'Original fee',
              'currency': 'GBp',
              'quantity': 3,
              'unitPrice': 2.5,
              'fee': 1,
              'tax': 0.5,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quantity'), findsOneWidget);
      expect(find.text('Unit price'), findsOneWidget);
      expect(find.text('Gross value'), findsOneWidget);
      expect(find.text('7.50 GBp'), findsOneWidget);
      expect(find.text('2.50 GBp'), findsOneWidget);
      expect(find.text('Total cost'), findsOneWidget);
      expect(find.text('9.00 GBp'), findsOneWidget);
      expect(find.text('Amount'), findsOneWidget);
      expect(find.text('Tax'), findsOneWidget);
    },
  );
}
