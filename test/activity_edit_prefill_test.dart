import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

void main() {
  const activity = EditableActivity(
    id: '11111111-1111-4111-8111-111111111111',
    type: 'BUY',
    date: '2026-11-28',
    currency: 'EUR',
    symbol: 'VWCE.MI',
    dataSource: 'YAHOO',
    assetCurrency: 'EUR',
    assetName: 'Vanguard FTSE All-World',
    quantity: 3,
    unitPrice: 99.123456,
    fee: 1.25,
    tax: 0.75,
    comment: 'Original purchase',
  );

  for (final (quantity, expected) in <(double, String)>[
    (3.125, '3.125'),
    (0.000001, '0.000001'),
    (99.123456, '99.123456'),
  ]) {
    testWidgets('EDIT preserves fractional quantity $expected', (tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,

          home: ActivityEditorPage(
            serverUrl: 'https://example.test',
            jwt: 'test-token',
            accounts: const <PortfolioAccount>[],
            initialActivity: EditableActivity(
              id: activity.id,
              type: activity.type,
              date: activity.date,
              currency: activity.currency,
              symbol: activity.symbol,
              dataSource: activity.dataSource,
              assetCurrency: activity.assetCurrency,
              assetName: activity.assetName,
              quantity: quantity,
              unitPrice: activity.unitPrice,
              fee: activity.fee,
              tax: activity.tax,
              comment: activity.comment,
            ),
            isGhostfolioNg: true,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final quantityField = find.ancestor(
        of: find.text('Quantity'),
        matching: find.byType(TextFormField),
      );

      expect(quantityField, findsOneWidget);
      expect(
        tester.widget<TextFormField>(quantityField).controller?.text,
        expected,
      );
    });
  }

  testWidgets('EDIT preloads original values without enabling mutation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityEditorPage(
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          accounts: const <PortfolioAccount>[],
          initialActivity: activity,
          isGhostfolioNg: true,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Edit activity'), findsOneWidget);
    expect(find.text('Vanguard FTSE All-World · VWCE.MI'), findsOneWidget);

    final fields = tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .toList();

    final values = fields.map((field) => field.controller?.text).toList();

    expect(values, contains('2026-11-28'));
    expect(values, contains('3'));
    expect(values, contains('99.123456'));
    expect(values, contains('1.25'));
    expect(values, contains('Original purchase'));

    await tester.scrollUntilVisible(
      find.text('Tax (optional)'),
      150,
      scrollable: find.byType(Scrollable).first,
    );

    final taxField = find.ancestor(
      of: find.text('Tax (optional)'),
      matching: find.byType(TextFormField),
    );

    expect(taxField, findsOneWidget);
    expect(tester.widget<TextFormField>(taxField).controller?.text, '0.75');

    final review = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review changes'),
    );

    expect(review.onPressed, isNotNull);
    expect(find.text('Save changes'), findsNothing);
    expect(find.text('Review activity'), findsNothing);
  });
}
