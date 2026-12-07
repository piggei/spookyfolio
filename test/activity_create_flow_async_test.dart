import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_session_lease.dart';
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

ActivityCreateCoordinator _coordinator(
  Completer<Map<String, dynamic>> pending,
) => ActivityCreateCoordinator(() => pending.future);

void main() {
  testWidgets('valid session updates UI after completion', (tester) async {
    final lease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();
    final coordinator = _coordinator(pending);
    final operation = coordinator.submit();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateFlow(
          request: _request,
          sessionLease: lease,
          coordinator: coordinator,
        ),
      ),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final observed = state.observeOperation(operation);
    await tester.pump();

    expect(find.text('Saving activity. Please wait.'), findsOneWidget);

    pending.complete({'id': 'created'});
    await observed;
    await tester.pump();

    expect(find.text('Activity created successfully.'), findsOneWidget);
  });

  testWidgets('invalidated lease ignores late completion', (tester) async {
    final lease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();
    final coordinator = _coordinator(pending);
    final operation = coordinator.submit();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateFlow(
          request: _request,
          sessionLease: lease,
          coordinator: coordinator,
        ),
      ),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final observed = state.observeOperation(operation);
    await tester.pump();

    lease.invalidate();
    pending.complete({'id': 'created'});

    await observed;
    await tester.pump();

    expect(find.text('Activity created successfully.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposed Flow ignores late completion', (tester) async {
    final lease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();
    final coordinator = _coordinator(pending);
    final operation = coordinator.submit();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateFlow(
          request: _request,
          sessionLease: lease,
          coordinator: coordinator,
        ),
      ),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final observed = state.observeOperation(operation);

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: Scaffold(body: Text('New session')),
      ),
    );

    pending.complete({'id': 'created'});
    await observed;
    await tester.pump();

    expect(find.text('New session'), findsOneWidget);
    expect(find.text('Activity created successfully.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('replaced coordinator ignores old completion', (tester) async {
    final lease = ActivitySessionLease();
    final oldPending = Completer<Map<String, dynamic>>();
    final oldCoordinator = _coordinator(oldPending);
    final oldOperation = oldCoordinator.submit();

    Widget app(ActivityCreateCoordinator coordinator) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityCreateFlow(
        request: _request,
        sessionLease: lease,
        coordinator: coordinator,
      ),
    );

    await tester.pumpWidget(app(oldCoordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final observed = state.observeOperation(oldOperation);

    final newCoordinator = ActivityCreateCoordinator(() async => {'id': 'new'});

    await tester.pumpWidget(app(newCoordinator));

    oldPending.complete({'id': 'old'});
    await observed;
    await tester.pump();

    expect(find.text('Activity created successfully.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
