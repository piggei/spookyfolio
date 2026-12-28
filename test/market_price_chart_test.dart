import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/display_format.dart';
import 'package:spookyfolio/holding_detail_data.dart';
import 'package:spookyfolio/holding_price_chart.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';

final points = [
  HoldingPricePoint(
    date: DateTime.utc(2026, 12, 1),
    marketPrice: 100.25,
    averagePrice: 81,
  ),
  HoldingPricePoint(
    date: DateTime.utc(2026, 12, 10),
    marketPrice: 110.75,
    averagePrice: 82,
  ),
  HoldingPricePoint(
    date: DateTime.utc(2026, 12, 28),
    marketPrice: 125.5,
    averagePrice: 83,
  ),
];

Widget chartApp({
  bool marketOnly = true,
  String? currency,
  List<HoldingPricePoint>? observations,
}) => MaterialApp(
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: appLocalizationDelegates,
  home: Scaffold(
    body: SingleChildScrollView(
      child: HoldingPriceChart(
        points: observations ?? points,
        currency: currency,
        marketOnly: marketOnly,
      ),
    ),
  ),
);

void main() {
  testWidgets('market chart omits average cost legend', (tester) async {
    await tester.pumpWidget(chartApp());
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(HoldingPriceChart));
    final l10n = AppLocalizations.of(context)!;

    expect(find.text(l10n.holdingMarketPrice), findsOneWidget);
    expect(find.text(l10n.holdingAverageCost), findsNothing);
    expect(find.byKey(const ValueKey('market-price-plot')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('market selection preserves currencyless index values', (
    tester,
  ) async {
    await tester.pumpWidget(chartApp());
    await tester.pumpAndSettle();

    final chart = find.byKey(const ValueKey('market-price-plot'));
    final selected = find.byKey(const ValueKey('market-price-selected'));

    final rect = tester.getRect(chart);

    await tester.tapAt(Offset(rect.right - 13, rect.center.dy));
    await tester.pumpAndSettle();

    final format = DisplayFormat.of(tester.element(chart));
    final text = tester.widget<Text>(selected).data!;

    expect(
      text,
      '${format.date(points.last.date)}  ·  '
      '${format.price(125.5, null)}',
    );

    expect(text, isNot(contains('EUR')));
    expect(text, isNot(contains('USD')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('market selection retains explicit asset currency', (
    tester,
  ) async {
    await tester.pumpWidget(chartApp(currency: 'EUR'));
    await tester.pumpAndSettle();

    final chart = find.byKey(const ValueKey('market-price-plot'));

    final rect = tester.getRect(chart);

    await tester.tapAt(Offset(rect.left + 61, rect.center.dy));
    await tester.pumpAndSettle();

    final format = DisplayFormat.of(tester.element(chart));

    final selected = tester
        .widget<Text>(find.byKey(const ValueKey('market-price-selected')))
        .data!;

    expect(
      selected,
      '${format.date(points.first.date)}  ·  '
      '${format.price(100.25, 'EUR')}',
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('market chart supports horizontal observation selection', (
    tester,
  ) async {
    await tester.pumpWidget(chartApp());
    await tester.pumpAndSettle();

    final chart = find.byKey(const ValueKey('market-price-plot'));

    final rect = tester.getRect(chart);

    await tester.dragFrom(
      Offset(rect.left + 61, rect.center.dy),
      Offset(rect.width - 74, 0),
    );
    await tester.pumpAndSettle();

    final format = DisplayFormat.of(tester.element(chart));

    final selected = tester
        .widget<Text>(find.byKey(const ValueKey('market-price-selected')))
        .data!;

    expect(selected, endsWith(format.price(125.5, null)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('market chart ignores average-cost-only observations', (
    tester,
  ) async {
    await tester.pumpWidget(
      chartApp(
        observations: [
          HoldingPricePoint(date: DateTime.utc(2026, 12, 1), averagePrice: 80),
          HoldingPricePoint(date: DateTime.utc(2026, 12, 2), averagePrice: 81),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(HoldingPriceChart)),
    )!;

    expect(find.text(l10n.holdingPriceHistoryUnavailable), findsOneWidget);
    expect(find.byKey(const ValueKey('market-price-plot')), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('existing holding chart retains both series legends', (
    tester,
  ) async {
    await tester.pumpWidget(chartApp(marketOnly: false, currency: 'EUR'));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(HoldingPriceChart)),
    )!;

    expect(find.text(l10n.holdingMarketPrice), findsOneWidget);
    expect(find.text(l10n.holdingAverageCost), findsOneWidget);
    expect(find.byKey(const ValueKey('market-price-plot')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
