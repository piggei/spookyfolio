import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_detail_page.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:spookyfolio/activity_editor_page.dart';

const activityId = '11111111-2222-4333-8444-555555555555';
const accountId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';

class BackendState {
  double quantity = 3;
  bool deleted = false;
  int deletes = 0;
  Completer<Map<String, dynamic>>? pendingDelete;
  bool applyDeleteBeforeLateResponse = false;
  int reads = 0;
  int feedReads = 0;
  final feedOffsets = <int>[];
  int loads = 0;
  int writes = 0;
  Map<String, dynamic>? lastPayload;
}

class IntegrationReader extends PortfolioClient {
  IntegrationReader(this.backend);

  final BackendState backend;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => writableProfile();

  @override
  Future<PortfolioActivity> getActivityById({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) async {
    backend.reads++;

    return PortfolioActivity(
      id: activityId,
      type: 'BUY',
      date: DateTime.utc(2026, 11, 28),
      symbol: 'VWCE.MI',
      currency: 'EUR',
      quantity: backend.quantity,
      unitPrice: 99,
      fee: 1.25,
      value: backend.quantity * 99,
      accountName: 'Brokerage',
      dataSource: 'YAHOO',
      assetCurrency: 'EUR',
    );
  }

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    backend.feedReads++;
    backend.feedOffsets.add(skip);

    return ActivityBatch(
      activities: backend.deleted
          ? []
          : [
              PortfolioActivity(
                id: activityId,
                type: 'BUY',
                date: DateTime.utc(2026, 11, 28),
                name: 'Portfolio ETF',
                symbol: 'VWCE.MI',
                currency: 'EUR',
                quantity: backend.quantity,
                unitPrice: 99,
                fee: 1.25,
                value: backend.quantity * 99,
                accountName: 'Brokerage',
                dataSource: 'YAHOO',
              ),
            ],
      count: backend.deleted ? 0 : 1,
    );
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([]);
}

class IntegrationManagement extends ActivityManagementService {
  IntegrationManagement(this.backend);

  final BackendState backend;

  @override
  Future<EditableActivity> load({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) async {
    backend.loads++;

    return EditableActivity(
      id: activityId,
      type: 'BUY',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'VWCE.MI',
      dataSource: 'YAHOO',
      assetCurrency: 'EUR',
      quantity: backend.quantity,
      unitPrice: 99,
      fee: 1.25,
      tax: 0.75,
      comment: 'Original purchase',
      accountId: accountId,
    );
  }

  @override
  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String activityId,
    required ActivityWriteRequest request,
    bool clearAccount = false,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) async {
    if (isSessionValid?.call() == false) {
      throw StateError('Session expired');
    }

    final payload = request.toUpdateJson(
      activityId,
      clearAccount: clearAccount,
    );

    backend.writes++;
    backend.lastPayload = payload;
    backend.quantity = (payload['quantity'] as num).toDouble();

    return {'id': activityId};
  }

  @override
  Future<Map<String, dynamic>> delete({
    required String serverUrl,
    required String jwt,
    required String activityId,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) async {
    if (isSessionValid?.call() == false) {
      throw StateError('Session expired');
    }

    backend.deletes++;

    if (backend.pendingDelete != null) {
      final result = await backend.pendingDelete!.future;

      if (backend.applyDeleteBeforeLateResponse && result['id'] == activityId) {
        backend.deleted = true;
      }

      if (isSessionValid?.call() == false) {
        throw StateError('Session expired');
      }

      if (result['id'] == activityId) {
        backend.deleted = true;
      }

      return result;
    }

    backend.deleted = true;
    return {'id': activityId};
  }
}

GhostfolioProfile writableProfile() => const GhostfolioProfile(
  id: 'user',
  baseCurrency: 'EUR',
  isRestrictedView: false,
  permissions: ['updateActivity'],
  scopes: ['activity:update'],
);

Future<void> mountDetail(WidgetTester tester, BackendState backend) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityDetailPage(
        activityId: activityId,
        serverUrl: 'https://example.test',
        jwt: 'test-token',
        baseCurrency: 'EUR',
        client: IntegrationReader(backend),
        activityService: IntegrationManagement(backend),
        sessionLease: ActivitySessionLease(),
        profile: writableProfile(),
        isGhostfolioNg: true,
      ),
    ),
  );

  await tester.pumpAndSettle();
}

Future<void> openEditor(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('activity-detail-edit')));
  await tester.pumpAndSettle();

  expect(find.text('Edit activity'), findsOneWidget);
}

Future<void> changeQuantity(WidgetTester tester) async {
  final quantityField = find.ancestor(
    of: find.text('Quantity'),
    matching: find.byType(TextFormField),
  );

  expect(quantityField, findsOneWidget);

  await tester.enterText(quantityField, '4');
  await tester.pump();
}

Future<void> openReview(WidgetTester tester) async {
  final review = find.widgetWithText(FilledButton, 'Review changes');

  await tester.ensureVisible(review);
  await tester.tap(review);
  await tester.pumpAndSettle();

  expect(find.text('Review changes'), findsOneWidget);
}

void main() {
  testWidgets('stale DELETE result cannot refresh replacement session', (
    tester,
  ) async {
    final backend = BackendState()
      ..pendingDelete = Completer<Map<String, dynamic>>();

    final reader = IntegrationReader(backend);
    final management = IntegrationManagement(backend);
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();

    final feedKey = GlobalKey<ActivityFeedState>();

    Widget app(ActivitySessionLease lease) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityFeed(
        key: feedKey,
        serverUrl: 'https://example.test',
        jwt: 'test-token',
        active: true,
        client: reader,
        activityService: management,
        sessionLease: lease,
        profile: const GhostfolioProfile(
          id: 'user',
          isRestrictedView: false,
          permissions: ['deleteActivity'],
          scopes: ['activity:delete'],
        ),
        isGhostfolioNg: true,
      ),
    );

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(app(oldLease));
    await tester.pumpAndSettle();

    expect(backend.feedReads, 1);

    await tester.tap(find.byType(ActivityCard).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-detail-delete')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pump();

    expect(backend.deletes, 1);

    // Invalidate the original authenticated session.
    oldLease.invalidate();

    // Replace the session while DELETE is still pending.
    await tester.pumpWidget(app(newLease));
    await tester.pumpAndSettle();

    // A session replacement may legitimately reload the Feed.
    final readsAfterSessionChange = backend.feedReads;

    backend.pendingDelete!.complete({'id': activityId});
    await tester.pumpAndSettle();

    expect(backend.deletes, 1);
    expect(backend.deleted, isFalse);

    // The old DELETE result must not trigger another refresh.
    expect(backend.feedReads, readsAfterSessionChange);

    // A stale DELETE must not be interpreted as a completed mutation.
    expect(find.byKey(const ValueKey('activity-delete-done')), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('backend DELETE completed before stale response', (tester) async {
    final backend = BackendState()
      ..pendingDelete = Completer<Map<String, dynamic>>()
      ..applyDeleteBeforeLateResponse = true;

    final reader = IntegrationReader(backend);
    final management = IntegrationManagement(backend);
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();

    final feedKey = GlobalKey<ActivityFeedState>();

    Widget app(ActivitySessionLease lease) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityFeed(
        key: feedKey,
        serverUrl: 'https://example.test',
        jwt: 'test-token',
        active: true,
        client: reader,
        activityService: management,
        sessionLease: lease,
        profile: const GhostfolioProfile(
          id: 'user',
          isRestrictedView: false,
          permissions: ['deleteActivity'],
          scopes: ['activity:delete'],
        ),
        isGhostfolioNg: true,
      ),
    );

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(app(oldLease));
    await tester.pumpAndSettle();

    expect(backend.feedReads, 1);

    await tester.tap(find.byType(ActivityCard).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-detail-delete')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pump();

    expect(backend.deletes, 1);

    // Invalidate the original authenticated session.
    oldLease.invalidate();

    // Replace the session while DELETE is still pending.
    await tester.pumpWidget(app(newLease));
    await tester.pumpAndSettle();

    // A session replacement may legitimately reload the Feed.
    final readsAfterSessionChange = backend.feedReads;

    backend.pendingDelete!.complete({'id': activityId});
    await tester.pumpAndSettle();

    expect(backend.deletes, 1);
    expect(backend.deleted, isTrue);

    // The old DELETE result must not trigger another refresh.
    expect(backend.feedReads, readsAfterSessionChange);

    // A stale DELETE must not be interpreted as a completed mutation.
    expect(find.byKey(const ValueKey('activity-delete-done')), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('DELETE preview reuses loaded detail without another GET', (
    tester,
  ) async {
    final backend = BackendState()..quantity = 3.125;

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          active: true,
          client: IntegrationReader(backend),
          activityService: IntegrationManagement(backend),
          sessionLease: ActivitySessionLease(),
          profile: const GhostfolioProfile(
            id: 'user',
            baseCurrency: 'EUR',
            isRestrictedView: false,
            permissions: ['deleteActivity'],
            scopes: ['activity:delete'],
          ),
          isGhostfolioNg: true,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(backend.feedReads, 1);
    expect(backend.reads, 0);

    await tester.tap(find.byType(ActivityCard).first);
    await tester.pumpAndSettle();

    expect(backend.reads, 1);

    await tester.tap(find.byKey(const ValueKey('activity-detail-delete')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-delete-preview')),
      findsOneWidget,
    );

    expect(find.text('BUY'), findsOneWidget);
    final symbolRow = find
        .ancestor(of: find.text('Symbol'), matching: find.byType(Row))
        .first;
    expect(
      find.descendant(of: symbolRow, matching: find.text('VWCE.MI')),
      findsOneWidget,
    );
    expect(find.text('11/28/2026'), findsOneWidget);
    expect(find.text('3.125'), findsOneWidget);
    expect(find.text('99.00 EUR'), findsOneWidget);
    expect(find.text('1.25 EUR'), findsOneWidget);
    expect(find.text('Brokerage'), findsOneWidget);
    expect(find.text('309.375 EUR'), findsOneWidget);

    // Opening DELETE must not trigger another detail GET or mutation.
    expect(backend.reads, 1);
    expect(backend.deletes, 0);
    expect(backend.feedReads, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(backend.deletes, 0);
    expect(backend.reads, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(backend.deleted, isFalse);
    expect(backend.feedReads, 1);
    expect(find.byType(ActivityCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirmed DELETE removes activity and refreshes Feed', (
    tester,
  ) async {
    final backend = BackendState();
    final reader = IntegrationReader(backend);
    final management = IntegrationManagement(backend);
    final lease = ActivitySessionLease();

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          active: true,
          client: reader,
          activityService: management,
          sessionLease: lease,
          profile: const GhostfolioProfile(
            id: 'user',
            baseCurrency: 'EUR',
            isRestrictedView: false,
            permissions: ['deleteActivity'],
            scopes: ['activity:delete'],
          ),
          isGhostfolioNg: true,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(backend.feedReads, 1);
    expect(find.byType(ActivityCard), findsOneWidget);

    await tester.tap(find.byType(ActivityCard).first);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-detail-delete')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-detail-edit')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('activity-detail-delete')));
    await tester.pumpAndSettle();

    expect(backend.deletes, 0);
    expect(backend.feedReads, 1);

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pumpAndSettle();

    expect(backend.deletes, 1);
    expect(backend.feedReads, 1);

    await tester.tap(find.byKey(const ValueKey('activity-delete-done')));
    await tester.pumpAndSettle();

    expect(backend.deletes, 1);
    expect(backend.deleted, isTrue);
    expect(backend.feedReads, 2);
    expect(backend.feedOffsets, [0, 0]);
    expect(find.byType(ActivityCard), findsNothing);
    expect(find.text('No transactions yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelled DELETE does not mutate or refresh', (tester) async {
    final backend = BackendState();

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          active: true,
          client: IntegrationReader(backend),
          activityService: IntegrationManagement(backend),
          sessionLease: ActivitySessionLease(),
          profile: const GhostfolioProfile(
            id: 'user',
            isRestrictedView: false,
            permissions: ['deleteActivity'],
            scopes: ['activity:delete'],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    await tester.tap(find.byType(ActivityCard).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-detail-delete')));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(backend.deletes, 0);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(backend.deletes, 0);
    expect(backend.deleted, isFalse);
    expect(backend.feedReads, 1);
    expect(find.byType(ActivityCard), findsOneWidget);
  });

  testWidgets('confirmed EDIT refreshes Activity Feed', (tester) async {
    final backend = BackendState();
    final reader = IntegrationReader(backend);
    final management = IntegrationManagement(backend);
    final lease = ActivitySessionLease();

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          active: true,
          client: reader,
          activityService: management,
          sessionLease: lease,
          profile: writableProfile(),
          isGhostfolioNg: true,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(backend.feedReads, 1);
    expect(backend.feedOffsets, [0]);
    expect(backend.writes, 0);
    expect(find.text('Quantity: 3'), findsOneWidget);

    await tester.tap(find.byType(ActivityCard).first);
    await tester.pumpAndSettle();

    expect(backend.reads, 1);

    await openEditor(tester);
    await changeQuantity(tester);
    await openReview(tester);

    expect(backend.writes, 0);
    expect(backend.feedReads, 1);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pumpAndSettle();

    expect(backend.writes, 1);
    expect(backend.lastPayload?['quantity'], 4);
    expect(backend.feedReads, 1);

    await tester.tap(find.byKey(const ValueKey('activity-update-done')));
    await tester.pumpAndSettle();

    expect(backend.writes, 1);
    expect(backend.reads, 1);
    expect(backend.feedReads, 2);
    expect(backend.feedOffsets, [0, 0]);

    // UPDATE closes Review, Editor and Detail.
    expect(find.byKey(const ValueKey('activity-detail-content')), findsNothing);
    expect(find.text('Edit activity'), findsNothing);
    expect(find.byKey(const ValueKey('activity-update-done')), findsNothing);

    expect(find.text('Quantity: 4'), findsOneWidget);
    expect(find.text('Quantity: 3'), findsNothing);
    expect(backend.feedReads, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EDIT PUT preserves financial fields and Done closes detail', (
    tester,
  ) async {
    final backend = BackendState();

    await mountDetail(tester, backend);

    expect(backend.reads, 1);
    expect(backend.writes, 0);

    await openEditor(tester);
    expect(backend.loads, 1);

    await changeQuantity(tester);
    await openReview(tester);

    expect(find.text('396.00 EUR'), findsOneWidget);
    expect(backend.writes, 0);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pumpAndSettle();

    expect(backend.writes, 1);
    expect(backend.lastPayload?['id'], activityId);
    expect(backend.lastPayload?['quantity'], 4);
    expect(backend.lastPayload?['unitPrice'], 99);
    expect(backend.lastPayload?['fee'], 1.25);
    expect(backend.lastPayload?['tax'], 0.75);
    expect(backend.lastPayload?['accountId'], accountId);
    expect(backend.lastPayload!.containsKey('updateAccountBalance'), isFalse);
    expect(backend.lastPayload!.containsKey('tags'), isFalse);

    await tester.tap(find.byKey(const ValueKey('activity-update-done')));
    await tester.pumpAndSettle();

    expect(backend.reads, 1);
    expect(backend.quantity, 4);
    expect(find.text('Edit activity'), findsNothing);
    expect(find.byKey(const ValueKey('activity-detail-content')), findsNothing);
  });

  testWidgets('EDIT preserves fractional quantity through PUT', (tester) async {
    final backend = BackendState()..quantity = 3.125;

    await mountDetail(tester, backend);

    await openEditor(tester);

    final quantityField = find.ancestor(
      of: find.text('Quantity'),
      matching: find.byType(TextFormField),
    );

    expect(quantityField, findsOneWidget);
    expect(
      tester.widget<TextFormField>(quantityField).controller?.text,
      '3.125',
    );

    await openReview(tester);

    expect(backend.writes, 0);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pumpAndSettle();

    expect(backend.writes, 1);
    expect(backend.lastPayload?['quantity'], 3.125);
    expect(backend.quantity, 3.125);
    expect(tester.takeException(), isNull);
  });

  testWidgets('UPDATE returns typed result to calling route', (tester) async {
    final backend = BackendState();
    ActivityEditorResult? navigationResult;

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                key: const ValueKey('open-detail-route'),
                onPressed: () async {
                  navigationResult = await Navigator.of(context)
                      .push<ActivityEditorResult>(
                        MaterialPageRoute(
                          builder: (_) => ActivityDetailPage(
                            activityId: activityId,
                            serverUrl: 'https://example.test',
                            jwt: 'test-token',
                            baseCurrency: 'EUR',
                            client: IntegrationReader(backend),
                            activityService: IntegrationManagement(backend),
                            sessionLease: ActivitySessionLease(),
                            profile: writableProfile(),
                            isGhostfolioNg: true,
                          ),
                        ),
                      );
                },
                child: const Text('Open detail'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-detail-route')));
    await tester.pumpAndSettle();

    await openEditor(tester);
    await changeQuantity(tester);
    await openReview(tester);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pumpAndSettle();

    expect(backend.writes, 1);
    expect(navigationResult, isNull);

    await tester.tap(find.byKey(const ValueKey('activity-update-done')));
    await tester.pumpAndSettle();

    expect(navigationResult, ActivityEditorResult.updated);
    expect(backend.writes, 1);
    expect(backend.quantity, 4);

    expect(find.byKey(const ValueKey('open-detail-route')), findsOneWidget);
    expect(find.byType(ActivityDetailPage), findsNothing);
    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(find.byType(ActivityUpdateFlow), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelling EDIT preserves original values without PUT', (
    tester,
  ) async {
    final backend = BackendState();

    await mountDetail(tester, backend);

    await openEditor(tester);
    await changeQuantity(tester);
    await openReview(tester);

    expect(backend.writes, 0);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Edit activity'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(backend.writes, 0);
    expect(backend.reads, 1);
    expect(backend.quantity, 3);
  });
}
