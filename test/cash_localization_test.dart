import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/cash_l10n.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/cash_review_models.dart';
import 'package:spookyfolio/cash_review_page.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';

import 'cash_contract_test.dart' as contract;
import 'cash_ui_test.dart' as cash;

Future<void> mountLocalizedCash(
  WidgetTester tester,
  ValueNotifier<Locale> locale,
  Widget home,
) async {
  tester.view.physicalSize = const Size(800, 1700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ValueListenableBuilder<Locale>(
      valueListenable: locale,
      child: home,
      builder: (context, value, child) => MaterialApp(
        locale: value,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

CashReviewPage review(cash.Backend backend, {String amount = '-10'}) {
  final command = cashEventCommand(CashSnapshot(backend.data), {
    'type': 'MOVEMENT',
    'amount': amount,
    'fee': '0',
    'date': '2026-01-02',
    'comment': 'None',
  });
  return CashReviewPage(
    command: command,
    rows: {
      CashReviewField.operation: 'WITHDRAWAL',
      CashReviewField.account: 'My EUR account',
      CashReviewField.currency: 'EUR',
      CashReviewField.amount: amount,
      CashReviewField.classification: null,
      CashReviewField.notes: 'None',
    },
    serverUrl: 'https://example.test',
    jwt: 'jwt',
    lease: ActivitySessionLease(),
    service: backend.service,
    isContextValid: () => true,
  );
}

AppLocalizations reviewMessages(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(CashReviewPage)))!;

void main() {
  testWidgets(
    'Cash ledger changes language without reloading or changing data',
    (tester) async {
      final backend = cash.Backend();
      backend.data = contract.snapshotJson(
        events: [
          {
            'id': contract.eventId,
            'type': 'MOVEMENT',
            'date': '2026-01-02',
            'sequence': 1,
            'amount': '-10',
            'fee': '0',
            'economicClassification': 'EXTERNAL_CAPITAL',
            'comment': 'None',
          },
        ],
      );
      final before = jsonEncode(backend.data);
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      await mountLocalizedCash(
        tester,
        locale,
        Scaffold(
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
      );
      final reads = backend.calls.length;
      expect(find.text('Withdrawal'), findsOneWidget);
      locale.value = const Locale('it');
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(tester.element(find.byType(CashPage)))!;
      expect(find.text(l10n.cashWithdrawal), findsOneWidget);
      expect(find.text(l10n.cashExternalCapital), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      expect(backend.calls, hasLength(reads));
      expect(backend.writes, isEmpty);
      expect(jsonEncode(backend.data), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cash editor preserves input and relocalizes a visible validation',
    (tester) async {
      final backend = cash.Backend();
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      await mountLocalizedCash(tester, locale, cash.editor(backend));
      await tester.enterText(find.byKey(const ValueKey('cash-amount')), 'bad');
      await tester.enterText(find.byKey(const ValueKey('cash-notes')), 'None');
      await cash.tap(tester, 'cash-editor-review');
      final first = AppLocalizations.of(
        tester.element(find.byType(CashEditorPage)),
      )!;
      expect(find.text(first.cashValidationDecimal), findsOneWidget);
      final reads = backend.calls.length;
      locale.value = const Locale('de');
      await tester.pumpAndSettle();
      final changed = AppLocalizations.of(
        tester.element(find.byType(CashEditorPage)),
      )!;
      expect(find.text(changed.cashValidationDecimal), findsOneWidget);
      expect(find.text(first.cashValidationDecimal), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cash-amount')))
            .controller!
            .text,
        'bad',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cash-notes')))
            .controller!
            .text,
        'None',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const ValueKey('cash-operation')),
            )
            .initialValue,
        'DEPOSIT',
      );
      expect(backend.calls, hasLength(reads));
      expect(backend.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cash review uses semantic rows and preserves a user note named None',
    (tester) async {
      final backend = cash.Backend();
      final page = review(backend, amount: '-1234.50000000000000001');
      final before = jsonEncode(page.command.payload);
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      await mountLocalizedCash(tester, locale, page);
      locale.value = const Locale('it');
      await tester.pumpAndSettle();
      final l10n = reviewMessages(tester);
      expect(find.text(l10n.cashWithdrawal), findsOneWidget);
      expect(find.text(l10n.cashUnclassified), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      expect(find.text('My EUR account'), findsOneWidget);
      expect(find.text('EUR'), findsOneWidget);
      expect(find.text('-1.234,50 EUR'), findsOneWidget);
      expect(jsonEncode(page.command.payload), before);
      expect(backend.calls, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cash negative confirmation survives language changes and stays single-use while pending',
    (tester) async {
      final backend = cash.Backend()..negative = true;
      final page = review(backend);
      final before = jsonEncode(page.command.payload);
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      await mountLocalizedCash(tester, locale, page);
      await cash.tap(tester, 'cash-review-save');
      expect(backend.writes, hasLength(1));
      final calls = backend.calls.length;
      locale.value = const Locale('it');
      await tester.pumpAndSettle();
      expect(
        find.text(reviewMessages(tester).cashConfirmNegative),
        findsOneWidget,
      );
      expect(backend.calls, hasLength(calls));
      backend.pending = Completer<http.Response>();
      await tester.tap(
        find.byKey(const ValueKey('cash-review-confirm-negative')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(backend.writes, hasLength(2));
      final pendingCalls = backend.calls.length;
      locale.value = const Locale('ja');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.widget<PopScope<bool>>(find.byType(PopScope<bool>)).canPop,
        isFalse,
      );
      expect(find.byKey(const ValueKey('cash-review-save')), findsNothing);
      expect(
        find.byKey(const ValueKey('cash-review-confirm-negative')),
        findsNothing,
      );
      expect(backend.calls, hasLength(pendingCalls));
      expect(
        jsonDecode(backend.writes.last.body)['confirmNegativeBalance'],
        isTrue,
      );
      expect(jsonEncode(page.command.payload), before);
      backend.pending!.complete(cash.reply({...backend.data, 'revision': 4}));
      await tester.pumpAndSettle();
      expect(find.text(reviewMessages(tester).cashCompleted), findsOneWidget);
      expect(backend.writes, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cash uncertain outcome changes language without offering another write',
    (tester) async {
      final backend = cash.Backend()..uncertain = true;
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      await mountLocalizedCash(tester, locale, review(backend));
      await cash.tap(tester, 'cash-review-save');
      final calls = backend.calls.length;
      locale.value = const Locale('uk');
      await tester.pumpAndSettle();
      expect(
        find.text(reviewMessages(tester).cashResultUncertain),
        findsOneWidget,
      );
      expect(
        find.text(reviewMessages(tester).cashReturnRefresh),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('cash-review-save')), findsNothing);
      expect(
        find.byKey(const ValueKey('cash-review-confirm-negative')),
        findsNothing,
      );
      expect(backend.calls, hasLength(calls));
      expect(backend.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  test('Cash presentation never relies on server prose and preserves uncertainty in every locale', () async {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);
      const message = 'Private backend detail that must not become UI text';
      final denied = localizedCashFailure(
        l10n,
        const CashFailure(message, status: 403),
      );
      final uncertain = localizedCashFailure(
        l10n,
        const CashFailure(message, uncertain: true),
      );
      expect(denied, l10n.portfolioAccessDenied);
      expect(uncertain, l10n.cashResultUncertain);
      expect(denied, isNot(contains(message)));
      expect(uncertain, isNot(contains(message)));
    }
  });
}
