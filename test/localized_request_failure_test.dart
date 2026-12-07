import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/auth_client.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/localized_request_failure.dart';
import 'package:spookyfolio/registration_client.dart';
import 'package:spookyfolio/request_failure.dart';
import 'package:spookyfolio/server_client.dart';

Future<LocalizedRequestFailure> failure(Future<Object?> operation) async {
  try {
    await operation;
  } catch (error) {
    return LocalizedRequestFailure.from(error);
  }
  throw StateError('Expected request to fail');
}

void main() {
  const url = 'https://example.test';
  http.Response json(String body, int status) => http.Response(
    body,
    status,
    headers: {'content-type': 'application/json'},
  );

  test('actual auth responses retain typed failure distinctions', () async {
    for (final (response, kind) in <(http.Response, RequestFailureKind)>[
      (http.Response('', 401), RequestFailureKind.invalidToken),
      (http.Response('', 403), RequestFailureKind.invalidToken),
      (http.Response('', 500), RequestFailureKind.http),
      (http.Response('html', 201), RequestFailureKind.contentType),
      (json('x' * 65537, 201), RequestFailureKind.responseSize),
      (json('{', 201), RequestFailureKind.invalidJson),
      (json('{}', 201), RequestFailureKind.invalidResponse),
    ]) {
      final client = AuthClient(
        clientFactory: () => MockClient((_) async => response),
      );
      final result = await failure(
        client.authenticate(serverUrl: url, accessToken: 'test'),
      );
      expect(result.kind, kind);
      if (kind == RequestFailureKind.http) expect(result.statusCode, 500);
    }
  });

  test('server validation and HTTP responses use semantic kinds', () async {
    final client = ServerClient(
      clientFactory: () => MockClient((_) async => http.Response('', 403)),
    );
    expect(
      (await failure(client.inspect('http://8.8.8.8'))).kind,
      RequestFailureKind.invalidAddress,
    );
    final httpFailure = await failure(client.inspect(url));
    expect(httpFailure.kind, RequestFailureKind.http);
    expect(httpFailure.statusCode, 403);
  });

  test('registration distinguishes refusal from ambiguous outcomes', () async {
    final forbidden = RegistrationClient(
      clientFactory: () => MockClient((_) async => http.Response('', 403)),
    );
    final denied = await failure(forbidden.register(serverUrl: url));
    expect(denied.kind, RequestFailureKind.registrationUnavailable);
    final invalid = RegistrationClient(
      clientFactory: () => MockClient((_) async => json('{}', 201)),
    );
    final malformed = await failure(invalid.register(serverUrl: url));
    expect(malformed.kind, RequestFailureKind.invalidResponse);
    final failed = RegistrationClient(
      clientFactory: () => MockClient((_) async => http.Response('', 500)),
    );
    final httpFailure = await failure(failed.register(serverUrl: url));
    expect(httpFailure.kind, RequestFailureKind.http);
    expect(httpFailure.statusCode, 500);

    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);
      expect(
        denied.message(l10n, registration: true),
        l10n.registrationUnavailable,
      );
      for (final issue in [malformed, httpFailure]) {
        expect(
          issue.message(l10n, registration: true),
          contains(l10n.registrationUncertain),
        );
      }
      expect(httpFailure.message(l10n, registration: true), contains('500'));
      expect(l10n.portfolioMoreHoldings(23), contains('23'));
    }
  });

  test('transport and unexpected exceptions are not classified by text', () {
    final failures = <(Object, RequestFailureKind)>[
      (TimeoutException('arbitrary'), RequestFailureKind.timeout),
      (HandshakeException('arbitrary'), RequestFailureKind.tls),
      (const SocketException('arbitrary'), RequestFailureKind.network),
      (http.ClientException('arbitrary'), RequestFailureKind.network),
      (
        StateError('Invalid registration content type'),
        RequestFailureKind.unexpected,
      ),
    ];
    for (final (error, kind) in failures) {
      expect(LocalizedRequestFailure.from(error).kind, kind);
    }
  });
}
