import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_locale_controller.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/regional_format_scope.dart';
import 'package:spookyfolio/server_info.dart';

import 'support/authenticated_session_fixture.dart';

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
}
