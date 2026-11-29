import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_management_service.dart';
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

void main() {
  test('valid lease binds original request to context', () {
    final lease = ActivitySessionLease();
    final service = ActivityManagementService();

    final flow = ActivityCreateFlow(request: _request, sessionLease: lease);

    final context = flow.createContext(
      serverUrl: 'https://ng.example',
      jwt: 'session-one',
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      service: service,
    );

    expect(identical(context.request, _request), isTrue);
    expect(context.serverUrl, 'https://ng.example');
    expect(context.jwt, 'session-one');
    expect(
      identical(context.capabilities, ActivityBackendCapabilities.ghostfolioNg),
      isTrue,
    );
    expect(identical(context.service, service), isTrue);
    expect(context.isSessionValid(), isTrue);

    lease.invalidate();

    expect(context.isSessionValid(), isFalse);
  });

  test('invalidated lease cannot create a context', () {
    final lease = ActivitySessionLease()..invalidate();

    final flow = ActivityCreateFlow(request: _request, sessionLease: lease);

    expect(
      () => flow.createContext(
        serverUrl: 'https://ng.example',
        jwt: 'session-one',
        capabilities: ActivityBackendCapabilities.ghostfolioNg,
        service: ActivityManagementService(),
      ),
      throwsA(isA<ActivityCreateSessionExpiredException>()),
    );
  });

  test('missing lease cannot authorize CREATE context', () {
    final flow = ActivityCreateFlow(request: _request);

    expect(
      () => flow.createContext(
        serverUrl: 'https://ng.example',
        jwt: 'session-one',
        capabilities: ActivityBackendCapabilities.ghostfolioNg,
        service: ActivityManagementService(),
      ),
      throwsA(isA<ActivityCreateSessionExpiredException>()),
    );
  });

  test('new session does not reactivate old context', () {
    final oldLease = ActivitySessionLease();
    final flow = ActivityCreateFlow(request: _request, sessionLease: oldLease);

    final context = flow.createContext(
      serverUrl: 'https://ng.example',
      jwt: 'same-jwt',
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      service: ActivityManagementService(),
    );

    oldLease.invalidate();

    final newLease = ActivitySessionLease();

    expect(newLease.isValid, isTrue);
    expect(context.isSessionValid(), isFalse);
  });
}
