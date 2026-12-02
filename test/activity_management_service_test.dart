import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

void main() {
  const id = '11111111-2222-3333-4444-555555555555';
  const server = 'https://ghostfol.io';
  const request = ActivityWriteRequest(
    type: 'BUY',
    date: '2026-11-28',
    currency: 'EUR',
    symbol: 'VWCE.MI',
    dataSource: 'YAHOO',
    quantity: '1',
    unitPrice: '100',
    fee: '0',
  );

  test('full activity GET retains tags and original fields', () async {
    final reader = PortfolioClient(
      clientFactory: () => MockClient((req) async {
        expect(req.method, 'GET');
        expect(req.url.path, '/api/v1/activities/$id');
        expect(req.followRedirects, isFalse);
        return http.Response(
          jsonEncode({
            'id': id,
            'type': 'BUY',
            'date': '2026-11-28T00:00:00.000Z',
            'currency': 'EUR',
            'quantity': 1,
            'unitPrice': 100,
            'fee': 0,
            'tags': [
              {'id': 'tag-1'},
            ],
            'assetProfile': {'symbol': 'VWCE.MI', 'dataSource': 'YAHOO'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final item = await ActivityManagementService(reader: reader)
        .load(serverUrl: server, jwt: 'jwt', activityId: id);
    expect(item.tagIds, ['tag-1']);
    expect(item.unitPrice, 100);
  });

  test('GET rejects mismatched activity identity', () async {
    final reader = PortfolioClient(
      clientFactory: () => MockClient(
        (req) async => http.Response(
          jsonEncode({'id': 'other'}),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    await expectLater(
      ActivityManagementService(reader: reader)
          .load(serverUrl: server, jwt: 'jwt', activityId: id),
      throwsFormatException,
    );
  });

  test('CREATE requires effective session permissions and scopes', () async {
    final cases =
        <
          ({
            String name,
            List<String> permissions,
            List<String> scopes,
            Object? restricted,
            bool allowed,
          })
        >[
          (
            name: 'full access with missing restricted flag',
            permissions: ['createActivity'],
            scopes: ['activity:create'],
            restricted: null,
            allowed: true,
          ),
          (
            name: 'full access with restricted false',
            permissions: ['createActivity'],
            scopes: ['activity:create'],
            restricted: false,
            allowed: true,
          ),
          (
            name: 'explicit restricted view',
            permissions: ['createActivity'],
            scopes: ['activity:create'],
            restricted: true,
            allowed: false,
          ),
          (
            name: 'missing permission',
            permissions: [],
            scopes: ['activity:create'],
            restricted: false,
            allowed: false,
          ),
          (
            name: 'missing scope',
            permissions: ['createActivity'],
            scopes: [],
            restricted: false,
            allowed: false,
          ),
          (
            name: 'missing both',
            permissions: [],
            scopes: [],
            restricted: null,
            allowed: false,
          ),
        ];

    for (final scenario in cases) {
      var reads = 0;
      var writes = 0;

      final reader = PortfolioClient(
        clientFactory: () => MockClient((req) async {
          reads++;
          expect(req.method, 'GET');
          expect(req.url.path, '/api/v1/user');

          return http.Response(
            jsonEncode({
              'id': 'user',
              'settings': {
                if (scenario.restricted != null)
                  'isRestrictedView': scenario.restricted,
              },
              'permissions': scenario.permissions,
              'scopes': scenario.scopes,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final writer = ActivityWriteClient(
        clientFactory: () => MockClient((req) async {
          writes++;
          expect(req.method, 'POST');
          expect(req.url.path, '/api/v1/activities');

          return http.Response(
            jsonEncode({'id': id}),
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final operation = ActivityManagementService(
        reader: reader,
        writer: writer,
      ).create(serverUrl: server, jwt: 'jwt', request: request);

      if (scenario.allowed) {
        final result = await operation;
        expect(result['id'], id, reason: scenario.name);
      } else {
        await expectLater(
          operation,
          throwsA(
            isA<ActivityWriteException>().having(
              (e) => e.statusCode,
              'statusCode',
              403,
            ),
          ),
          reason: scenario.name,
        );
      }

      expect(reads, 1, reason: scenario.name);
      expect(writes, scenario.allowed ? 1 : 0, reason: scenario.name);
    }
  });

  test('backend HTTP 403 denies CREATE without retry', () async {
    var profileReads = 0;
    var writes = 0;

    final reader = PortfolioClient(
      clientFactory: () => MockClient((req) async {
        profileReads++;
        expect(req.method, 'GET');
        expect(req.url.path, '/api/v1/user');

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
      clientFactory: () => MockClient((req) async {
        writes++;
        expect(req.method, 'POST');
        expect(req.url.path, '/api/v1/activities');

        return http.Response(
          jsonEncode({'message': 'Forbidden'}),
          403,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await expectLater(
      ActivityManagementService(
        reader: reader,
        writer: writer,
      ).create(serverUrl: server, jwt: 'jwt', request: request),
      throwsA(
        isA<ActivityWriteException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having(
              (e) => e.requiresCashConfirmation,
              'requiresCashConfirmation',
              isFalse,
            ),
      ),
    );

    expect(profileReads, 1);
    expect(writes, 1);
  });

  test('DELETE does not send HTTP request after session expires during authorization', () async {
    final authorization = Completer<GhostfolioProfile>();
    var writes = 0;

    final reader = _DelayedUpdateProfileClient(authorization.future);

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((req) async {
        writes++;
        fail('DELETE must not be sent after session expiration');
      }),
    );

    var sessionValid = true;

    final pending = ActivityManagementService(reader: reader, writer: writer)
        .delete(
          serverUrl: server,
          jwt: 'jwt',
          activityId: id,
          isSessionValid: () => sessionValid,
        );

    sessionValid = false;

    authorization.complete(
      const GhostfolioProfile(
        id: 'user',
        isRestrictedView: false,
        permissions: ['deleteActivity'],
        scopes: ['activity:delete'],
      ),
    );

    await expectLater(
      pending,
      throwsA(isA<ActivityCreateSessionExpiredException>()),
    );

    expect(writes, 0);
  });

  test(
    'UPDATE does not send PUT after session expires during authorization',
    () async {
      final authorization = Completer<GhostfolioProfile>();
      var writes = 0;

      final reader = _DelayedUpdateProfileClient(authorization.future);

      final writer = ActivityWriteClient(
        clientFactory: () => MockClient((req) async {
          writes++;
          fail('PUT must not be sent after session expiration');
        }),
      );

      var sessionValid = true;

      final pending = ActivityManagementService(reader: reader, writer: writer)
          .update(
            serverUrl: server,
            jwt: 'jwt',
            activityId: id,
            request: request,
            isSessionValid: () => sessionValid,
          );

      sessionValid = false;

      authorization.complete(
        const GhostfolioProfile(
          id: 'user',
          isRestrictedView: false,
          permissions: ['updateActivity'],
          scopes: ['activity:update'],
        ),
      );

      await expectLater(
        pending,
        throwsA(isA<ActivityCreateSessionExpiredException>()),
      );

      expect(writes, 0);
    },
  );

  test('authorized PUT preserves tag omission and account clearing', () async {
    var writes = 0;
    final reader = PortfolioClient(
      clientFactory: () => MockClient(
        (req) async => http.Response(
          jsonEncode({
            'id': 'user',
            'settings': {'isRestrictedView': false},
            'permissions': ['updateActivity'],
            'scopes': ['activity:update'],
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((req) async {
        writes++;
        expect(req.method, 'PUT');
        expect(req.url.path, '/api/v1/activities/$id');
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['id'], id);
        expect(body.containsKey('tags'), isFalse);
        expect(body.containsKey('accountId'), isTrue);
        expect(body['accountId'], isNull);
        expect(body.containsKey('updateAccountBalance'), isFalse);
        return http.Response(
          jsonEncode({'id': id}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await ActivityManagementService(reader: reader, writer: writer).update(
      serverUrl: server,
      jwt: 'jwt',
      activityId: id,
      request: request,
      clearAccount: true,
    );
    expect(writes, 1);
  });

  test(
    'explicit cash confirmation is included in authorized POST only',
    () async {
      const account = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
      final confirmation = CashWriteConfirmation.fromChallenge({
        'code': 'CASH_CONFIRMATION_REQUIRED',
        'accountId': account,
        'revision': 7,
        'negativeBalanceDate': '2026-11-28',
      });
      final reader = PortfolioClient(
        clientFactory: () => MockClient(
          (req) async => http.Response(
            jsonEncode({
              'id': 'user',
              'settings': {'isRestrictedView': false},
              'permissions': ['createActivity'],
              'scopes': ['activity:create'],
            }),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      var calls = 0;
      final writer = ActivityWriteClient(
        clientFactory: () => MockClient((req) async {
          calls++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['confirmNegativeBalance'], true);
          expect(body['cashRevisions'], {account: 7});
          expect(body.containsKey('tags'), false);
          return http.Response(
            '{}',
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final service = ActivityManagementService(reader: reader, writer: writer);
      await service.create(
        serverUrl: server,
        jwt: 'jwt',
        request: request,
        confirmation: confirmation,
        capabilities: ActivityBackendCapabilities.ghostfolioNg,
      );
      expect(calls, 1);
    },
  );

  test('CREATE rejects unsupported tax before HTTP', () async {
    var calls = 0;

    final reader = PortfolioClient(
      clientFactory: () => MockClient((req) async {
        calls++;
        fail('No HTTP request expected');
      }),
    );

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((req) async {
        calls++;
        fail('No POST expected');
      }),
    );

    const taxedRequest = ActivityWriteRequest(
      type: 'BUY',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'VWCE.MI',
      dataSource: 'YAHOO',
      quantity: '1',
      unitPrice: '100',
      fee: '0',
      tax: '2.50',
    );

    await expectLater(
      ActivityManagementService(
        reader: reader,
        writer: writer,
      ).create(serverUrl: server, jwt: 'jwt', request: taxedRequest),
      throwsFormatException,
    );

    expect(calls, 0);
  });

  test(
    'CREATE rejects NG confirmation before HTTP on standard backend',
    () async {
      var calls = 0;

      final reader = PortfolioClient(
        clientFactory: () => MockClient((req) async {
          calls++;
          fail('No HTTP request expected');
        }),
      );

      final writer = ActivityWriteClient(
        clientFactory: () => MockClient((req) async {
          calls++;
          fail('No POST expected');
        }),
      );

      final confirmation = CashWriteConfirmation.fromChallenge({
        'code': 'CASH_CONFIRMATION_REQUIRED',
        'accountId': id,
        'revision': 7,
        'negativeBalanceDate': '2026-11-28',
      });

      await expectLater(
        ActivityManagementService(reader: reader, writer: writer).create(
          serverUrl: server,
          jwt: 'jwt',
          request: request,
          confirmation: confirmation,
        ),
        throwsFormatException,
      );

      expect(calls, 0);
    },
  );

  test('NG CREATE preserves tax and explicit cash confirmation', () async {
    var reads = 0;
    var writes = 0;

    final reader = PortfolioClient(
      clientFactory: () => MockClient((req) async {
        reads++;
        expect(req.url.path, '/api/v1/user');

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
      clientFactory: () => MockClient((req) async {
        writes++;
        expect(req.method, 'POST');

        final body = jsonDecode(req.body) as Map<String, dynamic>;

        expect(body['tax'], 2.50);
        expect(body['confirmNegativeBalance'], true);
        expect(body['cashRevisions'], {id: 7});
        expect(body['currency'], 'EUR');
        expect(body['symbol'], 'VWCE.MI');

        return http.Response(
          jsonEncode({'id': id}),
          201,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    const taxedRequest = ActivityWriteRequest(
      type: 'BUY',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'VWCE.MI',
      dataSource: 'YAHOO',
      quantity: '1',
      unitPrice: '100',
      fee: '0',
      tax: '2.50',
    );

    final confirmation = CashWriteConfirmation.fromChallenge({
      'code': 'CASH_CONFIRMATION_REQUIRED',
      'accountId': id,
      'revision': 7,
      'negativeBalanceDate': '2026-11-28',
    });

    await ActivityManagementService(reader: reader, writer: writer).create(
      serverUrl: server,
      jwt: 'jwt',
      request: taxedRequest,
      confirmation: confirmation,
      capabilities: ActivityBackendCapabilities.ghostfolioNg,
    );

    expect(reads, 1);
    expect(writes, 1);
  });
}

class _DelayedUpdateProfileClient extends PortfolioClient {
  _DelayedUpdateProfileClient(this.profileFuture);

  final Future<GhostfolioProfile> profileFuture;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) => profileFuture;
}
