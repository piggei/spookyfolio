import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:spookyfolio/activity_write_client.dart';

class _StreamClient extends http.BaseClient {
  _StreamClient(this.responseFactory);

  final Future<http.StreamedResponse> Function() responseFactory;
  int requests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests++;
    expect(request.method, 'POST');
    expect(request.url.path, '/api/v1/activities');
    return responseFactory();
  }
}

void main() {
  const server = 'https://ghostfol.io';

  test('oversized Content-Length produces unknown outcome', () async {
    final transport = _StreamClient(
      () async => http.StreamedResponse(
        const Stream<List<int>>.empty(),
        201,
        contentLength: 1024 * 1024 + 1,
        headers: {'content-type': 'application/json'},
      ),
    );

    final client = ActivityWriteClient(clientFactory: () => transport);

    await expectLater(
      client.create(serverUrl: server, jwt: 'jwt', payload: {}),
      throwsA(isA<ActivityWriteOutcomeUnknownException>()),
    );

    expect(transport.requests, 1);
  });

  test('stream exceeding response limit produces unknown outcome', () async {
    final transport = _StreamClient(
      () async => http.StreamedResponse(
        Stream<List<int>>.fromIterable([
          List<int>.filled(1024 * 1024, 32),
          [32],
        ]),
        201,
        headers: {'content-type': 'application/json'},
      ),
    );

    final client = ActivityWriteClient(clientFactory: () => transport);

    await expectLater(
      client.create(serverUrl: server, jwt: 'jwt', payload: {}),
      throwsA(isA<ActivityWriteOutcomeUnknownException>()),
    );

    expect(transport.requests, 1);
  });

  test(
    'socket error while reading response produces unknown outcome',
    () async {
      final controller = StreamController<List<int>>();

      final transport = _StreamClient(
        () async => http.StreamedResponse(
          controller.stream,
          201,
          headers: {'content-type': 'application/json'},
        ),
      );

      final client = ActivityWriteClient(clientFactory: () => transport);

      final operation = client.create(
        serverUrl: server,
        jwt: 'jwt',
        payload: {},
      );

      final expectation = expectLater(
        operation,
        throwsA(isA<ActivityWriteOutcomeUnknownException>()),
      );

      controller.add([123]);
      controller.addError(const SocketException('Connection reset'));
      await controller.close();

      await expectation;

      expect(transport.requests, 1);
    },
  );
}
