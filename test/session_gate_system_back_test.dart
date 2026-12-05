import 'dart:async';

import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/login_page.dart';
import 'package:spookyfolio/server_info.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_detail_page.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/holding_detail.dart';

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
  testWidgets(
    'real SessionGate forwards system Back from Holding Detail instead of exiting',
    (tester) async {
      await tester.pumpWidget(
        authenticatedApp(SessionStoreFixture(), SessionPortfolio()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('main-navigation')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('section-portfolio')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('holding-ETF')));
      await tester.pumpAndSettle();
      expect(find.byType(HoldingDetailPage), findsOneWidget);
      expect(find.byType(Navigator), findsNWidgets(2));
      expect(
        calls
            .where((c) => c.method == 'SystemNavigator.setFrameworkHandlesBack')
            .last
            .arguments,
        isTrue,
      );
      final handled = await binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        calls.where((c) => c.method == 'SystemNavigator.pop'),
        isEmpty,
        reason:
            'Back handled=$handled; the session detail must be closed without exiting the Android Activity',
      );
      expect(
        handled,
        isTrue,
        reason: 'Session Navigator must consume detail Back before the outer root can exit',
      );
      expect(find.byType(HoldingDetailPage), findsNothing);
      expect(find.byType(MobileShell), findsOneWidget);
      expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
    },
  );
  for (final destination in ['holding', 'account', 'activity']) {
    for (final predictive in [false, true]) {
      testWidgets(
        'real SessionGate $destination detail Back predictive=$predictive',
        (tester) async {
          final api = SessionPortfolio();
          await tester.pumpWidget(authenticatedApp(SessionStoreFixture(), api));
          await tester.pumpAndSettle();
          await sessionSection(tester, 'portfolio');
          if (destination != 'holding') {
            await tester.tap(
              find.byKey(
                ValueKey(
                  'destination-${destination == 'account' ? 'accounts' : 'activity'}',
                ),
              ),
            );
            await tester.pumpAndSettle();
          }
          if (destination == 'holding') {
            await tester.tap(find.byKey(const ValueKey('holding-ETF')));
          }
          if (destination == 'account') {
            await tester.tap(find.byKey(ValueKey('account-${api.data['id']}')));
          }
          if (destination == 'activity') {
            await tester.tap(find.byType(ActivityCard));
          }
          await tester.pumpAndSettle();
          final type = destination == 'holding'
              ? HoldingDetailPage
              : destination == 'account'
              ? AccountDetailPage
              : ActivityDetailPage;
          expect(find.byType(type), findsOneWidget);
          final inner = Navigator.of(tester.element(find.byType(type)));
          final outer = Navigator.of(tester.element(find.byType(SessionGate)));
          expect(identical(inner, outer), isFalse);
          expect(inner.canPop(), isTrue);
          expect(
            calls
                .where(
                  (c) => c.method == 'SystemNavigator.setFrameworkHandlesBack',
                )
                .last
                .arguments,
            isTrue,
          );
          await sessionBack(tester, predictive: predictive, cancel: true);
          // A cancelled gesture must not change the route; conventional Back has no cancellation.
          if (predictive) {
            await tester.pumpAndSettle();
            expect(find.byType(type), findsOneWidget);
            await sessionBack(tester, predictive: true);
          }
          await tester.pumpAndSettle();
          expect(find.byType(type), findsNothing);
          expect(find.byType(MobileShell), findsOneWidget);
          expect(
            calls.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
          expect(inner.canPop(), isFalse);
          if (destination == 'activity') {
            expect(find.byType(ActivityFeed), findsOneWidget);
          }
        },
      );
    }
  }
  for (final predictive in [false, true]) {
    testWidgets(
      'real SessionGate menu, shell history, cancelled gesture and normal root exit predictive=$predictive',
      (tester) async {
        await tester.pumpWidget(
          authenticatedApp(SessionStoreFixture(), SessionPortfolio()),
        );
        await tester.pumpAndSettle();
        final inner = Navigator.of(tester.element(find.byType(MobileShell)));
        expect(inner.canPop(), isFalse);
        await tester.tap(find.byKey(const ValueKey('main-navigation')));
        await tester.pumpAndSettle();
        await sessionBack(tester, predictive: predictive);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('section-settings')), findsNothing);
        expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
        await sessionSection(tester, 'portfolio');
        expect(inner.canPop(), isFalse);
        expect(
          calls
              .where(
                (c) => c.method == 'SystemNavigator.setFrameworkHandlesBack',
              )
              .last
              .arguments,
          isTrue,
        );
        if (predictive) {
          await sessionBack(tester, predictive: true, cancel: true);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('destination-holdings')),
            findsOneWidget,
          );
        }
        await sessionBack(tester, predictive: predictive);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('destination-overview')),
          findsOneWidget,
        );
        expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
        expect(
          calls
              .where(
                (c) => c.method == 'SystemNavigator.setFrameworkHandlesBack',
              )
              .last
              .arguments,
          isFalse,
        );
        // At the genuine app root Flutter must let Android exit normally.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          calls.where((c) => c.method == 'SystemNavigator.pop'),
          hasLength(1),
        );
      },
    );
    testWidgets(
      'real SessionGate review to editor and editor to detail predictive=$predictive',
      (tester) async {
        await tester.pumpWidget(
          authenticatedApp(SessionStoreFixture(), SessionPortfolio()),
        );
        await tester.pumpAndSettle();
        await sessionSection(tester, 'portfolio');
        await tester.tap(find.byKey(const ValueKey('destination-activity')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ActivityCard));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('activity-detail-edit')));
        await tester.pumpAndSettle();
        expect(find.byType(ActivityEditorPage), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Review changes'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Review changes'));
        await tester.pumpAndSettle();
        expect(find.byType(ActivityUpdateFlow), findsOneWidget);
        await sessionBack(tester, predictive: predictive);
        await tester.pumpAndSettle();
        expect(find.byType(ActivityUpdateFlow), findsNothing);
        expect(find.byType(ActivityEditorPage), findsOneWidget);
        await sessionBack(tester, predictive: predictive);
        await tester.pumpAndSettle();
        expect(find.byType(ActivityEditorPage), findsNothing);
        expect(find.byType(ActivityDetailPage), findsOneWidget);
        expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
      },
    );
  }
  testWidgets(
    'real SessionGate retains navigator on rebuild, isolates replacement session and ignores old responses',
    (tester) async {
      final api = SessionPortfolio();
      final store = SessionStoreFixture();
      await tester.pumpWidget(authenticatedApp(store, api));
      await tester.pumpAndSettle();
      final oldShell = tester.widget<MobileShell>(find.byType(MobileShell));
      final oldLease = oldShell.sessionLease!;
      await sessionSection(tester, 'portfolio');
      await tester.tap(find.byKey(const ValueKey('destination-activity')));
      await tester.pumpAndSettle();
      api.pendingActivity = Completer();
      final pending = api.pendingActivity!;
      await tester.tap(find.byType(ActivityCard));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final oldNavigator = Navigator.of(
        tester.element(find.byType(ActivityDetailPage)),
      );
      await tester.pumpWidget(authenticatedApp(store, api));
      await tester.pump();
      expect(
        identical(
          oldNavigator,
          Navigator.of(tester.element(find.byType(ActivityDetailPage))),
        ),
        isTrue,
      );
      await oldShell.onSignOut();
      await tester.pumpAndSettle();
      expect(oldLease.isValid, isFalse);
      expect(oldNavigator.mounted, isFalse);
      tester.widget<ConnectionPage>(find.byType(ConnectionPage)).onConnected!(
        'https://example.test',
        const ServerInfo(isGhostfolioNg: false),
      );
      await tester.pumpAndSettle();
      await tester
          .widget<LoginPage>(find.byType(LoginPage))
          .onAuthenticated('new-token', 'new-jwt');
      await tester.pumpAndSettle();
      final newShell = tester.widget<MobileShell>(find.byType(MobileShell));
      expect(identical(newShell.sessionLease, oldLease), isFalse);
      expect(newShell.sessionLease!.isValid, isTrue);
      final newNavigator = Navigator.of(
        tester.element(find.byType(MobileShell)),
      );
      expect(identical(newNavigator, oldNavigator), isFalse);
      api.pendingActivity = null;
      pending.complete(api.activity);
      await tester.pumpAndSettle();
      expect(find.byType(ActivityDetailPage), findsNothing);
      await sessionSection(tester, 'portfolio');
      await tester.tap(find.byKey(const ValueKey('holding-ETF')));
      await tester.pumpAndSettle();
      await sessionBack(tester);
      await tester.pumpAndSettle();
      expect(find.byType(HoldingDetailPage), findsNothing);
      expect(newNavigator.canPop(), isFalse);
      expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
