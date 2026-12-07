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
  required ActivitySessionLease? lease,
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
  testWidgets('concurrent operations invoke coordinator only once', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() {
      calls++;
      return pending.future;
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final first = state.submitCreate();
    final second = await state.submitCreate();

    expect(second, isFalse);
    expect(state.writeInProgress, isTrue);
    expect(calls, 1);

    pending.complete({'id': 'created'});
    expect(await first, isTrue);
    expect(state.writeInProgress, isFalse);
  });

  testWidgets('coordinator replacement retains active write lock', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();
    var oldCalls = 0;
    var newCalls = 0;

    final oldCoordinator = ActivityCreateCoordinator(() {
      oldCalls++;
      return pending.future;
    });

    final newCoordinator = ActivityCreateCoordinator(() async {
      newCalls++;
      return {'id': 'new'};
    });

    await tester.pumpWidget(_app(lease: lease, coordinator: oldCoordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final first = state.submitCreate();

    await tester.pumpWidget(_app(lease: lease, coordinator: newCoordinator));

    expect(await state.submitCreate(), isFalse);

    expect(oldCalls, 1);
    expect(newCalls, 0);

    pending.complete({'id': 'old'});
    await first;

    expect(state.writeInProgress, isFalse);
  });

  testWidgets('invalid or missing lease prevents invocation', (tester) async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      return {'id': 'created'};
    });

    await tester.pumpWidget(_app(lease: null, coordinator: coordinator));

    var state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isFalse);

    final expired = ActivitySessionLease()..invalidate();

    await tester.pumpWidget(_app(lease: expired, coordinator: coordinator));

    state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isFalse);
    expect(calls, 0);
  });

  testWidgets('write lock releases after successful completion', (
    tester,
  ) async {
    final coordinator = ActivityCreateCoordinator(
      () async => {'id': 'created'},
    );

    await tester.pumpWidget(
      _app(lease: ActivitySessionLease(), coordinator: coordinator),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(state.writeInProgress, isFalse);
    expect(coordinator.status, ActivityCreateStatus.completed);
  });

  testWidgets('completed CREATE cannot be submitted again', (tester) async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      return {'id': 'created'};
    });

    await tester.pumpWidget(
      _app(lease: ActivitySessionLease(), coordinator: coordinator),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.completed);
    expect(state.writeInProgress, isFalse);

    expect(await state.submitCreate(), isFalse);
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uncertain outcome does not trigger automatic retry', (
    tester,
  ) async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const ActivityWriteOutcomeUnknownException('Timeout');
    });

    await tester.pumpWidget(
      _app(lease: ActivitySessionLease(), coordinator: coordinator),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.outcomeUnknown);
    expect(calls, 1);

    // Flow must reject another CREATE after an uncertain outcome.
    expect(await state.submitCreate(), isFalse);
    expect(calls, 1);
  });
}
