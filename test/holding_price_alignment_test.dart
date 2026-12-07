import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/app_localization_delegates.dart';

import 'support/holding_context_fixture.dart';

import 'package:spookyfolio/portfolio_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/holding_detail.dart';
import 'package:spookyfolio/holding_detail_data.dart';
import 'package:spookyfolio/aligned_price_rows.dart';

import 'holding_detail_refresh_test.dart' as fixture;
import 'support/ui_layout_checks.dart';

void main() {
  setUpAll(loadAuditFont);
  testWidgets(
    'missing currency preserves every displayed price digit and missing values',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: appLocalizationDelegates,

          home: Scaffold(
            body: AlignedPriceRows(
              prices: {'Market price': 12.345678, 'Minimum price': null},
              currency: '',
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('price-Market price-whole')),
            )
            .data,
        '12',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('price-Market price-fraction')),
            )
            .data,
        '3457',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('price-Minimum price-whole')),
            )
            .data,
        '—',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('price-Market price-currency')),
            )
            .data,
        '',
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final locale in [
    const Locale('it', 'IT'),
    const Locale('en', 'US'),
    const Locale('en', 'GB'),
  ]) {
    for (final width in [360.0, 412.0]) {
      testWidgets('$locale holding price decimal columns width=$width', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        try {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            RepaintBoundary(
              key: const ValueKey('audit-screen'),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: locale,
                supportedLocales: [locale],
                localizationsDelegates: appLocalizationDelegates,
                theme: ThemeData(fontFamily: 'Roboto'),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: HoldingDetailPage(
                  client: HoldingContextClient(),
                  financialProfile: const GhostfolioProfile(
                    id: 'test-user',
                    baseCurrency: 'EUR',
                  ),
                  holding: fixture.position,
                  baseCurrency: 'EUR',
                  serverUrl: 'https://example.test',
                  jwt: 'jwt',
                  loadDetail: () async => const HoldingDetailData(
                    assetCurrency: 'EUR',
                    marketPrice: 1.2,
                    averagePrice: 1234567.8901234,
                    marketPriceMin: 0.12,
                    marketPriceMax: 99999.999999,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byType(AlignedPriceRows));
          await tester.pumpAndSettle();
          final l10n = AppLocalizations.of(
            tester.element(find.byType(HoldingDetailPage)),
          )!;
          double? decimal, currency;
          for (final name in [
            l10n.holdingMarketPrice,
            l10n.holdingAveragePurchasePrice,
            l10n.holdingMinimumPrice,
            l10n.holdingMaximumPrice,
          ]) {
            final separator = find.byKey(ValueKey('price-$name-separator'));
            final code = find.byKey(ValueKey('price-$name-currency'));
            decimal ??= tester.getTopLeft(separator).dx;
            currency ??= tester.getTopLeft(code).dx;
            expect(tester.getTopLeft(separator).dx, closeTo(decimal, .1));
            expect(tester.getTopLeft(code).dx, closeTo(currency, .1));
            expect(
              tester.widget<Text>(separator).data,
              locale.languageCode == 'it' ? ',' : '.',
            );
            expect(
              tester
                  .widget<Text>(find.byKey(ValueKey('price-$name-whole')))
                  .style
                  ?.fontFeatures,
              isNotEmpty,
            );
          }
          expect(
            find.bySemanticsLabel(
              locale.languageCode == 'it'
                  ? '${l10n.holdingAveragePurchasePrice}: 1.234.567,8901 EUR'
                  : '${l10n.holdingAveragePurchasePrice}: 1,234,567.8901 EUR',
            ),
            findsOneWidget,
          );
          expect(find.text('8901'), findsOneWidget);
          expect(find.text('8901234'), findsNothing);
          expect(tester.takeException(), isNull);
          await captureAudit(
            tester,
            'holding-analysis-${locale.toString()}-${width.toInt()}',
          );
        } finally {
          semantics.dispose();
        }
      });
    }
  }
}
