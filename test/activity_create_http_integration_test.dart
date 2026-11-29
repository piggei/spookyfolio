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

const account = '11111111-2222-3333-4444-555555555555';

const activity = ActivityWriteRequest(
  type: 'BUY',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'VWCE.MI',
  dataSource: 'YAHOO',
  quantity: '2',
  unitPrice: '100.25',
  fee: '1.50',
  tax: '0.75',
  accountId: account,
  updateAccountBalance: true,
);

void main() {
  test(
    'NG Cash confirmation preserves payload across two HTTP POSTs',
    () async {
      var profileReads = 0;
      var writes = 0;
      var sessionValid = true;

      final payloads = <Map<String, dynamic>>[];

      final reader = PortfolioClient(
        clientFactory: () => MockClient((request) async {
          profileReads++;

          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/user');
          expect(request.headers['authorization'], 'Bearer session-one');

          return http.Response(
            jsonEncode({
              'id': 'user',
              'settings': <String, dynamic>{},
              'permissions': ['createActivity'],
              'scopes': ['activity:create'],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final writer = ActivityWriteClient(
        clientFactory: () => MockClient((request) async {
          writes++;

          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/activities');
          expect(request.headers['authorization'], 'Bearer session-one');
          expect(request.followRedirects, isFalse);

          payloads.add(
            Map<String, dynamic>.from(jsonDecode(request.body) as Map),
          );

          if (writes == 1) {
            return http.Response(
              jsonEncode({
                'message': 'Cash confirmation required',
                'code': 'CASH_CONFIRMATION_REQUIRED',
                'accountId': account,
                'revision': 7,
                'negativeBalanceDate': '2026-11-28',
              }),
              409,
              headers: {'content-type': 'application/json'},
            );
          }

          return http.Response(
            jsonEncode({'id': 'created'}),
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final service = ActivityManagementService(reader: reader, writer: writer);

      final context = ActivityCreateContext(
        request: activity,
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

      expect(profileReads, 1);
      expect(writes, 1);
      expect(payloads.length, 1);

      // A valid challenge never starts the confirmation automatically.
      expect(payloads.single.containsKey('confirmNegativeBalance'), isFalse);
      expect(payloads.single.containsKey('cashRevisions'), isFalse);

      final originalPayload = Map<String, dynamic>.of(payloads.single);

      expect(await coordinator.confirmCash(), ActivityCreateStatus.completed);

      expect(profileReads, 2);
      expect(writes, 2);
      expect(payloads.length, 2);

      final confirmedPayload = Map<String, dynamic>.of(payloads[1]);

      expect(confirmedPayload.remove('confirmNegativeBalance'), true);
      expect(confirmedPayload.remove('cashRevisions'), {account: 7});

      // All financial fields must be exactly unchanged.
      expect(confirmedPayload, originalPayload);

      expect(originalPayload['type'], 'BUY');
      expect(originalPayload['symbol'], 'VWCE.MI');
      expect(originalPayload['quantity'], 2);
      expect(originalPayload['unitPrice'], 100.25);
      expect(originalPayload['fee'], 1.5);
      expect(originalPayload['tax'], 0.75);
      expect(originalPayload['currency'], 'EUR');
      expect(originalPayload['accountId'], account);
      expect(originalPayload['updateAccountBalance'], isTrue);

      expect(coordinator.result?['id'], 'created');

      // Completed operations cannot be submitted again.
      expect(await coordinator.confirmCash(), ActivityCreateStatus.completed);
      expect(writes, 2);
      expect(profileReads, 2);
      expect(sessionValid, isTrue);
    },
  );

  test('session invalidation prevents the confirmation HTTP POST', () async {
    var profileReads = 0;
    var writes = 0;
    var sessionValid = true;

    final reader = PortfolioClient(
      clientFactory: () => MockClient((_) async {
        profileReads++;
        return http.Response(
          jsonEncode({
            'id': 'user',
            'settings': <String, dynamic>{},
            'permissions': ['createActivity'],
            'scopes': ['activity:create'],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((_) async {
        writes++;
        return http.Response(
          jsonEncode({
            'message': 'Cash confirmation required',
            'code': 'CASH_CONFIRMATION_REQUIRED',
            'accountId': account,
            'revision': 7,
            'negativeBalanceDate': '2026-11-28',
          }),
          409,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final context = ActivityCreateContext(
      request: activity,
      serverUrl: 'https://ng.example',
      jwt: 'session-one',
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
      isSessionValid: () => sessionValid,
      service: ActivityManagementService(reader: reader, writer: writer),
    );

    final coordinator = context.createCoordinator();

    expect(
      await coordinator.submit(),
      ActivityCreateStatus.cashConfirmationRequired,
    );

    sessionValid = false;

    expect(await coordinator.confirmCash(), ActivityCreateStatus.failed);
    expect(coordinator.error, isA<ActivityCreateSessionExpiredException>());

    expect(profileReads, 1);
    expect(writes, 1);
  });
}
