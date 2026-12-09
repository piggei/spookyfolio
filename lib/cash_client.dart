import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'server_client.dart';
import 'cash_models.dart';

enum CashFailureKind {
  unknown,
  http,
  responseSize,
  invalidResponse,
  timeout,
  network,
  sessionExpired,
  invalidContext,
  accessDenied,
  historyChanged,
  currencyChanged,
  linkedEvent,
  resultUnverified,
}

class CashFailure implements Exception {
  const CashFailure(
    this.message, {
    this.status,
    this.details = const {},
    this.uncertain = false,
    this.kind = CashFailureKind.unknown,
  });
  final String message;
  final int? status;
  final Map<String, dynamic> details;
  final bool uncertain;
  final CashFailureKind kind;
  @override
  String toString() => message;
}

class CashUnsupported implements Exception {
  const CashUnsupported();
}

class CashClient {
  CashClient({
    HttpClientFactory? clientFactory,
    this.timeout = const Duration(seconds: 20),
  }) : factory = clientFactory ?? http.Client.new;
  final HttpClientFactory factory;
  final Duration timeout;
  Future<Map<String, dynamic>> send({
    required String serverUrl,
    required String jwt,
    required String method,
    required String path,
    Map<String, dynamic>? payload,
    bool allowEmpty = false,
  }) async {
    if (jwt.isEmpty || jwt.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('Invalid session');
    }
    final uri = ServerClient.infoUri(serverUrl).replace(path: path);
    final client = factory();
    final mutating = method != 'GET';
    try {
      return await (() async {
        final request = http.Request(method, uri)
          ..followRedirects = false
          ..headers.addAll({
            'authorization': 'Bearer $jwt',
            'accept': 'application/json',
            'content-type': 'application/json',
          });
        if (payload != null) request.body = jsonEncode(payload);
        final response = await client.send(request);
        final bytes = <int>[];
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > 2 * 1024 * 1024) {
            throw CashFailure(
              'Cash response exceeds the limit. Reload before continuing.',
              kind: CashFailureKind.responseSize,
              uncertain: mutating,
            );
          }
          bytes.addAll(chunk);
        }
        Map<String, dynamic>? data;
        try {
          if (bytes.isNotEmpty &&
              response.headers['content-type']
                      ?.split(';')
                      .first
                      .trim()
                      .toLowerCase() ==
                  'application/json') {
            final decoded = jsonDecode(utf8.decode(bytes));
            if (decoded is Map<String, dynamic>) data = decoded;
          }
        } catch (_) {
          /* Status still distinguishes a refusal from an uncertain success. */
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw CashFailure(
            data?['message'] is String
                ? data!['message'] as String
                : 'Cash request failed (HTTP ${response.statusCode}).',
            status: response.statusCode,
            kind: CashFailureKind.http,
            details: data ?? const {},
            uncertain: mutating && response.statusCode >= 500,
          );
        }
        if (allowEmpty && bytes.isEmpty) return const <String, dynamic>{};
        if (data == null) {
          throw CashFailure(
            'Incompatible Cash response. Reload before continuing.',
            kind: CashFailureKind.invalidResponse,
            uncertain: mutating,
          );
        }
        return data;
      })().timeout(timeout);
    } on TimeoutException {
      throw CashFailure(
        'Cash request timed out. Reload to verify its result.',
        kind: CashFailureKind.timeout,
        uncertain: mutating,
      );
    } on SocketException {
      throw CashFailure(
        'Cash connection interrupted. Reload to verify its result.',
        kind: CashFailureKind.network,
        uncertain: mutating,
      );
    } on http.ClientException {
      throw CashFailure(
        'Cash connection failed. Reload to verify its result.',
        kind: CashFailureKind.network,
        uncertain: mutating,
      );
    } catch (e) {
      if (e is CashFailure) rethrow;
      throw CashFailure(
        'Cash result could not be verified. Reload before continuing.',
        kind: CashFailureKind.resultUnverified,
        uncertain: mutating,
      );
    } finally {
      client.close();
    }
  }

  Future<CashSnapshot> get({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    final data = await send(
      serverUrl: serverUrl,
      jwt: jwt,
      method: 'GET',
      path: '/api/v1/account/${cashId(accountId)}/cash',
    );
    try {
      final s = CashSnapshot(data);
      if (s.accountId != accountId) {
        throw const FormatException('Cash identity mismatch');
      }
      return s;
    } catch (e) {
      if (e is CashFailure) rethrow;
      throw const CashFailure(
        'Incompatible Cash response.',
        kind: CashFailureKind.invalidResponse,
      );
    }
  }
}
