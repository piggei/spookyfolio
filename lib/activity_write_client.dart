import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'server_client.dart';

/// A write may have reached the backend without a verifiable result.
/// Never retry automatically.
class ActivityWriteOutcomeUnknownException implements Exception {
  const ActivityWriteOutcomeUnknownException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ActivityWriteException implements Exception {
  const ActivityWriteException(
    this.message, {
    this.statusCode,
    this.code,
    this.details,
  });
  final String message;
  final int? statusCode;
  final String? code;
  final Map<String, dynamic>? details;

  /// A 409 alone is never sufficient to authorize a confirmation retry.
  /// Only a complete, validated server challenge can be shown to the user.
  Map<String, dynamic>? get validatedCashConfirmation {
    if (statusCode != 409 || code != 'CASH_CONFIRMATION_REQUIRED') {
      return null;
    }
    final accountId = details?['accountId'];
    final revision = details?['revision'];
    final date = details?['negativeBalanceDate'];
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (accountId is! String ||
        !uuid.hasMatch(accountId) ||
        revision is! int ||
        revision < 0 ||
        revision > 2147483647 ||
        date is! String ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      return null;
    }
    final parsed = DateTime.tryParse(date);
    if (parsed == null ||
        '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}' !=
            date) {
      return null;
    }
    return Map.unmodifiable({
      'confirmNegativeBalance': true,
      'cashRevisions': {accountId: revision},
    });
  }

  bool get requiresCashConfirmation => validatedCashConfirmation != null;

  @override
  String toString() => message;
}

/// REST transport only. UI authorization and DTO validation are separate layers.
/// Never retries mutations automatically after network failure or timeout.
class ActivityWriteClient {
  ActivityWriteClient({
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
  }) => _send('POST', serverUrl, jwt, '/api/v1/activities', payload);

  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String activityId,
    required Map<String, dynamic> payload,
  }) async => _send(
    'PUT',
    serverUrl,
    jwt,
    '/api/v1/activities/${_id(activityId)}',
    payload,
  );

  Future<Map<String, dynamic>> delete({
    required String serverUrl,
    required String jwt,
    required String activityId,
    Map<String, dynamic> confirmation = const {},
  }) async => _send(
    'DELETE',
    serverUrl,
    jwt,
    '/api/v1/activities/${_id(activityId)}',
    confirmation,
  );

  static String _id(String id) {
    if (!_idPattern.hasMatch(id)) {
      throw const FormatException('Invalid activity ID');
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
      throw const ActivityWriteOutcomeUnknownException(
        'Request timed out. Check the activity list before trying again.',
      );
    } on SocketException {
      throw const ActivityWriteOutcomeUnknownException(
        'Connection interrupted. Check the activity list before trying again.',
      );
    } on http.ClientException {
      throw const ActivityWriteOutcomeUnknownException(
        'Connection failed. Check the activity list before trying again.',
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
    // A server or gateway can fail after committing the mutation. Do not
    // interpret even a structured 5xx body as proof of rejection.
    if (response.statusCode >= 500) {
      throw ActivityWriteOutcomeUnknownException(
        'Server result uncertain. Check the activity list before trying again.',
        statusCode: response.statusCode,
      );
    }
    if (response.contentLength != null &&
        response.contentLength! > _maxResponseBytes) {
      throw const ActivityWriteOutcomeUnknownException(
        'The server response exceeded the size limit. '
        'Check the activity list before trying again.',
      );
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxResponseBytes) {
        throw const ActivityWriteOutcomeUnknownException(
          'The server response exceeded the size limit. '
          'Check the activity list before trying again.',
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
          throw const ActivityWriteOutcomeUnknownException(
            'Invalid server response. Check the activity list before trying again.',
          );
        }
        // Preserve the HTTP status when an error body is malformed.
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final raw = data?['message'];
      final message = raw is String
          ? raw
          : 'Request failed (HTTP ${response.statusCode})';
      throw ActivityWriteException(
        message,
        statusCode: response.statusCode,
        code: data?['code'] is String ? data!['code'] as String : null,
        details: data,
      );
    }
    if (contentType != 'application/json' || data == null) {
      throw const ActivityWriteOutcomeUnknownException(
        'Unverifiable server response. Check the activity list before trying again.',
      );
    }
    return data;
  }
}
