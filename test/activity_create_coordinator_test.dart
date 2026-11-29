import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_write_client.dart';

void main() {
  test('successful CREATE completes exactly once', () async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      return {'id': 'created'};
    });

    expect(coordinator.status, ActivityCreateStatus.idle);

    expect(await coordinator.submit(), ActivityCreateStatus.completed);

    expect(coordinator.result?['id'], 'created');

    expect(await coordinator.submit(), ActivityCreateStatus.completed);

    expect(calls, 1);
  });

  test('concurrent submissions execute only one operation', () async {
    var calls = 0;
    final pending = Completer<Map<String, dynamic>>();

    final coordinator = ActivityCreateCoordinator(() {
      calls++;
      return pending.future;
    });

    final first = coordinator.submit();
    final second = coordinator.submit();

    expect(coordinator.status, ActivityCreateStatus.submitting);
    expect(await second, ActivityCreateStatus.submitting);
    expect(calls, 1);

    pending.complete({'id': 'created'});

    expect(await first, ActivityCreateStatus.completed);
    expect(calls, 1);
  });

  test('HTTP 403 is a definitive failure without retry', () async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const ActivityWriteException('Forbidden', statusCode: 403);
    });

    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(calls, 1);
  });

  test('HTTP 500 is treated as unknown outcome', () async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const ActivityWriteException(
        'Internal server error',
        statusCode: 500,
      );
    });

    expect(await coordinator.submit(), ActivityCreateStatus.outcomeUnknown);

    expect(await coordinator.submit(), ActivityCreateStatus.outcomeUnknown);

    expect(calls, 1);
  });

  test('transport uncertainty blocks further submissions', () async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const ActivityWriteOutcomeUnknownException(
        'Connection interrupted',
      );
    });

    expect(await coordinator.submit(), ActivityCreateStatus.outcomeUnknown);

    expect(await coordinator.submit(), ActivityCreateStatus.outcomeUnknown);

    expect(calls, 1);
  });

  test('valid Cash challenge requires explicit confirmation', () async {
    var calls = 0;
    const account = '11111111-2222-3333-4444-555555555555';

    final coordinator = ActivityCreateCoordinator(
      () async {
        calls++;
        throw const ActivityWriteException(
          'Confirm negative balance',
          statusCode: 409,
          code: 'CASH_CONFIRMATION_REQUIRED',
          details: {
            'accountId': account,
            'revision': 7,
            'negativeBalanceDate': '2026-11-28',
          },
        );
      },
      accountId: account,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      confirmOperation: (_) async {
        throw StateError('Confirmation must not run automatically');
      },
    );

    expect(
      await coordinator.submit(),
      ActivityCreateStatus.cashConfirmationRequired,
    );

    expect(coordinator.cashChallenge, {
      'accountId': account,
      'revision': 7,
      'negativeBalanceDate': '2026-11-28',
    });

    expect(
      await coordinator.submit(),
      ActivityCreateStatus.cashConfirmationRequired,
    );

    expect(calls, 1);
  });

  test('generic HTTP 409 is not a Cash confirmation', () async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const ActivityWriteException('Conflict', statusCode: 409);
    });

    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(coordinator.cashChallenge, isNull);
    expect(calls, 1);
  });

  test('invalid local payload fails without retry', () async {
    var calls = 0;

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw const FormatException('Invalid amount');
    });

    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(calls, 1);
  });
}
