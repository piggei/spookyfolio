import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'auth_client.dart';
import 'l10n/generated/app_localizations.dart';
import 'registration_client.dart';
import 'request_failure.dart';
import 'server_client.dart';

class LocalizedRequestFailure {
  const LocalizedRequestFailure(
    this.kind, {
    this.statusCode,
    this.technicalType,
  });

  final RequestFailureKind kind;
  final int? statusCode;
  final String? technicalType;

  factory LocalizedRequestFailure.from(Object error) {
    final RequestFailureKind kind;
    int? status;
    if (error is RequestFormatException) {
      kind = error.kind;
    } else if (error is AuthException) {
      kind = error.kind ?? RequestFailureKind.unexpected;
      status = error.statusCode;
    } else if (error is RegistrationException) {
      kind = error.kind ?? RequestFailureKind.unexpected;
      status = error.statusCode;
    } else if (error is ServerHttpException) {
      kind = RequestFailureKind.http;
      status = error.statusCode;
    } else if (error is FormatException) {
      kind = RequestFailureKind.invalidJson;
    } else if (error is TimeoutException) {
      kind = RequestFailureKind.timeout;
    } else if (error is TlsException) {
      kind = RequestFailureKind.tls;
    } else if (error is SocketException || error is http.ClientException) {
      kind = RequestFailureKind.network;
    } else {
      kind = RequestFailureKind.unexpected;
    }
    return LocalizedRequestFailure(
      kind,
      statusCode: status,
      technicalType: kind == RequestFailureKind.unexpected
          ? error.runtimeType.toString()
          : null,
    );
  }

  String message(
    AppLocalizations l10n, {
    bool registration = false,
    bool signIn = false,
  }) {
    final text = switch (kind) {
      RequestFailureKind.invalidAddress => l10n.errorInvalidAddress,
      RequestFailureKind.missingToken => l10n.authMissingToken,
      RequestFailureKind.invalidToken => l10n.errorInvalidToken,
      RequestFailureKind.registrationUnavailable =>
        l10n.registrationUnavailable,
      RequestFailureKind.http =>
        statusCode == null ? l10n.errorUnexpected : l10n.errorHttp(statusCode!),
      RequestFailureKind.contentType => l10n.errorContentType,
      RequestFailureKind.responseSize => l10n.errorResponseSize,
      RequestFailureKind.invalidResponse => l10n.errorInvalidResponse,
      RequestFailureKind.invalidJson => l10n.errorInvalidJson,
      RequestFailureKind.timeout => l10n.errorTimeout,
      RequestFailureKind.tls => l10n.errorTls,
      RequestFailureKind.network => l10n.errorNetwork,
      RequestFailureKind.storage => l10n.registrationStorageFailed,
      RequestFailureKind.signIn => l10n.registrationSignInFailed,
      RequestFailureKind.unexpected =>
        registration
            ? (technicalType == null
                  ? l10n.errorUnexpected
                  : l10n.registrationUnexpected(technicalType!))
            : signIn
            ? l10n.authSignInFailed
            : l10n.connectionFailed,
    };
    // A failed or malformed POST response does not prove that no account exists.
    if (registration &&
        kind != RequestFailureKind.registrationUnavailable &&
        kind != RequestFailureKind.invalidAddress &&
        kind != RequestFailureKind.storage &&
        kind != RequestFailureKind.signIn) {
      return '$text ${l10n.registrationUncertain}';
    }
    return text;
  }
}
