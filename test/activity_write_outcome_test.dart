import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/activity_write_client.dart';

void main() {
  const server = 'https://ghostfol.io';

  test('timeout produces unknown outcome without retry', () async {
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
      client.create(serverUrl: server, jwt: 'jwt', payload: {}),
      throwsA(isA<ActivityWriteOutcomeUnknownException>()),
    );
    expect(calls, 1);
  });

  test('socket interruption produces unknown outcome', () async {
    var calls = 0;
    final client = ActivityWriteClient(
      clientFactory: () => MockClient((_) async {
        calls++;
        throw const SocketException('Connection reset');
      }),
    );

    await expectLater(
      client.create(serverUrl: server, jwt: 'jwt', payload: {}),
      throwsA(isA<ActivityWriteOutcomeUnknownException>()),
    );
    expect(calls, 1);
  });

  test('HTTP client interruption produces unknown outcome', () async {
    var calls = 0;
    final client = ActivityWriteClient(
      clientFactory: () => MockClient((_) async {
        calls++;
        throw http.ClientException('Connection closed');
      }),
    );

    await expectLater(
      client.create(serverUrl: server, jwt: 'jwt', payload: {}),
      throwsA(isA<ActivityWriteOutcomeUnknownException>()),
    );
    expect(calls, 1);
  });

  test('invalid successful responses produce unknown outcome', () async {
    final responses = [
      http.Response(
        '{broken',
        201,
        headers: {'content-type': 'application/json'},
      ),
      http.Response('not-json', 201, headers: {'content-type': 'text/plain'}),
      http.Response(
        jsonEncode([1, 2, 3]),
        201,
        headers: {'content-type': 'application/json'},
      ),
    ];

    for (final response in responses) {
      var calls = 0;
      final client = ActivityWriteClient(
        clientFactory: () => MockClient((_) async {
          calls++;
          return response;
        }),
      );

      await expectLater(
        client.create(serverUrl: server, jwt: 'jwt', payload: {}),
        throwsA(isA<ActivityWriteOutcomeUnknownException>()),
      );
      expect(calls, 1);
    }
  });

  test('explicit HTTP failure remains an API error', () async {
    var calls = 0;
    final client = ActivityWriteClient(
      clientFactory: () => MockClient((_) async {
        calls++;
        return http.Response(
          jsonEncode({'message': 'Forbidden'}),
          403,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await expectLater(
      client.create(serverUrl: server, jwt: 'jwt', payload: {}),
      throwsA(
        isA<ActivityWriteException>().having(
          (error) => error.statusCode,
          'statusCode',
          403,
        ),
      ),
    );
    expect(calls, 1);
  });

  test('invalid local request never sends a POST', () async {
    var calls = 0;
    final client = ActivityWriteClient(
      clientFactory: () => MockClient((_) async {
        calls++;
        return http.Response('{}', 201);
      }),
    );

    await expectLater(
      client.create(
        serverUrl: 'http://public.example',
        jwt: 'jwt',
        payload: {},
      ),
      throwsFormatException,
    );
    expect(calls, 0);
  });
}
