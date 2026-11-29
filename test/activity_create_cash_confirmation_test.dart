import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';

const _account = '11111111-2222-3333-4444-555555555555';
const _otherAccount = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

ActivityWriteException _challenge({
  String accountId = _account,
  int revision = 7,
}) {
  return ActivityWriteException(
    'Confirm negative cash balance',
    statusCode: 409,
    code: 'CASH_CONFIRMATION_REQUIRED',
    details: {
      'accountId': accountId,
      'revision': revision,
      'negativeBalanceDate': '2026-11-28',
    },
  );
}

ActivityCreateCoordinator _coordinator({
  required Future<Map<String, dynamic>> Function(
    CashWriteConfirmation confirmation,
  )
  confirm,
  String accountId = _account,
  ActivityBackendCapabilities capabilities =
      ActivityBackendCapabilities.ghostfolioNg,
  ActivityWriteException? challenge,
  void Function()? onCreate,
}) {
  return ActivityCreateCoordinator(
    () async {
      onCreate?.call();
      throw challenge ?? _challenge();
    },
    accountId: accountId,
    capabilities: capabilities,
    confirmOperation: confirm,
  );
}

void main() {
  test('valid challenge never confirms automatically', () async {
    var creates = 0;
    var confirmations = 0;

    final coordinator = _coordinator(
      onCreate: () => creates++,
      confirm: (_) async {
        confirmations++;
        return {'id': 'created'};
      },
    );

    expect(
      await coordinator.submit(),
      ActivityCreateStatus.cashConfirmationRequired,
    );

    expect(creates, 1);
    expect(confirmations, 0);
    expect(coordinator.cashChallenge?['accountId'], _account);
    expect(coordinator.cashChallenge?['revision'], 7);
    expect(coordinator.cashChallenge?['negativeBalanceDate'], '2026-11-28');
  });

  test('explicit confirmation completes with validated revision', () async {
    var creates = 0;
    var confirmations = 0;
    CashWriteConfirmation? received;

    final coordinator = _coordinator(
      onCreate: () => creates++,
      confirm: (confirmation) async {
        confirmations++;
        received = confirmation;
        return {'id': 'created'};
      },
    );

    await coordinator.submit();

    expect(await coordinator.confirmCash(), ActivityCreateStatus.completed);

    expect(received?.toJson(), {
      'confirmNegativeBalance': true,
      'cashRevisions': {_account: 7},
    });

    expect(coordinator.result?['id'], 'created');
    expect(coordinator.cashChallenge, isNull);

    expect(await coordinator.confirmCash(), ActivityCreateStatus.completed);
    expect(creates, 1);
    expect(confirmations, 1);
  });

  test('concurrent confirmations execute only once', () async {
    var confirmations = 0;
    final pending = Completer<Map<String, dynamic>>();

    final coordinator = _coordinator(
      confirm: (_) {
        confirmations++;
        return pending.future;
      },
    );

    await coordinator.submit();

    final first = coordinator.confirmCash();
    final second = coordinator.confirmCash();

    expect(coordinator.status, ActivityCreateStatus.submitting);
    expect(await second, ActivityCreateStatus.submitting);
    expect(confirmations, 1);

    pending.complete({'id': 'created'});

    expect(await first, ActivityCreateStatus.completed);
    expect(confirmations, 1);
  });

  test('different challenge account is rejected', () async {
    var confirmations = 0;

    final coordinator = _coordinator(
      challenge: _challenge(accountId: _otherAccount),
      confirm: (_) async {
        confirmations++;
        return {'id': 'created'};
      },
    );

    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(coordinator.cashChallenge, isNull);
    expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
    expect(confirmations, 0);
  });

  test('standard backend cannot confirm NG Cash challenge', () async {
    var confirmations = 0;

    final coordinator = _coordinator(
      capabilities: ActivityBackendCapabilities.standard,
      confirm: (_) async {
        confirmations++;
        return {'id': 'created'};
      },
    );

    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
    expect(confirmations, 0);
  });

  test('second Cash challenge never permits a third operation', () async {
    var confirmations = 0;

    final coordinator = _coordinator(
      confirm: (_) async {
        confirmations++;
        throw _challenge(revision: 8);
      },
    );

    await coordinator.submit();

    expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
    expect(coordinator.cashChallenge, isNull);
    expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
    expect(confirmations, 1);
  });

  test('uncertain confirmation blocks further operations', () async {
    var confirmations = 0;

    final coordinator = _coordinator(
      confirm: (_) async {
        confirmations++;
        throw const ActivityWriteOutcomeUnknownException(
          'Connection interrupted',
        );
      },
    );

    await coordinator.submit();

    expect(
      await coordinator.confirmCash(),
      ActivityCreateStatus.outcomeUnknown,
    );
    expect(
      await coordinator.confirmCash(),
      ActivityCreateStatus.outcomeUnknown,
    );
    expect(confirmations, 1);
  });

  test('HTTP 500 during confirmation is outcomeUnknown', () async {
    var confirmations = 0;

    final coordinator = _coordinator(
      confirm: (_) async {
        confirmations++;
        throw const ActivityWriteException('Server error', statusCode: 500);
      },
    );

    await coordinator.submit();

    expect(
      await coordinator.confirmCash(),
      ActivityCreateStatus.outcomeUnknown,
    );
    expect(confirmations, 1);
  });

  test('confirmation without challenge does not execute', () async {
    var creates = 0;
    var confirmations = 0;

    final coordinator = ActivityCreateCoordinator(
      () async {
        creates++;
        return {'id': 'created'};
      },
      accountId: _account,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      confirmOperation: (_) async {
        confirmations++;
        return {'id': 'unexpected'};
      },
    );

    expect(await coordinator.confirmCash(), ActivityCreateStatus.idle);
    expect(creates, 0);
    expect(confirmations, 0);
  });
}
