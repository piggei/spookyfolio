import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/login_page.dart';
import 'package:spookyfolio/registration_page.dart';
import 'package:spookyfolio/server_info.dart';

import 'support/authenticated_session_fixture.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
  });
  tearDown(
    () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  for (final registration in [false, true]) {
    for (final mode in ['button', 'predictive', 'arrow']) {
      testWidgets(
        'real SessionGate ${registration ? 'Registration' : 'Login'} Back mode=$mode matches UI callback',
        (tester) async {
          final store = SessionStoreFixture()..credentials = null;
          await tester.pumpWidget(authenticatedApp(store, SessionPortfolio()));
          await tester.pumpAndSettle();
          tester
              .widget<ConnectionPage>(find.byType(ConnectionPage))
              .onConnected!(
            'https://ghostfol.io',
            const ServerInfo(isGhostfolioNg: false),
          );
          await tester.pumpAndSettle();
          if (registration) {
            tester.widget<LoginPage>(find.byType(LoginPage)).onRegister!();
            await tester.pumpAndSettle();
          }
          if (mode == 'arrow') {
            await tester.tap(find.byTooltip('Back'));
          } else {
            await sessionBack(tester, predictive: mode == 'predictive');
          }
          await tester.pumpAndSettle();
          expect(
            calls.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
          expect(
            find.byType(registration ? LoginPage : ConnectionPage),
            findsOneWidget,
          );
        },
      );
    }
  }
  for (final registration in [false, true]) {
    for (final predictive in [false, true]) {
      testWidgets(
        'real SessionGate pending ${registration ? 'Registration' : 'Login'} blocks Back predictive=$predictive',
        (tester) async {
          final store = SessionStoreFixture()..credentials = null;
          await tester.pumpWidget(authenticatedApp(store, SessionPortfolio()));
          await tester.pumpAndSettle();
          tester
              .widget<ConnectionPage>(find.byType(ConnectionPage))
              .onConnected!(
            'https://ghostfol.io',
            const ServerInfo(isGhostfolioNg: false),
          );
          await tester.pumpAndSettle();
          if (registration) {
            tester.widget<LoginPage>(find.byType(LoginPage)).onRegister!();
            await tester.pumpAndSettle();
          } else {
            await tester.enterText(find.byType(TextField), 'dummy-token');
          }
          final response = Completer<http.Response>();
          var requests = 0;
          final button = find.widgetWithText(
            FilledButton,
            registration ? 'Create account' : 'Sign in',
          );
          http.runWithClient(
            () => tester.widget<FilledButton>(button).onPressed!(),
            () => MockClient((_) async {
              requests++;
              return response.future;
            }),
          );
          await tester.pump();
          expect(requests, 1);
          expect(
            tester
                .widget<IconButton>(
                  find.byWidgetPredicate(
                    (w) => w is IconButton && w.tooltip == 'Back',
                  ),
                )
                .onPressed,
            isNull,
          );
          await sessionBack(tester, predictive: predictive);
          await tester.pump();
          expect(
            find.byType(registration ? RegistrationPage : LoginPage),
            findsOneWidget,
          );
          expect(
            calls.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
          response.complete(http.Response('{}', 403));
          await tester.pumpAndSettle();
          await sessionBack(tester, predictive: predictive);
          await tester.pumpAndSettle();
          expect(
            find.byType(registration ? LoginPage : ConnectionPage),
            findsOneWidget,
          );
          expect(requests, 1);
          expect(store.saves, 0);
        },
      );
    }
  }
  testWidgets(
    'real SessionGate registration retains issued token until acknowledgement flow completes',
    (tester) async {
      const secure = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        secure,
        (_) async => null,
      );
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
          secure,
          null,
        ),
      );
      final store = SessionStoreFixture()..credentials = null;
      await tester.pumpWidget(authenticatedApp(store, SessionPortfolio()));
      await tester.pumpAndSettle();
      tester.widget<ConnectionPage>(find.byType(ConnectionPage)).onConnected!(
        'https://ghostfol.io',
        const ServerInfo(isGhostfolioNg: false),
      );
      await tester.pumpAndSettle();
      tester.widget<LoginPage>(find.byType(LoginPage)).onRegister!();
      await tester.pumpAndSettle();
      var requests = 0;
      http.runWithClient(
        () => tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create account'),
            )
            .onPressed!(),
        () => MockClient((_) async {
          requests++;
          return http.Response(
            '{"accessToken":"dummy-new-token","authToken":"dummy-jwt"}',
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('dummy-new-token'), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      for (final predictive in [false, true]) {
        await sessionBack(tester, predictive: predictive);
        await tester.pumpAndSettle();
        expect(find.text('dummy-new-token'), findsOneWidget);
        expect(find.byType(RegistrationPage), findsOneWidget);
      }
      expect(requests, 1);
      expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
    },
  );
}
