import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';

const _account = '11111111-2222-3333-4444-555555555555';

const _request = ActivityWriteRequest(
  type: 'FEE',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'Stamp duty',
  dataSource: 'MANUAL',
  quantity: '0',
  unitPrice: '0',
  fee: '2.50',
  accountId: _account,
);

const _challenge = ActivityWriteException(
  'Confirm negative balance',
  statusCode: 409,
  code: 'CASH_CONFIRMATION_REQUIRED',
  details: {
    'accountId': _account,
    'revision': 7,
    'negativeBalanceDate': '2026-11-28',
  },
);

Widget _app(
  ActivitySessionLease lease,
  ActivityCreateCoordinator coordinator,
) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: ActivityCreateFlow(
    request: _request,
    sessionLease: lease,
    coordinator: coordinator,
  ),
);

void main() {
  testWidgets('idle Flow has no navigation result', (tester) async {
    final coordinator = ActivityCreateCoordinator(
      () async => {'id': 'created'},
    );

    await tester.pumpWidget(_app(ActivitySessionLease(), coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(state.navigationResult, isNull);
  });

  testWidgets('completed CREATE returns created', (tester) async {
    final coordinator = ActivityCreateCoordinator(
      () async => {'id': 'created'},
    );

    await tester.pumpWidget(_app(ActivitySessionLease(), coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.completed);
    expect(state.navigationResult, ActivityEditorResult.created);
  });

  testWidgets('failed CREATE has no navigation result', (tester) async {
    final coordinator = ActivityCreateCoordinator(
      () async =>
          throw const ActivityWriteException('Forbidden', statusCode: 403),
    );

    await tester.pumpWidget(_app(ActivitySessionLease(), coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.failed);
    expect(state.navigationResult, isNull);
  });

  testWidgets('uncertain CREATE has no navigation result', (tester) async {
    final coordinator = ActivityCreateCoordinator(
      () async => throw const ActivityWriteOutcomeUnknownException('Timeout'),
    );

    await tester.pumpWidget(_app(ActivitySessionLease(), coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.outcomeUnknown);
    expect(state.navigationResult, isNull);
  });

  testWidgets('Cash challenge has no result before confirmation', (
    tester,
  ) async {
    final coordinator = ActivityCreateCoordinator(
      () async => throw _challenge,
      accountId: _account,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      confirmOperation: (_) async => {'id': 'created'},
    );

    await tester.pumpWidget(_app(ActivitySessionLease(), coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.cashConfirmationRequired);
    expect(state.navigationResult, isNull);

    expect(await state.confirmCash(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.completed);
    expect(state.navigationResult, ActivityEditorResult.created);
  });

  testWidgets('invalidated lease suppresses completed result', (tester) async {
    final lease = ActivitySessionLease();
    final coordinator = ActivityCreateCoordinator(
      () async => {'id': 'created'},
    );

    await tester.pumpWidget(_app(lease, coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(state.navigationResult, ActivityEditorResult.created);

    lease.invalidate();

    expect(state.navigationResult, isNull);
  });

  testWidgets('replaced coordinator cannot return old CREATE result', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    final original = ActivityCreateCoordinator(() async => {'id': 'first'});

    await tester.pumpWidget(_app(lease, original));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(state.navigationResult, ActivityEditorResult.created);

    final replacement = ActivityCreateCoordinator(() async => {'id': 'second'});

    await tester.pumpWidget(_app(lease, replacement));

    expect(state.navigationResult, isNull);
  });
}
