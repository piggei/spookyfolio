import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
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

ActivityCreateCoordinator _coordinator({
  required void Function() onCreate,
  required void Function() onConfirm,
}) => ActivityCreateCoordinator(
  () async {
    onCreate();
    throw const ActivityWriteException(
      'Confirm negative balance',
      statusCode: 409,
      code: 'CASH_CONFIRMATION_REQUIRED',
      details: {
        'accountId': _account,
        'revision': 7,
        'negativeBalanceDate': '2026-11-28',
      },
    );
  },
  accountId: _account,
  capabilities: ActivityBackendCapabilities.ghostfolioNg,
  confirmOperation: (_) async {
    onConfirm();
    return {'id': 'created'};
  },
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
  testWidgets('Cash confirmation uses original CREATE coordinator', (
    tester,
  ) async {
    var creates = 0;
    var confirmations = 0;

    final coordinator = _coordinator(
      onCreate: () => creates++,
      onConfirm: () => confirmations++,
    );

    await tester.pumpWidget(
      _app(lease: ActivitySessionLease(), coordinator: coordinator),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.cashConfirmationRequired);

    expect(await state.confirmCash(), isTrue);
    expect(coordinator.status, ActivityCreateStatus.completed);

    expect(await state.confirmCash(), isFalse);
    expect(await state.submitCreate(), isFalse);

    expect(creates, 1);
    expect(confirmations, 1);
  });

  testWidgets('Cash confirmation without CREATE is rejected', (tester) async {
    var confirmations = 0;

    final coordinator = _coordinator(
      onCreate: () {},
      onConfirm: () => confirmations++,
    );

    await coordinator.submit();

    await tester.pumpWidget(
      _app(lease: ActivitySessionLease(), coordinator: coordinator),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.confirmCash(), isFalse);
    expect(confirmations, 0);
  });

  testWidgets('replacement coordinator cannot confirm old Cash challenge', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    var confirmations = 0;

    final original = _coordinator(
      onCreate: () {},
      onConfirm: () => confirmations++,
    );

    await tester.pumpWidget(_app(lease: lease, coordinator: original));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);

    final replacement = _coordinator(
      onCreate: () {},
      onConfirm: () => confirmations++,
    );

    await replacement.submit();

    await tester.pumpWidget(_app(lease: lease, coordinator: replacement));

    expect(await state.confirmCash(), isFalse);
    expect(confirmations, 0);
  });

  testWidgets('expired lease prevents Cash confirmation', (tester) async {
    final lease = ActivitySessionLease();
    var confirmations = 0;

    final coordinator = _coordinator(
      onCreate: () {},
      onConfirm: () => confirmations++,
    );

    await tester.pumpWidget(_app(lease: lease, coordinator: coordinator));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(await state.submitCreate(), isTrue);

    lease.invalidate();

    expect(await state.confirmCash(), isFalse);
    expect(confirmations, 0);
  });
}
