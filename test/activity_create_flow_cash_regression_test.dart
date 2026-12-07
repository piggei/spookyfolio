import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';

const account = '11111111-2222-3333-4444-555555555555';

const request = ActivityWriteRequest(
  type: 'FEE',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'Stamp duty',
  dataSource: 'MANUAL',
  quantity: '0',
  unitPrice: '0',
  fee: '2.50',
  accountId: account,
);

const challenge = ActivityWriteException(
  'Confirm negative balance',
  statusCode: 409,
  code: 'CASH_CONFIRMATION_REQUIRED',
  details: {
    'accountId': account,
    'revision': 7,
    'negativeBalanceDate': '2026-11-28',
  },
);

ActivityCreateCoordinator coordinator(
  Future<Map<String, dynamic>> Function(CashWriteConfirmation) confirm,
) => ActivityCreateCoordinator(
  () async => throw challenge,
  accountId: account,
  capabilities: ActivityBackendCapabilities.ghostfolioNg,
  confirmOperation: confirm,
);

Widget app(ActivitySessionLease lease, ActivityCreateCoordinator coordinator) =>
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityCreateFlow(
        request: request,
        sessionLease: lease,
        coordinator: coordinator,
      ),
    );

void main() {
  testWidgets('second Cash conflict cannot trigger a third operation', (
    tester,
  ) async {
    var confirmations = 0;

    final c = coordinator((_) async {
      confirmations++;
      throw challenge;
    });

    await tester.pumpWidget(app(ActivitySessionLease(), c));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(c.status, ActivityCreateStatus.cashConfirmationRequired);

    expect(await state.confirmCash(), isTrue);
    expect(c.status, ActivityCreateStatus.failed);

    expect(await state.confirmCash(), isFalse);
    expect(await state.submitCreate(), isFalse);
    expect(confirmations, 1);
  });

  testWidgets('concurrent Cash confirmations invoke operation once', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    var confirmations = 0;

    final c = coordinator((_) {
      confirmations++;
      return pending.future;
    });

    await tester.pumpWidget(app(ActivitySessionLease(), c));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);

    final first = state.confirmCash();
    final second = await state.confirmCash();

    expect(second, isFalse);
    expect(state.writeInProgress, isTrue);
    expect(confirmations, 1);

    pending.complete({'id': 'created'});
    expect(await first, isTrue);

    expect(c.status, ActivityCreateStatus.completed);
    expect(state.writeInProgress, isFalse);
    expect(await state.confirmCash(), isFalse);
  });

  testWidgets('late Cash completion after logout does not update UI', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    final pending = Completer<Map<String, dynamic>>();

    final c = coordinator((_) => pending.future);

    await tester.pumpWidget(app(lease, c));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);

    final confirmation = state.confirmCash();
    await tester.pump();

    expect(c.status, ActivityCreateStatus.submitting);

    lease.invalidate();

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: Scaffold(body: Text('Connection screen')),
      ),
    );

    pending.complete({'id': 'created'});
    expect(await confirmation, isTrue);

    await tester.pump();

    expect(find.text('Connection screen'), findsOneWidget);
    expect(find.text('Activity created successfully.'), findsNothing);
    expect(find.byType(ActivityCreateFlow), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
