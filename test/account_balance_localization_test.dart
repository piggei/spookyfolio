import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/account_editor_page.dart';
import 'package:spookyfolio/account_review_page.dart';
import 'package:spookyfolio/account_write_client.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/balance_editor_page.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_test_support.dart' as accounts;
import 'balance_test_support.dart' as balances;

Widget localized(Locale locale, Widget home) => MaterialApp(
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: appLocalizationDelegates,
  home: home,
);

void largeViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

class UnavailableCash extends CashService {
  int reads = 0;
  @override
  Future<CashSnapshot> load(String server, String jwt, String account) async {
    reads++;
    throw const CashFailure('Synthetic setup error');
  }
}

void main() {
  testWidgets(
    'account editor relocalizes cached field errors without reloading options',
    (tester) async {
      largeViewport(tester);
      final reader = accounts.AccountReader();
      final writer = accounts.AccountWriter(reader);
      final lease = ActivitySessionLease();
      final page = AccountEditorPage(
        serverUrl: accounts.server,
        jwt: 'jwt',
        sessionLease: lease,
        service: accounts.management(reader, writer),
        client: reader,
        baseCurrency: 'EUR',
      );
      await tester.pumpWidget(localized(const Locale('en'), page));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('account-editor-notes')),
        'None',
      );
      await tapKey(tester, 'account-editor-review');
      expect(find.text('Required'), findsOneWidget);
      final state = tester.state(find.byType(AccountEditorPage));
      await tester.pumpWidget(localized(const Locale('it'), page));
      await tester.pumpAndSettle();
      expect(find.text('Obbligatorio'), findsOneWidget);
      expect(find.text('Required'), findsNothing);
      expect(tester.state(find.byType(AccountEditorPage)), same(state));
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('account-editor-notes')),
            )
            .controller!
            .text,
        'None',
      );
      expect(reader.optionCalls, 1);
      expect(reader.profileCalls, 0);
      expect(writer.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'balance validation changes language while preserving exact input and preventing reads',
    (tester) async {
      largeViewport(tester);
      final backend = balances.Backend();
      final lease = ActivitySessionLease();
      final data = await backend.service.load(
        server: accounts.server,
        jwt: 'jwt',
        accountId: balances.id,
        isGhostfolioNg: false,
        isCurrent: () => true,
      );
      final page = BalanceEditorPage(
        server: accounts.server,
        jwt: 'jwt',
        lease: lease,
        service: backend.service,
        contextData: data,
        isCurrent: () => true,
        isGhostfolioNg: false,
      );
      await tester.pumpWidget(localized(const Locale('en'), page));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('balance-editor-date')),
        '2026-01-03',
      );
      await tester.enterText(
        find.byKey(const ValueKey('balance-editor-amount')),
        '1,25',
      );
      final before = (
        backend.reader.profileCalls,
        backend.reader.detailReads,
        backend.reader.balanceReads,
      );
      await tapKey(tester, 'balance-editor-review');
      expect(find.text('Enter a decimal balance'), findsOneWidget);
      final state = tester.state(find.byType(BalanceEditorPage));
      await tester.pumpWidget(localized(const Locale('it'), page));
      await tester.pumpAndSettle();
      expect(find.text('Inserisci un saldo decimale'), findsOneWidget);
      expect(tester.state(find.byType(BalanceEditorPage)), same(state));
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('balance-editor-date')),
            )
            .controller!
            .text,
        '2026-01-03',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('balance-editor-amount')),
            )
            .controller!
            .text,
        '1,25',
      );
      expect((
        backend.reader.profileCalls,
        backend.reader.detailReads,
        backend.reader.balanceReads,
      ), before);
      expect(backend.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'locale switch during account POST keeps the write lock and confirms only once',
    (tester) async {
      largeViewport(tester);
      final reader = accounts.AccountReader();
      final pending = Completer<Map<String, dynamic>>();
      final writer = accounts.AccountWriter(reader)..pending = pending;
      final lease = ActivitySessionLease();
      final page = AccountReviewPage(
        operation: 'create',
        serverUrl: accounts.server,
        jwt: 'jwt',
        sessionLease: lease,
        service: accounts.management(reader, writer),
        request: const AccountWriteRequest(
          name: 'None',
          currency: 'EUR',
          platformId: null,
          comment: 'Original notes',
        ),
      );
      await tester.pumpWidget(localized(const Locale('en'), page));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('account-write-confirm')));
      await tester.pump();
      expect(writer.creates, 1);
      final state = tester.state(find.byType(AccountReviewPage));
      await tester.pumpWidget(localized(const Locale('it'), page));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Salvataggio in corso. Attendi.'), findsOneWidget);
      expect(find.text('Original notes'), findsOneWidget);
      expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
      expect(
        tester
            .widget<PopScope<AccountMutationResult>>(
              find.byType(PopScope<AccountMutationResult>),
            )
            .canPop,
        isFalse,
      );
      expect(tester.state(find.byType(AccountReviewPage)), same(state));
      expect(writer.creates, 1);
      expect(reader.profileCalls, 1);
      pending.complete({'id': accounts.newAccountId});
      await tester.pumpAndSettle();
      expect(find.text('Account salvato correttamente.'), findsOneWidget);
      expect(writer.creates, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'uncertain account outcome stays non-retryable when the language changes',
    (tester) async {
      largeViewport(tester);
      final reader = accounts.AccountReader();
      final writer = accounts.AccountWriter(reader)
        ..error = const AccountWriteOutcomeUnknownException(
          'Untrusted diagnostic',
        );
      final page = AccountReviewPage(
        operation: 'create',
        serverUrl: accounts.server,
        jwt: 'jwt',
        sessionLease: ActivitySessionLease(),
        service: accounts.management(reader, writer),
        request: accounts.draft,
      );
      await tester.pumpWidget(localized(const Locale('en'), page));
      await tester.pumpAndSettle();
      await tapKey(tester, 'account-write-confirm');
      expect(
        find.text(
          'The result is uncertain. Refresh accounts before trying again.',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(localized(const Locale('it'), page));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "L'esito è incerto. Aggiorna gli account prima di riprovare.",
        ),
        findsOneWidget,
      );
      expect(find.text('Untrusted diagnostic'), findsNothing);
      expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
      expect(
        find.byKey(const ValueKey('account-write-reconcile')),
        findsOneWidget,
      );
      expect(writer.creates, 1);
      expect(reader.profileCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saved account with incomplete Cash setup remains a single account after locale switch',
    (tester) async {
      largeViewport(tester);
      final reader = accounts.AccountReader();
      final writer = accounts.AccountWriter(reader);
      final cash = UnavailableCash();
      final page = AccountReviewPage(
        operation: 'create',
        serverUrl: accounts.server,
        jwt: 'jwt',
        sessionLease: ActivitySessionLease(),
        service: accounts.management(reader, writer),
        cashService: cash,
        request: const AccountWriteRequest(
          name: 'Cash account',
          currency: 'EUR',
          platformId: null,
          comment: null,
          cashSetup: AccountCashSetup(
            enabled: true,
            defaultUpdateCash: true,
            includeCashInPortfolio: true,
          ),
        ),
      );
      await tester.pumpWidget(localized(const Locale('en'), page));
      await tester.pumpAndSettle();
      await tapKey(tester, 'account-write-confirm');
      expect(
        find.textContaining('Cash configuration is incomplete.'),
        findsOneWidget,
      );
      await tester.pumpWidget(localized(const Locale('it'), page));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('La configurazione della liquidità è incompleta.'),
        findsOneWidget,
      );
      expect(find.textContaining(accounts.newAccountId), findsOneWidget);
      expect(find.byKey(const ValueKey('account-cash-resume')), findsOneWidget);
      expect(find.byKey(const ValueKey('account-write-confirm')), findsNothing);
      expect(writer.creates, 1);
      expect(writer.deletes, 0);
      expect(cash.reads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final failed in [false, true]) {
    testWidgets(
      'loaded balance section and errors retain selection and REST reads after locale switch: failure=$failed',
      (tester) async {
        largeViewport(tester);
        final backend = balances.Backend();
        backend.reader.balanceError = failed;
        final page = AccountDetailPage(
          account: PortfolioAccount.fromJson(backend.reader.data),
          baseCurrency: 'EUR',
          serverUrl: accounts.server,
          jwt: 'jwt',
          client: backend.reader,
          profile: backend.reader.balanceProfile,
          sessionLease: ActivitySessionLease(),
          balanceService: backend.service,
        );
        await tester.pumpWidget(localized(const Locale('en'), page));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Balances').last);
        await tester.pumpAndSettle();
        final before = (
          backend.reader.profileCalls,
          backend.reader.detailReads,
          backend.reader.balanceReads,
          backend.reader.accountPerformanceReads,
        );
        final state = tester.state(find.byType(AccountDetailPage));
        await tester.pumpWidget(localized(const Locale('it'), page));
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(AccountDetailPage)), same(state));
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          1,
        );
        expect((
          backend.reader.profileCalls,
          backend.reader.detailReads,
          backend.reader.balanceReads,
          backend.reader.accountPerformanceReads,
        ), before);
        expect(
          find.text(
            failed
                ? "Impossibile caricare lo storico dei saldi dell'account."
                : 'Saldi giornalieri (2)',
          ),
          findsOneWidget,
        );
        if (!failed) expect(find.text('Keep note'), findsOneWidget);
        expect(backend.writes, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
