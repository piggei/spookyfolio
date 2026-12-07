import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';

const _request = ActivityWriteRequest(
  type: 'FEE',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'Stamp duty',
  dataSource: 'MANUAL',
  quantity: '0',
  unitPrice: '0',
  fee: '2.50',
);

Widget _app({
  required ActivitySessionLease lease,
  required ActivityCreateCoordinator coordinator,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: ActivityCreateFlow(
    request: _request,
    sessionLease: lease,
    coordinator: coordinator,
  ),
);

void main() {
  testWidgets('completed draft cannot restart with another coordinator', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    var firstCalls = 0;
    var secondCalls = 0;

    final firstCoordinator = ActivityCreateCoordinator(() async {
      firstCalls++;
      return {'id': 'first'};
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: firstCoordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(state.createAttempted, isTrue);

    final secondCoordinator = ActivityCreateCoordinator(() async {
      secondCalls++;
      return {'id': 'second'};
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: secondCoordinator));

    expect(await state.submitCreate(), isFalse);
    expect(firstCalls, 1);
    expect(secondCalls, 0);
  });

  testWidgets('failed draft remains consumed after coordinator replacement', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    var calls = 0;

    final failedCoordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const ActivityWriteException('Forbidden', statusCode: 403);
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: failedCoordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(failedCoordinator.status, ActivityCreateStatus.failed);

    final replacement = ActivityCreateCoordinator(() async {
      calls++;
      return {'id': 'unexpected'};
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: replacement));

    expect(await state.submitCreate(), isFalse);
    expect(calls, 1);
  });

  testWidgets('in-flight CREATE survives coordinator replacement', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();
    var secondCalls = 0;

    final firstCoordinator = ActivityCreateCoordinator(() => pending.future);

    await tester.pumpWidget(_app(lease: lease, coordinator: firstCoordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final first = state.submitCreate();

    final replacement = ActivityCreateCoordinator(() async {
      secondCalls++;
      return {'id': 'second'};
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: replacement));

    expect(await state.submitCreate(), isFalse);
    expect(state.writeInProgress, isTrue);

    pending.complete({'id': 'first'});
    expect(await first, isTrue);

    expect(state.writeInProgress, isFalse);
    expect(state.createAttempted, isTrue);
    expect(await state.submitCreate(), isFalse);
    expect(secondCalls, 0);
  });

  testWidgets('uncertain draft cannot restart after replacement', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    var calls = 0;

    final firstCoordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const ActivityWriteOutcomeUnknownException('Timeout');
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: firstCoordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(firstCoordinator.status, ActivityCreateStatus.outcomeUnknown);

    final replacement = ActivityCreateCoordinator(() async {
      calls++;
      return {'id': 'unexpected'};
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: replacement));

    expect(await state.submitCreate(), isFalse);
    expect(calls, 1);
  });
}
