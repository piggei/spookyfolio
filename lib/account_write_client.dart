import 'account_balance_failure.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'server_client.dart';

class AccountWriteOutcomeUnknownException implements Exception {
  const AccountWriteOutcomeUnknownException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AccountWriteException implements Exception {
  const AccountWriteException(this.message, {this.statusCode, this.issue});
  final AccountBalanceIssue? issue;
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// REST transport only. UI authorization and DTO validation are separate layers.
/// Never retries mutations automatically after network failure or timeout.
class AccountWriteClient {
  AccountWriteClient({
    HttpClientFactory? clientFactory,
    Duration timeout = const Duration(seconds: 20),
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _timeout = timeout {
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive');
    }
  }

  final HttpClientFactory _clientFactory;
  final Duration _timeout;
  static const _maxResponseBytes = 1024 * 1024;
  static final _idPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  Future<Map<String, dynamic>> create({
    required String serverUrl,
    required String jwt,
    required Map<String, dynamic> payload,
  }) => _send('POST', serverUrl, jwt, '/api/v1/accounts', payload);

  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String accountId,
    required Map<String, dynamic> payload,
  }) async => _send(
    'PUT',
    serverUrl,
    jwt,
    '/api/v1/accounts/${_id(accountId)}',
    payload,
  );

  Future<Map<String, dynamic>> delete({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async => _send(
    'DELETE',
    serverUrl,
    jwt,
    '/api/v1/accounts/${_id(accountId)}',
    const {},
  );

  static String _id(String id) {
    if (!_idPattern.hasMatch(id)) {
      throw const FormatException('Invalid account ID');
    }
    return id;
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String serverUrl,
    String jwt,
    String path,
    Map<String, dynamic> payload,
  ) async {
    if (jwt.isEmpty || jwt.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('Invalid session token');
    }
    final uri = ServerClient.infoUri(serverUrl).replace(path: path);
    final encoded = jsonEncode(payload);
    final client = _clientFactory();
    try {
      return await _request(
        client,
        method,
        uri,
        jwt,
        encoded,
      ).timeout(_timeout);
    } on TimeoutException {
      throw const AccountWriteOutcomeUnknownException(
        'Request timed out. Check the account list before trying again.',
      );
    } on SocketException {
      throw const AccountWriteOutcomeUnknownException(
        'Connection interrupted. Check the account list before trying again.',
      );
    } on http.ClientException {
      throw const AccountWriteOutcomeUnknownException(
        'Connection failed. Check the account list before trying again.',
      );
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> _request(
    http.Client client,
    String method,
    Uri uri,
    String jwt,
    String encoded,
  ) async {
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers[HttpHeaders.acceptHeader] = 'application/json'
      ..headers[HttpHeaders.authorizationHeader] = 'Bearer $jwt'
      ..headers[HttpHeaders.contentTypeHeader] = 'application/json'
      ..body = encoded;
    final response = await client.send(request);
    if (response.contentLength != null &&
        response.contentLength! > _maxResponseBytes) {
      throw const AccountWriteOutcomeUnknownException(
        'The server response exceeded the size limit. '
        'Check the account list before trying again.',
      );
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxResponseBytes) {
        throw const AccountWriteOutcomeUnknownException(
          'The server response exceeded the size limit. '
          'Check the account list before trying again.',
        );
      }
      bytes.addAll(chunk);
    }
    final contentType = response.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    Map<String, dynamic>? data;
    if (contentType == 'application/json' && bytes.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map<String, dynamic>) {
          data = decoded;
        } else if (response.statusCode >= 200 && response.statusCode < 300) {
          throw const FormatException('Invalid API response');
        }
      } on FormatException {
        if (response.statusCode >= 200 && response.statusCode < 300) {
          throw const AccountWriteOutcomeUnknownException(
            'Invalid server response. Check the account list before trying again.',
          );
        }
        // Preserve the HTTP status when an error body is malformed.
      }
    }
    if (response.statusCode >= 500) {
      throw const AccountWriteOutcomeUnknownException(
        'The server failed while processing the request. Refresh accounts before trying again.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final raw = data?['message'];
      final message = raw is String
          ? raw
          : 'Request failed (HTTP ${response.statusCode})';
      throw AccountWriteException(message, statusCode: response.statusCode);
    }
    if (contentType != 'application/json' || data == null) {
      throw const AccountWriteOutcomeUnknownException(
        'Unverifiable server response. Check the account list before trying again.',
      );
    }
    return data;
  }
}
