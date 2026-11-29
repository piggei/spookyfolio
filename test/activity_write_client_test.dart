import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/portfolio_client.dart';

void main() {
  test('write transport hardening: PUT validates ID asynchronously', () async {
    final client = ActivityWriteClient(
      clientFactory: () =>
          MockClient((_) async => throw StateError('Must not send')),
    );
    await expectLater(
      client.update(
        serverUrl: 'https://ghostfol.io',
        jwt: 'jwt',
        activityId: '../bad',
        payload: {},
      ),
      throwsFormatException,
    );
  });

  test(
    'write transport hardening: malformed error preserves HTTP status',
    () async {
      for (final status in [401, 403, 409, 500]) {
        var calls = 0;
        final client = ActivityWriteClient(
          clientFactory: () => MockClient((_) async {
            calls++;
            return http.Response(
              '{broken',
              status,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        await expectLater(
          client.create(
            serverUrl: 'https://ghostfol.io',
            jwt: 'jwt',
            payload: {},
          ),
          throwsA(
            isA<ActivityWriteException>().having(
              (e) => e.statusCode,
              'status',
              status,
            ),
          ),
        );
        expect(calls, 1);
      }
    },
  );

  test(
    'write transport hardening: malformed successful response is rejected',
    () async {
      final client = ActivityWriteClient(
        clientFactory: () => MockClient(
          (_) async => http.Response(
            '<html>',
            201,
            headers: {'content-type': 'text/html'},
          ),
        ),
      );
      await expectLater(
        client.create(
          serverUrl: 'https://ghostfol.io',
          jwt: 'jwt',
          payload: {},
        ),
        throwsA(isA<ActivityWriteOutcomeUnknownException>()),
      );
    },
  );

  test('write transport hardening: cash challenge must have valid revision and date', () {
    const accountId = '11111111-2222-3333-4444-555555555555';
    const good = ActivityWriteException(
      'Confirm',
      statusCode: 409,
      code: 'CASH_CONFIRMATION_REQUIRED',
      details: {
        'accountId': accountId,
        'revision': 7,
        'negativeBalanceDate': '2026-11-28',
      },
    );
    expect(good.requiresCashConfirmation, isTrue);
    expect(good.validatedCashConfirmation, {
      'confirmNegativeBalance': true,
      'cashRevisions': {accountId: 7},
    });
    for (final details in [
      <String, dynamic>{
        'accountId': accountId,
        'revision': -1,
        'negativeBalanceDate': '2026-11-28',
      },
      <String, dynamic>{
        'accountId': accountId,
        'revision': 7,
        'negativeBalanceDate': '2026-02-30',
      },
      <String, dynamic>{
        'accountId': 'invalid',
        'revision': 7,
        'negativeBalanceDate': '2026-11-28',
      },
      <String, dynamic>{
        'accountId': accountId,
        'revision': '7',
        'negativeBalanceDate': '2026-11-28',
      },
    ]) {
      final error = ActivityWriteException(
        'Confirm',
        statusCode: 409,
        code: 'CASH_CONFIRMATION_REQUIRED',
        details: details,
      );
      expect(error.requiresCashConfirmation, isFalse);
      expect(error.validatedCashConfirmation, isNull);
    }
  });

  test(
    'write transport hardening: timeout sends exactly one request',
    () async {
      var calls = 0;
      final client = ActivityWriteClient(
        timeout: const Duration(milliseconds: 25),
        clientFactory: () => MockClient((_) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 150));
          return http.Response(
            '{}',
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await expectLater(
        client.create(
          serverUrl: 'https://ghostfol.io',
          jwt: 'jwt',
          payload: {},
        ),
        throwsA(isA<ActivityWriteOutcomeUnknownException>()),
      );
      expect(calls, 1);
    },
  );

  test('PUT preserves activity identity and payload', () async {
    const id = '11111111-2222-3333-4444-555555555555';
    var calls = 0;

    final client = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        calls++;
        expect(request.method, 'PUT');
        expect(request.url.path, '/api/v1/activities/$id');
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer jwt');
        expect(jsonDecode(request.body), {
          'id': id,
          'type': 'DIVIDEND',
          'tax': 12.5,
          'comment': 'Quarterly dividend',
        });

        return http.Response(
          jsonEncode({'id': id}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await client.update(
      serverUrl: 'https://ghostfol.io',
      jwt: 'jwt',
      activityId: id,
      payload: {
        'id': id,
        'type': 'DIVIDEND',
        'tax': 12.5,
        'comment': 'Quarterly dividend',
      },
    );

    expect(calls, 1);
  });

  test('invalid activity ID prevents mutation', () async {
    var calls = 0;

    final client = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        calls++;
        return http.Response(
          '{}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await expectLater(
      () async => client.delete(
        serverUrl: 'https://ghostfol.io',
        jwt: 'jwt',
        activityId: '../invalid',
      ),
      throwsFormatException,
    );

    expect(calls, 0);
  });

  test('generic HTTP 409 is not a cash confirmation', () async {
    final client = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        return http.Response(
          jsonEncode({'message': 'The activity changed; reload it'}),
          409,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await expectLater(
      client.create(serverUrl: 'https://ghostfol.io', jwt: 'jwt', payload: {}),
      throwsA(
        isA<ActivityWriteException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having(
              (e) => e.requiresCashConfirmation,
              'requiresCashConfirmation',
              isFalse,
            ),
      ),
    );
  });

  test('write access fails closed and requires permission plus scope', () {
    final missing = GhostfolioProfile.fromJson({
      'id': 'u',
      'settings': <String, dynamic>{},
    });
    expect(missing.canWriteActivity('create'), isFalse);
    final allowed = GhostfolioProfile.fromJson({
      'id': 'u',
      'settings': {'isRestrictedView': false},
      'permissions': ['createActivity'],
      'scopes': ['activity:create'],
    });
    expect(allowed.canWriteActivity('create'), isTrue);
    expect(allowed.canWriteActivity('delete'), isFalse);
    final restricted = GhostfolioProfile.fromJson({
      'id': 'u',
      'settings': {'isRestrictedView': true},
      'permissions': ['createActivity'],
      'scopes': ['activity:create'],
    });
    expect(restricted.canWriteActivity('create'), isFalse);
  });

  test(
    'POST preserves payload, authorization and disables redirects',
    () async {
      var calls = 0;
      final client = ActivityWriteClient(
        clientFactory: () => MockClient((req) async {
          calls++;
          expect(req.method, 'POST');
          expect(req.followRedirects, isFalse);
          expect(
            req.url.toString(),
            'http://192.168.1.14:3333/api/v1/activities',
          );
          expect(req.headers['authorization'], 'Bearer jwt');
          expect(jsonDecode(req.body), {'type': 'BUY', 'fee': 0, 'tax': 2});
          return http.Response(
            jsonEncode({'id': 'created'}),
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final response = await client.create(
        serverUrl: 'http://192.168.1.14:3333',
        jwt: 'jwt',
        payload: {'type': 'BUY', 'fee': 0, 'tax': 2},
      );
      expect(response['id'], 'created');
      expect(calls, 1);
    },
  );

  test(
    '409 cash confirmation is structured, without automatic retry',
    () async {
      var calls = 0;
      final client = ActivityWriteClient(
        clientFactory: () => MockClient((req) async {
          calls++;
          return http.Response(
            jsonEncode({
              'code': 'CASH_CONFIRMATION_REQUIRED',
              'accountId': '11111111-2222-3333-4444-555555555555',
              'revision': 4,
              'negativeBalanceDate': '2026-11-28',
              'message': 'Confirm negative cash balance',
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await expectLater(
        client.create(
          serverUrl: 'https://ghostfol.io',
          jwt: 'jwt',
          payload: {},
        ),
        throwsA(
          isA<ActivityWriteException>().having(
            (e) => e.requiresCashConfirmation,
            'requiresCashConfirmation',
            isTrue,
          ),
        ),
      );
      expect(calls, 1);
    },
  );

  test('DELETE sends JSON confirmation and never follows redirects', () async {
    const id = '11111111-2222-3333-4444-555555555555';
    final client = ActivityWriteClient(
      clientFactory: () => MockClient((req) async {
        expect(req.method, 'DELETE');
        expect(req.followRedirects, isFalse);
        expect(req.url.path, '/api/v1/activities/$id');
        expect(jsonDecode(req.body), {
          'confirmNegativeBalance': true,
          'cashRevisions': {'a': 2},
        });
        return http.Response(
          jsonEncode({'id': id}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await client.delete(
      serverUrl: 'https://ghostfol.io',
      jwt: 'jwt',
      activityId: id,
      confirmation: {
        'confirmNegativeBalance': true,
        'cashRevisions': {'a': 2},
      },
    );
  });

  test('rejects public cleartext HTTP before sending request', () async {
    var calls = 0;
    final client = ActivityWriteClient(
      clientFactory: () => MockClient((req) async {
        calls++;
        return http.Response(
          '{}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await expectLater(
      client.create(serverUrl: 'http://8.8.8.8:3333', jwt: 'jwt', payload: {}),
      throwsFormatException,
    );
    expect(calls, 0);
  });
}
