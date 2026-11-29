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
  test(
    'logout during Cash confirmation authorization prevents second POST',
    () async {
      final secondProfileStarted = Completer<void>();
      final secondProfileResponse = Completer<http.Response>();

      var sessionValid = true;
      var profileReads = 0;
      var writes = 0;

      final payloads = <Map<String, dynamic>>[];

      final reader = PortfolioClient(
        clientFactory: () => MockClient((request) async {
          profileReads++;

          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/user');
          expect(request.headers['authorization'], 'Bearer test-jwt');

          if (profileReads == 1) {
            return _authorizedProfile();
          }

          if (profileReads == 2) {
            secondProfileStarted.complete();
            return secondProfileResponse.future;
          }

          throw StateError('Unexpected profile request');
        }),
      );

      final writer = ActivityWriteClient(
        clientFactory: () => MockClient((request) async {
          writes++;

          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/activities');
          expect(request.headers['authorization'], 'Bearer test-jwt');

          payloads.add(
            Map<String, dynamic>.from(jsonDecode(request.body) as Map),
          );

          if (writes == 1) {
            return http.Response(
              jsonEncode({
                'message': 'Cash confirmation required',
                'code': 'CASH_CONFIRMATION_REQUIRED',
                'accountId': _account,
                'revision': 7,
                'negativeBalanceDate': '2026-11-28',
              }),
              409,
              headers: {'content-type': 'application/json'},
            );
          }

          throw StateError('Unexpected second POST');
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

      // First CREATE is allowed and returns a Cash challenge.
      expect(
        await coordinator.submit(),
        ActivityCreateStatus.cashConfirmationRequired,
      );

      expect(profileReads, 1);
      expect(writes, 1);
      expect(payloads.length, 1);

      final originalPayload = Map<String, dynamic>.of(payloads.single);

      expect(originalPayload.containsKey('confirmNegativeBalance'), isFalse);
      expect(originalPayload.containsKey('cashRevisions'), isFalse);

      // Explicit confirmation starts the second authorization.
      final confirmation = coordinator.confirmCash();

      await secondProfileStarted.future;

      expect(profileReads, 2);
      expect(writes, 1);
      expect(coordinator.status, ActivityCreateStatus.submitting);

      // Logout while the second profile request is pending.
      sessionValid = false;
      secondProfileResponse.complete(_authorizedProfile());

      expect(await confirmation, ActivityCreateStatus.failed);

      expect(coordinator.error, isA<ActivityCreateSessionExpiredException>());

      // No confirmation POST was sent.
      expect(writes, 1);
      expect(profileReads, 2);
      expect(payloads, [originalPayload]);

      // No retry or third operation is possible.
      expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
      expect(await coordinator.submit(), ActivityCreateStatus.failed);

      expect(writes, 1);
      expect(profileReads, 2);
    },
  );
}
