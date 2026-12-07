import 'package:spookyfolio/app_localization_delegates.dart';

import 'support/ui_layout_checks.dart' show revealReviewControl;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_models.dart';

void main() {
  testWidgets('Android Back cannot dismiss an in-flight CREATE', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    var writes = 0;

    final coordinator = ActivityCreateCoordinator(() {
      writes++;
      return pending.future;
    });

    final lease = ActivitySessionLease();
    final flowKey = GlobalKey<ActivityCreateFlowState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ActivityCreateFlow(
                      key: flowKey,
                      request: ActivityWriteRequest(
                        type: 'BUY',
                        date: '2026-11-29',
                        currency: 'EUR',
                        symbol: 'VWCE.MI',
                        dataSource: 'YAHOO',
                        quantity: '1',
                        unitPrice: '100',
                        fee: '0',
                      ),
                      sessionLease: lease,
                      coordinator: coordinator,
                    ),
                  ),
                ),
                child: const Text('Open review'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open review'));
    await tester.pumpAndSettle();

    final state = flowKey.currentState!;
    final operation = state.submitCreate();

    await tester.pump();

    expect(writes, 1);
    expect(state.writeInProgress, isTrue);
    expect(
      tester
          .widget<PopScope<ActivityEditorResult>>(
            find.byType(PopScope<ActivityEditorResult>),
          )
          .canPop,
      isFalse,
    );

    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(find.byType(ActivityCreateFlow), findsOneWidget);
    expect(writes, 1);

    pending.complete({'id': 'created'});
    await operation;
    await tester.pumpAndSettle();

    expect(state.writeInProgress, isFalse);
    expect(state.navigationResult, ActivityEditorResult.created);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ActivityCreateFlow), findsNothing);
    expect(writes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android Back cannot dismiss an in-flight Cash confirmation', (
    tester,
  ) async {
    const accountId = '11111111-2222-3333-4444-555555555555';

    final pending = Completer<Map<String, dynamic>>();
    var creates = 0;
    var confirmations = 0;

    final coordinator = ActivityCreateCoordinator(
      () async {
        creates++;
        throw const ActivityWriteException(
          'Cash confirmation required',
          statusCode: 409,
          code: 'CASH_CONFIRMATION_REQUIRED',
          details: {
            'accountId': accountId,
            'revision': 7,
            'negativeBalanceDate': '2026-11-29',
          },
        );
      },
      accountId: accountId,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      confirmOperation: (confirmation) {
        confirmations++;
        expect(confirmation.accountId, accountId);
        expect(confirmation.revision, 7);
        return pending.future;
      },
    );

    final lease = ActivitySessionLease();
    final flowKey = GlobalKey<ActivityCreateFlowState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ActivityCreateFlow(
                      key: flowKey,
                      request: ActivityWriteRequest(
                        type: 'BUY',
                        date: '2026-11-29',
                        currency: 'EUR',
                        symbol: 'VWCE.MI',
                        dataSource: 'YAHOO',
                        accountId: accountId,
                        quantity: '1',
                        unitPrice: '100',
                        fee: '0',
                      ),
                      sessionLease: lease,
                      coordinator: coordinator,
                    ),
                  ),
                ),
                child: const Text('Open review'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open review'));
    await tester.pumpAndSettle();

    final state = flowKey.currentState!;

    expect(await state.submitCreate(), isTrue);
    await tester.pumpAndSettle();

    expect(creates, 1);
    expect(confirmations, 0);
    expect(coordinator.status, ActivityCreateStatus.cashConfirmationRequired);

    final operation = state.confirmCash();
    await tester.pump();

    expect(confirmations, 1);
    expect(state.writeInProgress, isTrue);
    expect(coordinator.status, ActivityCreateStatus.submitting);

    expect(
      tester
          .widget<PopScope<ActivityEditorResult>>(
            find.byType(PopScope<ActivityEditorResult>),
          )
          .canPop,
      isFalse,
    );

    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(find.byType(ActivityCreateFlow), findsOneWidget);
    expect(creates, 1);
    expect(confirmations, 1);

    // A second confirmation must never start another operation.
    expect(await state.confirmCash(), isFalse);
    expect(confirmations, 1);

    pending.complete({'id': 'created'});
    expect(await operation, isTrue);
    await tester.pumpAndSettle();

    expect(coordinator.status, ActivityCreateStatus.completed);
    expect(state.writeInProgress, isFalse);
    expect(state.navigationResult, ActivityEditorResult.created);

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
    expect(creates, 1);
    expect(confirmations, 1);
    expect(tester.takeException(), isNull);
  });
}
