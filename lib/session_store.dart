import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedCredentials {
  const SavedCredentials({
    required this.serverUrl,
    required this.securityToken,
  });

  final String serverUrl;
  final String securityToken;
}

/// Credential cleanup or its durable guard could not be confirmed.
class LogoutPendingException implements Exception {
  const LogoutPendingException();
}

class SessionStore {
  SessionStore({
    FlutterSecureStorage? storage,
    SharedPreferencesAsync? preferences,
  })
    : _storage = storage ?? const FlutterSecureStorage(),
      _injectedPreferences = preferences;

  final FlutterSecureStorage _storage;
  final SharedPreferencesAsync? _injectedPreferences;
  late final SharedPreferencesAsync _preferences =
      _injectedPreferences ?? SharedPreferencesAsync();
  static const logoutPendingKey = 'spookyfolio.logoutPending.v1';
  static const _key = 'spookyfolio.credentials.v1';
  static const _logoutMarker = 'spookyfolio.logout.pending.v1';

  Future<SavedCredentials?> read() async {
    try {
      if (await _preferences.getBool(logoutPendingKey) == true) {
        await clear();
        return null;
      }
    } catch (_) {
      // If the guard cannot be read, do not attempt automatic authentication.
      throw const LogoutPendingException();
    }
    final value = await _storage.read(key: _key);
    if (value == null) return null;
    if (value == _logoutMarker) {
      try {
        await clear();
      } catch (_) {
        throw const LogoutPendingException();
      }
      return null;
    }
    try {
      final object = jsonDecode(value);
      if (object is! Map<String, dynamic>) return null;
      final url = object['url'];
      final token = object['token'];
      if (url is! String || token is! String || url.isEmpty || token.isEmpty) {
        return null;
      }
      return SavedCredentials(serverUrl: url, securityToken: token);
    } on FormatException {
      return null;
    }
  }

  Future<void> save(SavedCredentials value) async {
    await _storage.write(
      key: _key,
      value: jsonEncode({'url': value.serverUrl, 'token': value.securityToken}),
    );
    await _preferences.remove(logoutPendingKey);
  }

  Future<void> clear() async {
    // Preferences are only a secondary guard, not a guarantee of durable
    // storage. Independently replace the token itself with a non-secret
    // marker before deleting it. A restart can recognize either marker.
    try {
      await _preferences.setBool(logoutPendingKey, true);
    } catch (_) {
      // Still attempt secure storage cleanup.
    }
    try {
      await _storage.write(key: _key, value: _logoutMarker);
    } catch (_) {
      // Deletion may work even when overwriting fails.
    }
    await _storage.delete(key: _key);
    if (await _storage.read(key: _key) != null) {
      throw StateError('Credential deletion unconfirmed');
    }
    await _preferences.remove(logoutPendingKey);
  }
}
