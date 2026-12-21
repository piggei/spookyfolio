import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/auth_client.dart';
import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/mobile_shell.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/server_info.dart';
import 'package:spookyfolio/session_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'session_store_security_test.dart' show FailingDeleteStorage;

class _FakeSessionStore extends SessionStore {
  final clearStarted = Completer<void>();
  final clearFinished = Completer<void>();

  int reads = 0;
  int clears = 0;

  @override
  Future<SavedCredentials?> read() async {
    reads++;
    return const SavedCredentials(
      serverUrl: 'https://ng.example',
      securityToken: 'test-security-token',
    );
  }

  @override
  Future<void> clear() async {
    clears++;
    clearStarted.complete();
    await clearFinished.future;
  }
}

class _FakeAuthClient extends AuthClient {
  int calls = 0;

  @override
  Future<String> authenticate({
    required String serverUrl,
    required String accessToken,
  }) async {
    calls++;

    expect(serverUrl, 'https://ng.example');
    expect(accessToken, 'test-security-token');

    return 'test-jwt';
  }
}

class _FakePortfolioClient extends PortfolioClient {
  Completer<GhostfolioProfile>? pendingProfile;
  bool failProfile = false;
  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([]);

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async => const ActivityBatch(activities: [], count: 0);

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    if (failProfile) throw const PortfolioApiException('Offline');
    return pendingProfile?.future ??
        const GhostfolioProfile(
          isRestrictedView: false,
          id: 'user-id',
          baseCurrency: 'EUR',
          performanceCalculationType: 'ROAI',
        );
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioSnapshot(holdings: []);

  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async => const PortfolioHistory([]);
}

void main() {
  testWidgets(
    'failed credential deletion blocks restoration and allows retry',
    (tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      FlutterSecureStorage.setMockInitialValues({});
      final storage = FailingDeleteStorage();
      final store = SessionStore(storage: storage);
      await store.save(
        const SavedCredentials(
          serverUrl: 'https://ng.example',
          securityToken: 'test-security-token',
        ),
      );
      final auth = _FakeAuthClient();
      final portfolio = _FakePortfolioClient();
      Widget app(SessionStore current) => MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: SessionGate(
          inspect: (_) async => const ServerInfo(isGhostfolioNg: true),
          sessionStore: current,
          authClient: auth,
          portfolioClient: portfolio,
        ),
      );

      await tester.pumpWidget(app(store));
      await tester.pumpAndSettle();
      final shell = tester.widget<MobileShell>(find.byType(MobileShell));
      await shell.onSignOut();
      await tester.pumpAndSettle();
      expect(shell.sessionLease!.isValid, isFalse);
      expect(find.byType(MobileShell), findsNothing);
      expect(find.byType(ConnectionPage), findsNothing);
      expect(
        find.textContaining('Saved credentials could not be confirmed'),
        findsOneWidget,
      );
      expect(auth.calls, 1);

      // Recreate the gate and store with the same persistent storage.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app(SessionStore(storage: storage)));
      await tester.pumpAndSettle();
      expect(find.byType(MobileShell), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      expect(auth.calls, 1);

      storage.failDelete = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byType(ConnectionPage), findsOneWidget);
      expect(auth.calls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final pending in [true, false]) {
    testWidgets(
      'sign out remains accessible during initial portfolio ${pending ? 'loading' : 'error'}',
      (tester) async {
        final store = _FakeSessionStore();
        final portfolio = _FakePortfolioClient();
        if (pending) {
          portfolio.pendingProfile = Completer<GhostfolioProfile>();
        } else {
          portfolio.failProfile = true;
        }
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationDelegates,
            home: SessionGate(
              inspect: (_) async => const ServerInfo(isGhostfolioNg: true),
              sessionStore: store,
              authClient: _FakeAuthClient(),
              portfolioClient: portfolio,
            ),
          ),
        );
        // A pending indeterminate progress indicator must not be settled.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const ValueKey('main-navigation')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const ValueKey('section-settings')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Sign out'),
          150,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('settings-page')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(find.text('Sign out'));
        await tester.pump();
        expect(find.byType(MobileShell), findsNothing);
        expect(store.clears, 1);
        store.clearFinished.complete();
        portfolio.pendingProfile?.complete(
          const GhostfolioProfile(
            isRestrictedView: false,
            id: 'user-id',
            baseCurrency: 'EUR',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ConnectionPage), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('logout invalidates lease before clearing credentials', (
    tester,
  ) async {
    final store = _FakeSessionStore();
    final auth = _FakeAuthClient();
    final portfolio = _FakePortfolioClient();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: SessionGate(
          inspect: (_) async => const ServerInfo(isGhostfolioNg: true),
          sessionStore: store,
          authClient: auth,
          portfolioClient: portfolio,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(MobileShell), findsOneWidget);
    expect(store.reads, 1);
    expect(auth.calls, 1);

    final shell = tester.widget<MobileShell>(find.byType(MobileShell));

    final lease = shell.sessionLease;

    expect(lease, isNotNull);
    expect(lease!.isValid, isTrue);

    // Open Settings and trigger the actual logout callback.
    await tester.tap(find.byKey(const ValueKey('main-navigation')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('section-settings')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('destination-preferences')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-page')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Sign out'),
      150,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('settings-page')),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.tap(find.text('Sign out'));

    await store.clearStarted.future;

    // clear() is suspended: the lease must already be invalid.
    expect(store.clears, 1);
    expect(lease.isValid, isFalse);

    // The authenticated navigator disappears even while clear is pending.
    await tester.pump();
    expect(find.byType(MobileShell), findsNothing);
    expect(find.byType(ConnectionPage), findsNothing);

    store.clearFinished.complete();
    await tester.pumpAndSettle();

    expect(find.byType(MobileShell), findsNothing);
    expect(find.byType(ConnectionPage), findsOneWidget);
    expect(lease.isValid, isFalse);

    expect(tester.takeException(), isNull);
  });

  testWidgets('logout dismisses an open activity review', (tester) async {
    final store = _FakeSessionStore();
    final auth = _FakeAuthClient();
    final portfolio = _FakePortfolioClient();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: SessionGate(
          inspect: (_) async => const ServerInfo(isGhostfolioNg: true),
          sessionStore: store,
          authClient: auth,
          portfolioClient: portfolio,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final shell = tester.widget<MobileShell>(find.byType(MobileShell));
    final lease = shell.sessionLease!;

    await tester.tap(find.byKey(const ValueKey('main-navigation')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('section-portfolio')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('destination-activity')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsOneWidget);

    await tester.tap(find.text('BUY').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FEE').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Stamp duty',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '2.50',
    );

    await tester.scrollUntilVisible(
      find.text('Review activity'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ActivityEditorPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.tap(find.text('Review activity'));
    await tester.pumpAndSettle();

    final flow = tester.widget<ActivityCreateFlow>(
      find.byType(ActivityCreateFlow),
    );

    expect(identical(flow.sessionLease, lease), isTrue);
    expect(flow.payload['fee'], 2.5);

    // Trigger the actual SessionGate logout callback while
    // the review route is open.
    final logout = shell.onSignOut();

    await store.clearStarted.future;

    expect(lease.isValid, isFalse);
    expect(store.clears, 1);

    store.clearFinished.complete();
    await logout;
    await tester.pumpAndSettle();

    expect(find.byType(ActivityCreateFlow), findsNothing);
    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(find.byType(MobileShell), findsNothing);
    expect(find.byType(ConnectionPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
