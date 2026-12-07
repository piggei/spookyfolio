import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/activity_write_client.dart';

const activityId = '11111111-2222-4333-8444-555555555555';

const request = ActivityWriteRequest(
  type: 'BUY',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'VWCE.MI',
  dataSource: 'YAHOO',
  quantity: '3',
  unitPrice: '99.123456',
  fee: '1.25',
);

class FakeUpdateService extends ActivityManagementService {
  int calls = 0;
  String? receivedId;
  Map<String, dynamic>? receivedPayload;
  Completer<Map<String, dynamic>>? pending;
  Map<String, dynamic> response = {'id': activityId};

  final confirmations = <CashWriteConfirmation?>[];
  final pendingRequests = <Completer<Map<String, dynamic>>>[];
  bool queueRequests = false;

  @override
  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String activityId,
    required ActivityWriteRequest request,
    bool clearAccount = false,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) {
    calls++;
    receivedId = activityId;
    receivedPayload = request.toUpdateJson(
      activityId,
      clearAccount: clearAccount,
    );
    confirmations.add(confirmation);

    if (isSessionValid != null && !isSessionValid()) {
      return Future.error(StateError('Session expired'));
    }

    if (queueRequests) {
      final completer = Completer<Map<String, dynamic>>();
      pendingRequests.add(completer);
      return completer.future;
    }

    return pending?.future ?? Future.value(response);
  }
}

Future<void> mountFlow(
  WidgetTester tester, {
  required FakeUpdateService service,
  required ActivitySessionLease lease,
  ActivityBackendCapabilities capabilities =
      ActivityBackendCapabilities.standard,
}) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityUpdateFlow(
        activityId: activityId,
        request: request,
        serverUrl: 'https://example.test',
        jwt: 'test-token',
        sessionLease: lease,
        service: service,
        capabilities: capabilities,
        accountName: 'Brokerage',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {});

  testWidgets('PUT requires explicit Save changes', (tester) async {
    final service = FakeUpdateService();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    expect(service.calls, 0);
    expect(find.text('Review changes'), findsOneWidget);
    expect(find.text('297.3704 EUR'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(service.receivedId, activityId);
    expect(service.receivedPayload?['quantity'], 3);
    expect(service.receivedPayload?['unitPrice'], 99.123456);
    expect(find.text('Activity updated successfully.'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-update-save')), findsNothing);
  });

  testWidgets('pending PUT cannot be submitted twice', (tester) async {
    final service = FakeUpdateService()
      ..pending = Completer<Map<String, dynamic>>();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    final save = find.byKey(const ValueKey('activity-update-save'));

    await tester.tap(save);
    await tester.pump();

    expect(service.calls, 1);
    expect(find.text('Saving changes. Please wait.'), findsOneWidget);
    expect(save, findsNothing);

    service.pending!.complete({'id': activityId});
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(find.text('Activity updated successfully.'), findsOneWidget);
  });

  testWidgets('expired session prevents PUT', (tester) async {
    final service = FakeUpdateService();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    lease.invalidate();
    await tester.pump();

    expect(find.byKey(const ValueKey('activity-update-save')), findsNothing);

    expect(
      find.text('Session expired. Return to the connection screen.'),
      findsOneWidget,
    );

    expect(service.calls, 0);
  });

  testWidgets('unexpected response identity is not success', (tester) async {
    final service = FakeUpdateService()..response = {'id': 'another-activity'};
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(find.text('Activity updated successfully.'), findsNothing);
    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-update-save')), findsNothing);
  });
  testWidgets('old session completion cannot unlock new PUT', (tester) async {
    final service = FakeUpdateService()..queueRequests = true;
    final leaseA = ActivitySessionLease();
    final leaseB = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: leaseA);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pump();

    expect(service.calls, 1);

    await mountFlow(tester, service: service, lease: leaseB);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pump();

    expect(service.calls, 2);

    service.pendingRequests[0].complete({'id': activityId});
    await tester.pump();

    expect(find.text('Saving changes. Please wait.'), findsOneWidget);

    service.pendingRequests[1].complete({'id': activityId});
    await tester.pumpAndSettle();

    expect(service.calls, 2);
    expect(find.text('Activity updated successfully.'), findsOneWidget);
  });

  testWidgets('Cash NG requires explicit confirmation', (tester) async {
    final service = FakeUpdateService();
    final lease = ActivitySessionLease();

    await mountFlow(
      tester,
      service: service,
      lease: lease,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
    );

    service.pending = Completer<Map<String, dynamic>>();

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pump();

    service.pending!.completeError(
      const ActivityWriteException(
        'Negative Cash balance',
        statusCode: 409,
        code: 'CASH_CONFIRMATION_REQUIRED',
        details: {
          'code': 'CASH_CONFIRMATION_REQUIRED',
          'accountId': activityId,
          'revision': 7,
          'negativeBalanceDate': '2026-11-28',
        },
      ),
    );

    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(
      find.byKey(const ValueKey('activity-update-confirm-cash')),
      findsOneWidget,
    );

    expect(service.calls, 1);
    expect(service.confirmations.single, isNull);

    // The second PUT requires a separate user action.
    service.pending = Completer<Map<String, dynamic>>();

    await tester.tap(
      find.byKey(const ValueKey('activity-update-confirm-cash')),
    );
    await tester.pump();

    expect(service.calls, 2);
    expect(service.confirmations.length, 2);

    expect(service.confirmations[1]!.toJson(), {
      'confirmNegativeBalance': true,
      'cashRevisions': {activityId: 7},
    });

    service.pending!.complete({'id': activityId});
    await tester.pumpAndSettle();

    expect(find.text('Activity updated successfully.'), findsOneWidget);

    expect(service.calls, 2);
  });

  testWidgets('invalid Cash challenge never authorizes another PUT', (
    tester,
  ) async {
    final service = FakeUpdateService();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    service.pending = Completer<Map<String, dynamic>>();

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pump();

    service.pending!.completeError(
      const ActivityWriteException(
        'Invalid challenge',
        statusCode: 409,
        code: 'CASH_CONFIRMATION_REQUIRED',
        details: {
          'code': 'CASH_CONFIRMATION_REQUIRED',
          'accountId': 'invalid',
          'revision': -1,
          'negativeBalanceDate': 'invalid',
        },
      ),
    );

    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(
      find.byKey(const ValueKey('activity-update-confirm-cash')),
      findsNothing,
    );
  });

  testWidgets('unknown PUT outcome never retries automatically', (
    tester,
  ) async {
    final service = FakeUpdateService();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    service.pending = Completer<Map<String, dynamic>>();

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pump();

    service.pending!.completeError(
      const ActivityWriteOutcomeUnknownException(
        'Request timed out. Check the activity list.',
      ),
    );

    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-update-save')), findsNothing);
  });

  testWidgets('Done returns updated after verified PUT', (tester) async {
    final service = FakeUpdateService();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    await tester.tap(find.byKey(const ValueKey('activity-update-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('activity-update-done')), findsOneWidget);
  });
}
