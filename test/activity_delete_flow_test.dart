import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_delete_flow.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/activity_models.dart';

const activityId = '11111111-2222-4333-8444-555555555555';
const accountId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';

class FakeDeleteService extends ActivityManagementService {
  int calls = 0;
  final confirmations = <CashWriteConfirmation?>[];
  final pendingRequests = <Completer<Map<String, dynamic>>>[];

  bool queueRequests = false;
  Map<String, dynamic> response = {'id': activityId};
  Object? error;

  @override
  Future<Map<String, dynamic>> delete({
    required String serverUrl,
    required String jwt,
    required String activityId,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) {
    calls++;
    confirmations.add(confirmation);

    if (isSessionValid?.call() == false) {
      return Future.error(StateError('Session expired'));
    }

    if (queueRequests) {
      final pending = Completer<Map<String, dynamic>>();
      pendingRequests.add(pending);
      return pending.future;
    }

    if (error != null) {
      return Future.error(error!);
    }

    return Future.value(response);
  }
}

Future<void> mountFlow(
  WidgetTester tester, {
  required FakeDeleteService service,
  required ActivitySessionLease lease,
  ActivityBackendCapabilities capabilities =
      ActivityBackendCapabilities.standard,
}) async {
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1;

  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityDeleteFlow(
        activityId: activityId,
        serverUrl: 'https://example.test',
        jwt: 'test-token',
        sessionLease: lease,
        service: service,
        capabilities: capabilities,
        activityLabel: 'VWCE.MI - BUY',
      ),
    ),
  );

  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pending DELETE blocks back navigation until completion', (
    tester,
  ) async {
    final service = FakeDeleteService()..queueRequests = true;
    final lease = ActivitySessionLease();
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) => ActivityDeleteFlow(
                      activityId: activityId,
                      serverUrl: 'https://example.test',
                      jwt: 'test-token',
                      sessionLease: lease,
                      service: service,
                    ),
                  ),
                );
              },
              child: const Text('Open delete'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pump();
    await tester.pageBack();
    await tester.pump();
    expect(find.text('Deleting activity. Please wait.'), findsOneWidget);
    expect(service.calls, 1);
    expect(result, isNull);
    service.pendingRequests.single.complete({'id': activityId});
    await tester.pumpAndSettle();
    expect(find.text('Activity deleted successfully.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-delete-done')));
    await tester.pumpAndSettle();
    expect(find.text('Open delete'), findsOneWidget);
    expect(result, 'deleted');
    expect(service.calls, 1);
  });

  testWidgets('DELETE preview displays original financial values', (
    tester,
  ) async {
    final service = FakeDeleteService();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityDeleteFlow(
          activityId: activityId,
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          sessionLease: ActivitySessionLease(),
          service: service,
          activity: PortfolioActivity(
            id: activityId,
            date: DateTime.utc(2026, 11, 28),
            type: 'BUY',
            name: 'Portfolio ETF',
            symbol: 'VWCE.MI',
            currency: 'EUR',
            quantity: 3.125,
            unitPrice: 99.123456,
            fee: 1.25,
            tax: 0.75,
            value: 309.76,
            accountName: 'Brokerage',
            comment: 'Original purchase',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-delete-preview')),
      findsOneWidget,
    );

    expect(find.text('Portfolio ETF'), findsOneWidget);
    expect(find.text('VWCE.MI'), findsOneWidget);
    expect(find.text('BUY'), findsOneWidget);
    expect(find.text('11/28/2026'), findsOneWidget);
    expect(find.text('3.125'), findsOneWidget);
    expect(find.text('99.1235 EUR'), findsOneWidget);
    expect(find.text('1.25 EUR'), findsOneWidget);
    expect(find.text('0.75 EUR'), findsOneWidget);
    expect(find.text('Brokerage'), findsOneWidget);
    expect(find.text('Original purchase'), findsOneWidget);
    expect(find.text('309.76 EUR'), findsOneWidget);

    expect(service.calls, 0);

    final confirm = find.byKey(const ValueKey('activity-delete-confirm'));

    await tester.scrollUntilVisible(
      confirm,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(confirm, findsOneWidget);

    final back = find.byKey(const ValueKey('activity-delete-back'));

    await tester.ensureVisible(back);
    await tester.pumpAndSettle();

    expect(back, findsOneWidget);
    expect(tester.widget<OutlinedButton>(back).onPressed, isNotNull);
    expect(tester.getTopLeft(back).dy, lessThan(tester.getTopLeft(confirm).dy));
    expect(service.calls, 0);
  });

  testWidgets('DELETE preview tolerates missing optional fields', (
    tester,
  ) async {
    final service = FakeDeleteService();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityDeleteFlow(
          activityId: activityId,
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          sessionLease: ActivitySessionLease(),
          service: service,
          activity: PortfolioActivity(
            id: activityId,
            date: DateTime.utc(2026, 11, 28),
            type: 'FEE',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('FEE'), findsWidgets);
    expect(find.text('11/28/2026'), findsOneWidget);
    expect(find.text('Quantity'), findsNothing);
    expect(find.text('Unit price'), findsNothing);
    expect(find.text('Activity value'), findsNothing);
    expect(service.calls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DELETE preview supports Cash without an asset', (tester) async {
    final service = FakeDeleteService();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityDeleteFlow(
          activityId: activityId,
          serverUrl: 'https://example.test',
          jwt: 'test-token',
          sessionLease: ActivitySessionLease(),
          service: service,
          activity: PortfolioActivity(
            id: activityId,
            date: DateTime.utc(2026, 11, 28),
            type: 'DEPOSIT',
            currency: 'USD',
            quantity: 100.5,
            value: 100.5,
            accountName: 'Cash Account',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-delete-preview')),
      findsOneWidget,
    );
    expect(
      find.text(
        AppLocalizations.of(tester.element(find.byType(ActivityDeleteFlow)))!
            .cashDeposit,
      ),
      findsWidgets,
    );
    expect(find.text('100.5'), findsOneWidget);
    expect(find.text('100.50 USD'), findsOneWidget);
    expect(find.text('Cash Account'), findsOneWidget);
    expect(service.calls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DELETE requires explicit confirmation', (tester) async {
    final service = FakeDeleteService();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    expect(service.calls, 0);
    expect(find.text('VWCE.MI - BUY'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('activity-delete-confirm')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(find.text('Activity deleted successfully.'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-delete-done')), findsOneWidget);
  });

  testWidgets('pending DELETE cannot be submitted twice', (tester) async {
    final service = FakeDeleteService()..queueRequests = true;
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pump();

    expect(service.calls, 1);
    expect(find.byKey(const ValueKey('activity-delete-confirm')), findsNothing);

    service.pendingRequests.single.complete({'id': activityId});
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(find.text('Activity deleted successfully.'), findsOneWidget);
  });

  testWidgets('expired session prevents DELETE', (tester) async {
    final service = FakeDeleteService();
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    lease.invalidate();
    await tester.pumpAndSettle();

    expect(
      find.text('Session expired. Return to the connection screen.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-delete-confirm')), findsNothing);
    expect(service.calls, 0);
  });

  testWidgets('unexpected response identity is outcome unknown', (
    tester,
  ) async {
    final service = FakeDeleteService()..response = {'id': 'another-activity'};
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-delete-done')), findsNothing);
  });

  testWidgets('Cash NG requires a second explicit confirmation', (
    tester,
  ) async {
    final service = FakeDeleteService();
    final lease = ActivitySessionLease();

    service.error = const ActivityWriteException(
      'Cash confirmation required',
      statusCode: 409,
      code: 'CASH_CONFIRMATION_REQUIRED',
      details: {
        'code': 'CASH_CONFIRMATION_REQUIRED',
        'accountId': accountId,
        'revision': 7,
        'negativeBalanceDate': '2026-11-28',
      },
    );

    await mountFlow(
      tester,
      service: service,
      lease: lease,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
    );

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(service.confirmations.single, isNull);
    expect(
      find.byKey(const ValueKey('activity-delete-confirm-cash')),
      findsOneWidget,
    );

    service.error = null;

    await tester.tap(
      find.byKey(const ValueKey('activity-delete-confirm-cash')),
    );
    await tester.pumpAndSettle();

    expect(service.calls, 2);
    expect(service.confirmations[1]!.toJson(), {
      'confirmNegativeBalance': true,
      'cashRevisions': {accountId: 7},
    });
    expect(find.text('Activity deleted successfully.'), findsOneWidget);
  });

  testWidgets('invalid Cash challenge never enables second DELETE', (
    tester,
  ) async {
    final service = FakeDeleteService();
    final lease = ActivitySessionLease();

    service.error = const ActivityWriteException(
      'Invalid challenge',
      statusCode: 409,
      code: 'CASH_CONFIRMATION_REQUIRED',
      details: {
        'accountId': accountId,
        'revision': -1,
        'negativeBalanceDate': 'invalid',
      },
    );

    await mountFlow(
      tester,
      service: service,
      lease: lease,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
    );

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(
      find.byKey(const ValueKey('activity-delete-confirm-cash')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('activity-delete-confirm')), findsNothing);
  });

  testWidgets('unknown DELETE outcome never retries automatically', (
    tester,
  ) async {
    final service = FakeDeleteService()
      ..error = const ActivityWriteOutcomeUnknownException(
        'Request timed out. Check the activity list.',
      );
    final lease = ActivitySessionLease();

    await mountFlow(tester, service: service, lease: lease);

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-delete-confirm')), findsNothing);
    expect(find.byKey(const ValueKey('activity-delete-done')), findsNothing);
  });

  testWidgets('stale DELETE cannot overwrite replacement session', (
    tester,
  ) async {
    final service = FakeDeleteService()..queueRequests = true;
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();

    final key = GlobalKey<ActivityDeleteFlowState>();

    Widget app(ActivitySessionLease lease) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityDeleteFlow(
        key: key,
        activityId: activityId,
        serverUrl: 'https://example.test',
        jwt: 'test-token',
        sessionLease: lease,
        service: service,
      ),
    );

    await tester.pumpWidget(app(oldLease));

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pump();

    expect(service.calls, 1);

    await tester.pumpWidget(app(newLease));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-delete-confirm')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('activity-delete-confirm')));
    await tester.pump();

    expect(service.calls, 2);

    service.pendingRequests[0].complete({'id': activityId});
    await tester.pump();

    expect(key.currentState!.status, ActivityDeleteStatus.deleting);

    service.pendingRequests[1].complete({'id': activityId});
    await tester.pumpAndSettle();

    expect(service.calls, 2);
    expect(key.currentState!.status, ActivityDeleteStatus.completed);
  });
}
