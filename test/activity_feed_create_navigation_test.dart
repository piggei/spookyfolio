import 'package:spookyfolio/app_localization_delegates.dart';

import 'support/ui_layout_checks.dart' show revealReviewControl;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/portfolio_client.dart';

class _FeedClient extends PortfolioClient {
  int reads = 0;
  bool created = false;

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([]);

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => const GhostfolioProfile(
    id: 'user',
    baseCurrency: 'EUR',
    isRestrictedView: false,
    permissions: ['createActivity'],
    scopes: ['activity:create'],
  );

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    reads++;

    if (!created) {
      return const ActivityBatch(activities: [], count: 0);
    }

    return ActivityBatch(
      activities: [
        PortfolioActivity.fromJson({
          'id': 'created-activity',
          'date': '2026-11-29',
          'type': 'FEE',
          'currency': 'EUR',
          'quantity': 0,
          'unitPrice': 0,
          'fee': 2.50,
          'value': 2.50,
          'assetProfile': {'name': 'Stamp duty', 'symbol': 'Stamp duty'},
        }),
      ],
      count: 1,
    );
  }
}

void main() {
  testWidgets('confirmed CREATE refreshes Feed after Editor closes', (
    tester,
  ) async {
    final client = _FeedClient();
    final lease = ActivitySessionLease();

    var writes = 0;
    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        writes++;

        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/activities');
        expect(request.headers['authorization'], 'Bearer test-jwt');

        final payload = Map<String, dynamic>.from(
          jsonDecode(request.body) as Map,
        );

        expect(payload['type'], 'FEE');
        expect(payload['symbol'], 'Stamp duty');
        expect(payload['fee'], 2.5);
        expect(payload['currency'], 'EUR');

        client.created = true;

        return http.Response(
          jsonEncode({'id': 'created-activity'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final service = ActivityManagementService(reader: client, writer: writer);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test-jwt',
          active: true,
          client: client,
          activityService: service,
          sessionLease: lease,
          profile: const GhostfolioProfile(
            id: 'user',
            baseCurrency: 'EUR',
            isRestrictedView: false,
            permissions: ['createActivity'],
            scopes: ['activity:create'],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(client.reads, 1);
    expect(writes, 0);
    expect(find.text('No transactions yet.'), findsOneWidget);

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

    expect(find.byType(ActivityCreateFlow), findsOneWidget);
    expect(writes, 0);
    expect(client.reads, 1);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    expect(writes, 1);
    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(client.reads, 1);

    // Done closes both routes and refreshes the Feed.
    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-done')),
    );
    expect(find.byKey(const ValueKey('activity-create-done')), findsOneWidget);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-done')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-done')));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityCreateFlow), findsNothing);
    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(client.reads, 2);
    expect(find.text('Activity (1)'), findsOneWidget);
    expect(find.text('Stamp duty'), findsWidgets);
    expect(writes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('validation without Save does not refresh Feed', (tester) async {
    final client = _FeedClient();
    final lease = ActivitySessionLease();

    var writes = 0;
    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        writes++;
        throw StateError('Unexpected HTTP write');
      }),
    );

    final service = ActivityManagementService(reader: client, writer: writer);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test-jwt',
          active: true,
          client: client,
          activityService: service,
          sessionLease: lease,
          profile: const GhostfolioProfile(
            id: 'user',
            baseCurrency: 'EUR',
            isRestrictedView: false,
            permissions: ['createActivity'],
            scopes: ['activity:create'],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(client.reads, 1);
    expect(writes, 0);

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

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

    expect(find.byType(ActivityCreateFlow), findsOneWidget);
    expect(writes, 0);
    expect(client.reads, 1);

    // Return without saving.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(find.text('No transactions yet.'), findsOneWidget);
    expect(client.reads, 1);
    expect(writes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uncertain CREATE does not refresh Feed or retry', (
    tester,
  ) async {
    final client = _FeedClient();
    final lease = ActivitySessionLease();

    var writes = 0;

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        writes++;

        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/activities');

        throw const SocketException('Connection lost after request');
      }),
    );

    final service = ActivityManagementService(reader: client, writer: writer);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test-jwt',
          active: true,
          client: client,
          activityService: service,
          sessionLease: lease,
          profile: const GhostfolioProfile(
            id: 'user',
            baseCurrency: 'EUR',
            isRestrictedView: false,
            permissions: ['createActivity'],
            scopes: ['activity:create'],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(client.reads, 1);
    expect(writes, 0);

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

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

    expect(find.byType(ActivityCreateFlow), findsOneWidget);
    expect(writes, 0);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    expect(writes, 1);
    final flowState = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(
      flowState.effectiveCoordinator?.status,
      ActivityCreateStatus.outcomeUnknown,
    );

    expect(
      find.byKey(const ValueKey('activity-create-status')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);

    // Leave the uncertain Flow and Editor.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(client.reads, 1);
    expect(writes, 1);
    expect(find.text('No transactions yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalidated lease suppresses refresh after confirmed CREATE', (
    tester,
  ) async {
    final client = _FeedClient();
    final lease = ActivitySessionLease();

    var writes = 0;

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        writes++;

        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/activities');

        client.created = true;

        return http.Response(
          jsonEncode({'id': 'created-activity'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final service = ActivityManagementService(reader: client, writer: writer);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test-jwt',
          active: true,
          client: client,
          activityService: service,
          sessionLease: lease,
          profile: const GhostfolioProfile(
            id: 'user',
            baseCurrency: 'EUR',
            isRestrictedView: false,
            permissions: ['createActivity'],
            scopes: ['activity:create'],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(client.reads, 1);

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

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

    expect(find.byType(ActivityCreateFlow), findsOneWidget);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    expect(writes, 1);
    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(client.reads, 1);

    // Invalidate the original session after the backend confirmed CREATE.
    lease.invalidate();

    final flowState = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(flowState.navigationResult, isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(client.reads, 1);
    expect(writes, 1);
    expect(tester.takeException(), isNull);
  });
}
