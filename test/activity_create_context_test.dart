import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_context.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';

const _account = '11111111-2222-3333-4444-555555555555';

const _request = ActivityWriteRequest(
  type: 'BUY',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'VWCE.MI',
  dataSource: 'YAHOO',
  quantity: '2',
  unitPrice: '100.25',
  fee: '1.50',
  tax: '0.75',
  accountId: _account,
  updateAccountBalance: true,
);

class _CreateCall {
  const _CreateCall({
    required this.serverUrl,
    required this.jwt,
    required this.request,
    required this.capabilities,
    this.confirmation,
  });

  final String serverUrl;
  final String jwt;
  final ActivityWriteRequest request;
  final ActivityBackendCapabilities capabilities;
  final CashWriteConfirmation? confirmation;
}

class _RecordingService extends ActivityManagementService {
  final calls = <_CreateCall>[];
  bool requireCash = false;

  @override
  Future<Map<String, dynamic>> create({
    required String serverUrl,
    required String jwt,
    required ActivityWriteRequest request,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
    ActivityBackendCapabilities capabilities =
        ActivityBackendCapabilities.standard,
  }) async {
    calls.add(
      _CreateCall(
        serverUrl: serverUrl,
        jwt: jwt,
        request: request,
        capabilities: capabilities,
        confirmation: confirmation,
      ),
    );

    if (requireCash && confirmation == null) {
      throw const ActivityWriteException(
        'Cash confirmation required',
        statusCode: 409,
        code: 'CASH_CONFIRMATION_REQUIRED',
        details: {
          'accountId': _account,
          'revision': 7,
          'negativeBalanceDate': '2026-11-28',
        },
      );
    }

    return {'id': 'created'};
  }
}

void main() {
  test('NG confirmation preserves original request and session', () async {
    final service = _RecordingService()..requireCash = true;
    var sessionValid = true;

    final context = ActivityCreateContext(
      request: _request,
      serverUrl: 'https://ng.example',
      jwt: 'session-one',
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      isSessionValid: () => sessionValid,
      service: service,
    );

    final coordinator = context.createCoordinator();

    expect(
      await coordinator.submit(),
      ActivityCreateStatus.cashConfirmationRequired,
    );

    expect(service.calls.length, 1);
    expect(service.calls.single.confirmation, isNull);

    expect(await coordinator.confirmCash(), ActivityCreateStatus.completed);

    expect(service.calls.length, 2);

    for (final call in service.calls) {
      expect(identical(call.request, _request), isTrue);
      expect(call.serverUrl, 'https://ng.example');
      expect(call.jwt, 'session-one');
      expect(
        identical(call.capabilities, ActivityBackendCapabilities.ghostfolioNg),
        isTrue,
      );

      final payload = call.request.toCreateJson();
      expect(payload['quantity'], 2);
      expect(payload['unitPrice'], 100.25);
      expect(payload['fee'], 1.5);
      expect(payload['tax'], 0.75);
      expect(payload['accountId'], _account);
      expect(payload['updateAccountBalance'], isTrue);
    }

    expect(service.calls[1].confirmation?.toJson(), {
      'confirmNegativeBalance': true,
      'cashRevisions': {_account: 7},
    });

    expect(sessionValid, isTrue);
  });

  test('session invalidation before CREATE blocks service', () async {
    final service = _RecordingService();

    final context = ActivityCreateContext(
      request: _request,
      serverUrl: 'https://ng.example',
      jwt: 'expired-session',
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      isSessionValid: () => false,
      service: service,
    );

    final coordinator = context.createCoordinator();

    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(coordinator.error, isA<ActivityCreateSessionExpiredException>());
    expect(service.calls, isEmpty);
  });

  test('session invalidation after challenge blocks confirmation', () async {
    final service = _RecordingService()..requireCash = true;
    var sessionValid = true;

    final context = ActivityCreateContext(
      request: _request,
      serverUrl: 'https://ng.example',
      jwt: 'session-one',
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      isSessionValid: () => sessionValid,
      service: service,
    );

    final coordinator = context.createCoordinator();

    expect(
      await coordinator.submit(),
      ActivityCreateStatus.cashConfirmationRequired,
    );

    sessionValid = false;

    expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
    expect(coordinator.error, isA<ActivityCreateSessionExpiredException>());
    expect(service.calls.length, 1);
    expect(coordinator.cashChallenge, isNull);
  });

  test('standard backend cannot execute Cash confirmation', () async {
    final service = _RecordingService()..requireCash = true;

    final context = ActivityCreateContext(
      request: const ActivityWriteRequest(
        type: 'FEE',
        date: '2026-11-28',
        currency: 'EUR',
        symbol: 'Stamp duty',
        dataSource: 'MANUAL',
        quantity: '0',
        unitPrice: '0',
        fee: '2.50',
        accountId: _account,
      ),
      serverUrl: 'https://ghostfol.io',
      jwt: 'standard-session',
      capabilities: ActivityBackendCapabilities.standard,
      isSessionValid: () => true,
      service: service,
    );

    final coordinator = context.createCoordinator();

    expect(await coordinator.submit(), ActivityCreateStatus.failed);
    expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
    expect(service.calls.length, 1);
    expect(service.calls.single.confirmation, isNull);
  });
}
