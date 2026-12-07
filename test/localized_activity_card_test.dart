import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/localized_activity.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';

import 'support/ui_layout_checks.dart';

void main() {
  setUpAll(loadAuditFont);
  for (final locale in [
    const Locale('it', 'IT'),
    const Locale('en', 'GB'),
    const Locale('en', 'US'),
    const Locale('de', 'DE'),
  ]) {
    testWidgets(
      '$locale long asset wraps on Android viewport with enlarged text',
      (tester) async {
        tester.view.physicalSize = const Size(360, 900);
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
              home: Scaffold(
                body: ListView(
                  children: [
                    ActivityCard(
                      activity: PortfolioActivity(
                        id: 'id',
                        date: DateTime.utc(2026, 12, 2),
                        type: 'BUY',
                        name: 'WisdomTree Global Quality Dividend Growth UCITS ETF - USD Acc',
                        symbol: 'GGRA.MI',
                        currency: 'EUR',
                        quantity: 1,
                        unitPrice: 99,
                        value: 99,
                        fee: 2,
                        tax: 5,
                        comment: 'Long-term holding',
                        accountName: 'Test account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ActivityCard)),
        )!;
        final name = find.byKey(const ValueKey('activity-card-instrument'));
        expect(tester.getSize(name).height, greaterThan(30));
        final total = find.byKey(const ValueKey('activity-card-economic'));
        expect(
          tester.getRect(total).bottom,
          lessThan(
            tester
                .getRect(find.text(l10n.activityNoteValue('Long-term holding')))
                .top,
          ),
        );
        expect(tester.takeException(), isNull);
        await captureAudit(tester, 'localized-card-${locale.toString()}');
      },
    );
  }

  for (final locale in [
    const Locale('it', 'IT'),
    const Locale('en', 'GB'),
    const Locale('en', 'US'),
    const Locale('de', 'DE'),
  ]) {
    for (final type in ['BUY', 'SELL']) {
      for (final charges in [
        (2.0, 5.0),
        (0.0, 0.0),
        (2.0, 0.0),
        (0.0, 5.0),
        (-2.0, 0.0),
      ]) {
        testWidgets('$locale $type charges=$charges order and typography', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(360, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final activity = PortfolioActivity(
            id: 'technical-id',
            date: DateTime.utc(2026, 12, 2),
            type: type,
            name: 'World ETF',
            symbol: 'ETF',
            quantity: 1,
            unitPrice: 99,
            value: 99,
            currency: 'EUR',
            fee: charges.$1,
            tax: charges.$2,
            comment: charges.$1 == 0 ? null : 'Note',
            accountName: 'Account',
          );
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              supportedLocales: [locale],
              localizationsDelegates: appLocalizationDelegates,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ActivityCard(activity: activity),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final l10n = AppLocalizations.of(
            tester.element(find.byType(ActivityCard)),
          )!;
          final header = find.byKey(const ValueKey('activity-card-header'));
          final name = find.byKey(const ValueKey('activity-card-instrument'));
          final quantity = find.text(l10n.activityQuantityValue('1'));
          final gross = find.byKey(const ValueKey('activity-card-gross'));
          final total = find.byKey(const ValueKey('activity-card-economic'));
          final account = find.text(l10n.portfolioAccountLabel('Account'));
          for (final pair in [
            (header, name),
            (name, quantity),
            (quantity, gross),
            (gross, total),
            (total, account),
          ]) {
            expect(
              tester.getRect(pair.$1).bottom,
              lessThanOrEqualTo(tester.getRect(pair.$2).top),
            );
          }
          final texts = tester
              .widgetList<Text>(
                find.descendant(of: header, matching: find.byType(Text)),
              )
              .toList();
          expect(texts.first.style?.fontWeight, FontWeight.bold);
          expect(texts.last.style?.fontWeight, FontWeight.bold);
          expect(
            tester.getTopLeft(find.text(localizeActivityType(l10n, type))).dy,
            tester.getTopLeft(find.text(texts.first.data!)).dy,
          );
          expect(
            tester.widget<Text>(total).style?.fontWeight,
            FontWeight.normal,
          );
          expect(tester.widget<Text>(name).style?.fontWeight, FontWeight.bold);
          expect(
            find.textContaining(l10n.activityFeeValue('')),
            charges.$1 == 0 ? findsNothing : findsOneWidget,
          );
          expect(
            find.textContaining(l10n.activityTaxValue('')),
            charges.$2 == 0 ? findsNothing : findsOneWidget,
          );
          final row = find.byKey(const ValueKey('activity-card-charges'));
          if (charges == (0.0, 0.0)) {
            expect(row, findsNothing);
            expect(
              tester.getRect(total).top - tester.getRect(gross).bottom,
              closeTo(6, .1),
            );
          } else {
            expect(
              tester.getRect(row).top,
              greaterThan(tester.getRect(gross).bottom),
            );
            expect(
              tester.getRect(row).bottom,
              lessThan(tester.getRect(total).top),
            );
          }
          expect(
            find.text(l10n.activityNoteValue('Note')),
            charges.$1 == 0 ? findsNothing : findsOneWidget,
          );
          expect(find.textContaining('technical-id'), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
  testWidgets(
    'locale changes repaint existing card without changing its source',
    (tester) async {
      final activity = PortfolioActivity(
        id: 'id',
        date: DateTime.utc(2026, 12, 2),
        type: 'BUY',
        quantity: 0.000000123,
        unitPrice: 0.000000001,
        value: 1234.5,
        fee: 0,
        tax: 0,
        currency: 'EUR',
      );
      final locale = ValueNotifier(const Locale('en', 'US'));
      addTearDown(locale.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<Locale>(
          valueListenable: locale,
          builder: (context, value, child) => MaterialApp(
            locale: value,
            supportedLocales: const [Locale('en', 'US'), Locale('it', 'IT')],
            localizationsDelegates: appLocalizationDelegates,
            home: Scaffold(body: ActivityCard(activity: activity)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('12/2/2026'), findsOneWidget);
      expect(find.text('Activity value: 1,234.50 EUR'), findsOneWidget);
      locale.value = const Locale('it', 'IT');
      await tester.pumpAndSettle();
      final italian = AppLocalizations.of(
        tester.element(find.byType(ActivityCard)),
      )!;
      expect(find.text('02/12/2026'), findsOneWidget);
      expect(
        find.text(italian.activityGrossValueLabel('1.234,50 EUR')),
        findsOneWidget,
      );
      expect(
        find.text(italian.activityQuantityValue('0,000000123')),
        findsOneWidget,
      );
      expect(
        find.text(italian.activityUnitPriceValue('0,000000001 EUR')),
        findsOneWidget,
      );
      expect(activity.value, 1234.5);
      expect(activity.quantity, 0.000000123);
    },
  );
}
