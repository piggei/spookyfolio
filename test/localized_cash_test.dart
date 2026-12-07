import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/cash_review_models.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_review_page.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/cash_page.dart';

import 'cash_ui_test.dart' as cash;
import 'cash_contract_test.dart' as contract;

void main() {
  for (final locale in [
    const Locale('it', 'IT'),
    const Locale('en', 'GB'),
    const Locale('en', 'US'),
    const Locale('de', 'DE'),
  ]) {
    testWidgets(
      '$locale Cash review formats separate currency and retains exact command',
      (tester) async {
        final backend = cash.Backend();
        final event = <String, dynamic>{
          'type': 'MOVEMENT',
          'amount': '1234.50000000000000001',
          'fee': '1.125',
          'date': '2026-12-02',
        };
        final command = cashEventCommand(CashSnapshot(backend.data), event);
        final before = jsonEncode(command.payload);
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: [locale],
            localizationsDelegates: appLocalizationDelegates,
            home: CashReviewPage(
              command: command,
              rows: const {
                CashReviewField.currency: 'EUR',
                CashReviewField.date: '2026-12-02',
                CashReviewField.amount: '1234.50000000000000001',
                CashReviewField.fee: '1.125',
              },
              serverUrl: 'https://example.test',
              jwt: 'jwt',
              lease: ActivitySessionLease(),
              service: backend.service,
              isContextValid: () => true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final comma =
            locale.languageCode == 'it' || locale.languageCode == 'de';
        expect(
          find.text(comma ? '1.234,50 EUR' : '1,234.50 EUR'),
          findsOneWidget,
        );
        expect(find.text(comma ? '1,125 EUR' : '1.125 EUR'), findsOneWidget);
        expect(
          find.text(
            locale.languageCode == 'de'
                ? '02.12.2026'
                : locale.countryCode == 'US'
                ? '12/2/2026'
                : '02/12/2026',
          ),
          findsOneWidget,
        );
        expect(jsonEncode(command.payload), before);
        expect(backend.writes, isEmpty);
      },
    );
  }

  for (final locale in [
    const Locale('it', 'IT'),
    const Locale('en', 'GB'),
    const Locale('en', 'US'),
    const Locale('de', 'DE'),
  ]) {
    for (final balance in ['-100', '0', '100']) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        testWidgets(
          '$locale Cash $balance $brightness presentation and no writes',
          (tester) async {
            final backend = cash.Backend();
            backend.data = {
              ...contract.snapshotJson(
                events: [
                  {
                    'id': contract.eventId,
                    'type': 'CHECKPOINT',
                    'balance': '50',
                    'date': '2026-12-02',
                    'sequence': 1,
                  },
                  {
                    'id': 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
                    'type': 'MOVEMENT',
                    'amount': '-100',
                    'fee': '0',
                    'date': '2026-12-02',
                    'sequence': 2,
                    'economicClassification': 'EXTERNAL_CAPITAL',
                  },
                ],
              ),
              'balances': [
                {'date': '2026-12-02', 'value': balance},
              ],
            };
            final before = jsonEncode(backend.data);
            await tester.pumpWidget(
              MaterialApp(
                locale: locale,
                supportedLocales: [locale],
                localizationsDelegates: appLocalizationDelegates,
                theme: ThemeData(
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: const Color(0xff8250df),
                    brightness: brightness,
                  ),
                ),
                home: Scaffold(
                  body: CashPage(
                    serverUrl: 'https://example.test',
                    jwt: 'jwt',
                    accountId: contract.account,
                    baseCurrency: 'EUR',
                    lease: ActivitySessionLease(),
                    profile: cash.profile(),
                    service: backend.service,
                    onChanged: () {},
                    isContextValid: () => true,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final comma =
                locale.languageCode == 'it' || locale.languageCode == 'de';
            final text = '$balance${comma ? ',' : '.'}00 EUR';
            final amount = find.text(text);
            final l10n = AppLocalizations.of(
              tester.element(find.byType(CashPage)),
            )!;
            expect(find.text(l10n.accountCashBalance), findsOneWidget);
            expect(
              tester.getRect(find.text(l10n.accountCashBalance)).bottom,
              lessThanOrEqualTo(tester.getRect(amount).top),
            );
            final colors = Theme.of(tester.element(amount)).colorScheme;
            expect(
              tester.widget<Text>(amount).style?.color,
              balance.startsWith('-') ? colors.error : colors.onSurface,
            );
            expect(
              find.text(
                l10n.cashAbsoluteBalanceValue('50${comma ? ',' : '.'}00 EUR'),
              ),
              findsOneWidget,
            );
            final eventAmount = find.text(
              l10n.cashValue('-100${comma ? ',' : '.'}00 EUR'),
            );
            expect(eventAmount, findsOneWidget);
            expect(
              tester.widget<Text>(eventAmount).style?.fontWeight,
              FontWeight.normal,
            );
            expect(
              tester
                  .widget<Text>(find.text(l10n.cashWithdrawal))
                  .style
                  ?.fontWeight,
              FontWeight.bold,
            );
            final date = locale.languageCode == 'de'
                ? '02.12.2026'
                : locale.countryCode == 'US'
                ? '12/2/2026'
                : '02/12/2026';
            expect(find.text(date), findsNWidgets(2));
            expect(find.textContaining('${l10n.cashFeeLabel}:'), findsNothing);
            expect(find.textContaining('#1'), findsNothing);
            expect(jsonEncode(backend.data), before);
            expect(backend.writes, isEmpty);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
