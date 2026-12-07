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
  testWidgets('expired lease hides completed state', (tester) async {
    final lease = ActivitySessionLease();
    final coordinator = ActivityCreateCoordinator(
      () async => {'id': 'created'},
    );

    await coordinator.submit();
    lease.invalidate();

    await tester.pumpWidget(_app(lease: lease, coordinator: coordinator));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-create-session-expired')),
      findsOneWidget,
    );
    expect(find.text('Activity created successfully.'), findsNothing);
    expect(find.text('Save activity'), findsNothing);
  });

  testWidgets('expired lease hides uncertain outcome', (tester) async {
    final lease = ActivitySessionLease();
    final coordinator = ActivityCreateCoordinator(() async {
      throw const ActivityWriteOutcomeUnknownException('Timeout');
    });

    await coordinator.submit();
    lease.invalidate();

    await tester.pumpWidget(_app(lease: lease, coordinator: coordinator));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-create-session-expired')),
      findsOneWidget,
    );
    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsNothing,
    );
  });

  testWidgets('missing lease remains read-only preview', (tester) async {
    final coordinator = ActivityCreateCoordinator(
      () async => {'id': 'created'},
    );

    await tester.pumpWidget(_app(lease: null, coordinator: coordinator));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-create-session-expired')),
      findsNothing,
    );
    expect(
      find.text('Activity validated. Saving is not enabled yet.'),
      findsOneWidget,
    );
    expect(find.text('Save activity'), findsNothing);
  });

  testWidgets('replaced lease ignores old async completion', (tester) async {
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();

    final oldCoordinator = ActivityCreateCoordinator(() => pending.future);

    final operation = oldCoordinator.submit();

    await tester.pumpWidget(_app(lease: oldLease, coordinator: oldCoordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final observed = state.observeOperation(operation);
    await tester.pump();

    oldLease.invalidate();

    final newCoordinator = ActivityCreateCoordinator(() async => {'id': 'new'});

    await tester.pumpWidget(_app(lease: newLease, coordinator: newCoordinator));

    pending.complete({'id': 'old'});
    await observed;
    await tester.pump();

    expect(newLease.isValid, isTrue);
    expect(oldLease.isValid, isFalse);
    expect(find.text('Activity created successfully.'), findsNothing);
    expect(
      find.byKey(const ValueKey('activity-create-session-expired')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
