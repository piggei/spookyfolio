import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/holdings_page.dart';
import 'package:spookyfolio/holding_detail.dart';
import 'package:spookyfolio/portfolio_client.dart';

Widget host(Widget child) => MaterialApp(
  locale: const Locale('en', 'US'),
  supportedLocales: const [Locale('en', 'US')],
  localizationsDelegates: appLocalizationDelegates,
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'activity presentation shows unit price but hides personal amounts',
    (tester) async {
      final activity = PortfolioActivity(
        id: 'test',
        date: DateTime.utc(2026, 12, 2),
        type: 'BUY',
        name: 'World ETF',
        symbol: 'ETF',
        quantity: 123,
        unitPrice: 456,
        value: 56088,
        fee: 789,
        tax: 321,
        currency: 'EUR',
        comment: 'private sentinel note',
        accountName: 'Broker',
      );
      Widget card(bool presentation) => host(
        SingleChildScrollView(
          child: ActivityCard(activity: activity, presentation: presentation),
        ),
      );
      await tester.pumpWidget(card(false));
      await tester.pumpAndSettle();
      expect(find.textContaining('56,088.00 EUR'), findsWidgets);
      expect(find.textContaining('private sentinel note'), findsOneWidget);
      await tester.pumpWidget(card(true));
      await tester.pumpAndSettle();
      for (final sentinel in [
        '123',
        '56,088',
        '789',
        '321',
        'private sentinel note',
      ]) {
        expect(
          find.textContaining(sentinel, skipOffstage: false),
          findsNothing,
        );
      }
      expect(find.textContaining('456'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('activity-card-quantity')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('activity-card-gross')), findsNothing);
      expect(find.byKey(const ValueKey('activity-card-charges')), findsNothing);
      expect(
        find.byKey(const ValueKey('activity-card-economic')),
        findsNothing,
      );
      expect(find.text('World ETF'), findsOneWidget);
      expect(find.textContaining('Broker'), findsOneWidget);
      expect(activity.value, 56088);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('holding presentation opens only the masked detail', (
    tester,
  ) async {
    const holding = PortfolioHolding(
      symbol: 'VWCE.MI',
      name: 'World ETF',
      dataSource: 'YAHOO',
      value: 987654.32,
      allocation: .25,
    );
    Widget page(bool presentation) => host(
      HoldingsPage(
        holdings: const [holding],
        baseCurrency: 'EUR',
        serverUrl: 'https://example.test',
        jwt: 'test',
        presentation: presentation,
      ),
    );
    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    expect(find.text('987,654.32 EUR'), findsOneWidget);
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(find.text('987,654.32 EUR', skipOffstage: false), findsNothing);
    await tester.tap(find.byKey(const ValueKey('holding-VWCE.MI')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('presentation-holding-detail')),
      findsOneWidget,
    );
    expect(find.byType(HoldingDetailPage, skipOffstage: false), findsNothing);
    expect(find.text('987,654.32 EUR', skipOffstage: false), findsNothing);
    expect(find.text('••••••'), findsWidgets);
    expect(holding.value, 987654.32);
    expect(tester.takeException(), isNull);
  });
}
