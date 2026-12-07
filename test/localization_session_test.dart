import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_locale_controller.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/auth_client.dart';
import 'package:spookyfolio/login_page.dart';
import 'package:spookyfolio/registration_client.dart';
import 'package:spookyfolio/registration_page.dart';
import 'package:spookyfolio/request_failure.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/return_chart.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/regional_format_scope.dart';
import 'package:spookyfolio/server_info.dart';

import 'support/authenticated_session_fixture.dart';
import 'account_management_shell_test.dart' show ShellAccounts;
import 'account_test_support.dart' show accountId;

class CountingAuth extends AuthFixture {
  int calls = 0;

  @override
  Future<String> authenticate({
    required String serverUrl,
    required String accessToken,
  }) async {
    calls++;
    return super.authenticate(serverUrl: serverUrl, accessToken: accessToken);
  }
}

class CountingShellAccounts extends ShellAccounts {
  int historyReads = 0;
  final history = PortfolioHistory([
    PortfolioPoint(
      date: DateTime.utc(2026, 1, 1),
      returnWithCurrencyEffect: .01,
    ),
    PortfolioPoint(
      date: DateTime.utc(2026, 6, 1),
      returnWithCurrencyEffect: .07,
    ),
  ]);

  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async {
    historyReads++;
    return history;
  }

  @override
  Future<PortfolioHistory> getHistoryForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    String? range,
  }) async {
    historyReads++;
    return history;
  }
}

Widget localizedApp(AppLocaleController controller, Widget home) =>
    AnimatedBuilder(
      animation: controller,
      builder: (context, child) => RegionalFormatScope(
        controller: controller,
        child: MaterialApp(
          locale: controller.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          home: child,
        ),
      ),
      child: home,
    );

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('connection language changes before login', (tester) async {
    final controller = AppLocaleController();
    addTearDown(controller.dispose);

    await controller.setLanguage('en');

    await tester.pumpWidget(
      localizedApp(
        controller,
        ConnectionPage(
          inspect: (_) async => const ServerInfo(isGhostfolioNg: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Check connection'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Check connection'), findsOneWidget);

    final state = tester.state(find.byType(ConnectionPage));

    await controller.setLanguage('it');
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Verifica connessione'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Verifica connessione'), findsOneWidget);
    expect(find.text('Check connection'), findsNothing);
    expect(tester.state(find.byType(ConnectionPage)), same(state));

    await tester.tap(find.text('Verifica connessione'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Server identificato correttamente'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Ghostfolio'), findsOneWidget);
    expect(find.text('Server identificato correttamente'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unsupported device language falls back to English', (
    tester,
  ) async {
    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('sv', 'SE'),
    ];

    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);

    final controller = AppLocaleController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      localizedApp(
        controller,
        Builder(
          builder: (context) => Text(AppLocalizations.of(context)!.commonSave),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Save'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('locale changes preserve authenticated navigation', (
    tester,
  ) async {
    final controller = AppLocaleController();
    addTearDown(controller.dispose);

    await controller.setLanguage('en');

    final store = SessionStoreFixture();
    final api = SessionPortfolio();
    final auth = CountingAuth();

    var inspections = 0;

    await tester.pumpWidget(
      localizedApp(
        controller,
        SessionGate(
          inspect: (_) async {
            inspections++;
            return const ServerInfo(isGhostfolioNg: false);
          },
          sessionStore: store,
          authClient: auth,
          portfolioClient: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MobileShell), findsOneWidget);
    expect(auth.calls, 1);
    expect(inspections, 1);

    await sessionSection(tester, 'portfolio');

    await tester.tap(find.byKey(const ValueKey('destination-activity')));
    await tester.pumpAndSettle();

    final gate = tester.state(find.byType(SessionGate));
    final shell = tester.state(find.byType(MobileShell));
    final navigators = tester.stateList(find.byType(Navigator)).toList();
    final reads = api.activityReads;

    expect(reads, greaterThan(0));
    expect(find.text('Activity ETF'), findsOneWidget);

    await controller.setLanguage('it');
    await tester.pumpAndSettle();

    expect(find.text('Operazioni'), findsWidgets);
    expect(find.text('Activity ETF'), findsOneWidget);

    expect(tester.state(find.byType(SessionGate)), same(gate));
    expect(tester.state(find.byType(MobileShell)), same(shell));
    expect(
      tester.stateList(find.byType(Navigator)).toList(),
      orderedEquals(navigators),
    );

    expect(auth.calls, 1);
    expect(inspections, 1);
    expect(store.clears, 0);
    expect(api.activityReads, reads);

    await controller.setRegionalFormat('en-GB');
    await tester.pumpAndSettle();

    expect(tester.state(find.byType(MobileShell)), same(shell));
    expect(find.text('Activity ETF'), findsOneWidget);
    expect(auth.calls, 1);
    expect(inspections, 1);
    expect(api.activityReads, reads);
    expect(store.clears, 0);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('connection error is translated without another request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = AppLocaleController();
    addTearDown(controller.dispose);
    await controller.setLanguage('en');
    var calls = 0;
    await tester.pumpWidget(
      localizedApp(
        controller,
        ConnectionPage(
          inspect: (_) async {
            calls++;
            throw TimeoutException('test');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.text('Check connection');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('The request timed out.'), findsOneWidget);
    final state = tester.state(find.byType(ConnectionPage));
    await controller.setLanguage('it');
    await tester.pumpAndSettle();
    expect(
      find.text('Tempo di attesa della richiesta scaduto.'),
      findsOneWidget,
    );
    expect(find.text('The request timed out.'), findsNothing);
    expect(calls, 1);
    expect(tester.state(find.byType(ConnectionPage)), same(state));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('login error and entered token survive a language change', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = AppLocaleController();
    addTearDown(controller.dispose);
    await controller.setLanguage('en');
    var calls = 0;
    await tester.pumpWidget(
      localizedApp(
        controller,
        LoginPage(
          serverUrl: 'https://example.test',
          edition: 'Ghostfolio',
          authenticate: ({required serverUrl, required accessToken}) async {
            calls++;
            expect(accessToken, 'test-token');
            throw const AuthException(
              'diagnostic',
              kind: RequestFailureKind.invalidToken,
            );
          },
          onAuthenticated: (_, _) async =>
              fail('Unexpected successful authentication'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'test-token');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid security token'), findsOneWidget);
    final state = tester.state(find.byType(LoginPage));
    await controller.setLanguage('it');
    await tester.pumpAndSettle();
    expect(find.text('Token di sicurezza non valido'), findsOneWidget);
    expect(find.text('Invalid security token'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'test-token',
    );
    expect(tester.state(find.byType(LoginPage)), same(state));
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'ambiguous registration error remains safe after language change',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AppLocaleController();
      addTearDown(controller.dispose);
      await controller.setLanguage('en');
      var calls = 0;
      await tester.pumpWidget(
        localizedApp(
          controller,
          RegistrationPage(
            serverUrl: 'https://ghostfol.io',
            onBack: () {},
            register: ({required serverUrl}) async {
              calls++;
              throw TimeoutException('test');
            },
            onRegistered: (_, _) async =>
                fail('Unexpected successful registration'),
            saveCredentials: (_) async => fail('No credentials to save'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.textContaining('do not retry yet'), findsOneWidget);
      final state = tester.state(find.byType(RegistrationPage));
      await controller.setLanguage('it');
      await tester.pumpAndSettle();
      expect(find.textContaining('non riprovare per ora'), findsOneWidget);
      expect(find.textContaining('do not retry yet'), findsNothing);
      expect(tester.state(find.byType(RegistrationPage)), same(state));
      expect(calls, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'failed credential storage and sign-in preserve the issued token',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AppLocaleController();
      addTearDown(controller.dispose);
      await controller.setLanguage('en');
      var calls = 0, saves = 0, signIns = 0;
      await tester.pumpWidget(
        localizedApp(
          controller,
          RegistrationPage(
            serverUrl: 'https://ghostfol.io',
            onBack: () => fail('A newly issued token must not be discarded'),
            register: ({required serverUrl}) async {
              calls++;
              return const RegistrationResult(
                securityToken: 'issued-test-token',
                jwt: 'test-jwt',
              );
            },
            saveCredentials: (_) async {
              saves++;
              throw StateError('storage failure');
            },
            onRegistered: (token, jwt) async {
              expect(token, 'issued-test-token');
              expect(jwt, 'test-jwt');
              signIns++;
              throw StateError('sign-in failure');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('issued-test-token'), findsOneWidget);
      expect(find.textContaining('Secure storage failed'), findsOneWidget);
      await controller.setLanguage('it');
      await tester.pumpAndSettle();
      expect(find.text('issued-test-token'), findsOneWidget);
      expect(
        find.textContaining('Salvataggio sicuro non riuscito'),
        findsOneWidget,
      );
      await tester.tap(find.text('Ho salvato il mio token di sicurezza'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Continua su Spookyfolio'),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Impossibile completare l’accesso'),
        findsOneWidget,
      );
      await controller.setLanguage('en');
      await tester.pumpAndSettle();
      expect(find.text('issued-test-token'), findsOneWidget);
      expect(find.textContaining('Could not complete sign-in'), findsOneWidget);
      expect((calls, saves, signIns), (1, 1, 1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'language changes retain the selected account and financial reads',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AppLocaleController();
      addTearDown(controller.dispose);
      await controller.setLanguage('en');
      await controller.setRegionalFormat('en-US');
      final api = CountingShellAccounts();
      await tester.pumpWidget(
        localizedApp(
          controller,
          MobileShell(
            serverUrl: 'https://example.test',
            jwt: 'test-jwt',
            client: api,
            onSignOut: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Brokerage'));
      await tester.pumpAndSettle();
      expect(api.filteredDetails, [accountId]);
      expect(find.text('Account: Brokerage'), findsOneWidget);
      final chart = find.descendant(
        of: find.byType(InteractiveReturnChart),
        matching: find.byType(GestureDetector),
      );
      final rect = tester.getRect(chart);
      await tester.tapAt(Offset(rect.right - 20, rect.center.dy));
      await tester.pumpAndSettle();
      final selected = find.byKey(const ValueKey('chart-selected-value'));
      expect(selected, findsOneWidget);
      final value = tester.widget<Text>(selected).data;
      final before = (
        api.profileCalls,
        api.globalDetails,
        api.catalogCalls,
        api.historyReads,
      );
      final state = tester.state(find.byType(MobileShell));
      await controller.setLanguage('de');
      await tester.pumpAndSettle();
      expect(find.text('Konto: Brokerage'), findsOneWidget);
      expect(find.text('Account: Brokerage'), findsNothing);
      expect(tester.state(find.byType(MobileShell)), same(state));
      expect(api.filteredDetails, [accountId]);
      expect((
        api.profileCalls,
        api.globalDetails,
        api.catalogCalls,
        api.historyReads,
      ), before);
      expect(tester.widget<Text>(selected).data, value);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
