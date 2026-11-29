import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_context.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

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

http.Response _authorizedProfile() => http.Response(
  jsonEncode({
    'id': 'user',
    'settings': <String, dynamic>{},
    'permissions': ['createActivity'],
    'scopes': ['activity:create'],
  }),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('logout during CREATE authorization prevents POST', () async {
    final profileStarted = Completer<void>();
    final profileResponse = Completer<http.Response>();

    var sessionValid = true;
    var profileReads = 0;
    var writes = 0;

    final reader = PortfolioClient(
      clientFactory: () => MockClient((request) async {
        profileReads++;

        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/user');

        profileStarted.complete();
        return profileResponse.future;
      }),
    );

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        writes++;

        expect(request.method, 'POST');

        return http.Response(
          jsonEncode({'id': 'unexpected'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final context = ActivityCreateContext(
      request: _request,
      serverUrl: 'https://ng.example',
      jwt: 'test-jwt',
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      isSessionValid: () => sessionValid,
      service: ActivityManagementService(reader: reader, writer: writer),
    );

    final coordinator = context.createCoordinator();

    final operation = coordinator.submit();

    await profileStarted.future;

    expect(profileReads, 1);
    expect(writes, 0);

    // Invalidate the session while authorization is pending.
    sessionValid = false;
    profileResponse.complete(_authorizedProfile());

    expect(await operation, ActivityCreateStatus.failed);
    expect(coordinator.error, isA<ActivityCreateSessionExpiredException>());

    expect(writes, 0);
    expect(profileReads, 1);
  });
}
