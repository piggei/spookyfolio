import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/session_store.dart';

const credentialKey = 'spookyfolio.credentials.v1';
const saved = SavedCredentials(
  serverUrl: 'https://example.test',
  securityToken: 'test-token',
);

class FailingDeleteStorage extends FlutterSecureStorage {
  bool failDelete = true;
  bool ignoreDelete = false;

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failDelete) throw StateError('Storage unavailable');
    if (!ignoreDelete) {
      await super.delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
  }
}

class FailingPreferences extends SharedPreferencesAsync {
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<bool?> getBool(String key) async {
    if (failRead) throw StateError('Preferences unavailable');
    return super.getBool(key);
  }

  @override
  Future<void> setBool(String key, bool value) async {
    if (failWrite) throw StateError('Preferences unavailable');
    await super.setBool(key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('legacy saved credentials remain compatible', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: credentialKey,
      value: '{"url":"https://example.test","token":"test-token"}',
    );
    final credentials = await SessionStore().read();
    expect(credentials?.serverUrl, saved.serverUrl);
    expect(credentials?.securityToken, saved.securityToken);
  });

  test('failed deletion prevents restore across store instances', () async {
    final storage = FailingDeleteStorage();
    final store = SessionStore(storage: storage);
    await store.save(saved);
    await expectLater(store.clear(), throwsStateError);

    expect(await storage.read(key: credentialKey), isNotNull);
    expect(
      await SharedPreferencesAsync().getBool(SessionStore.logoutPendingKey),
      isTrue,
    );

    final restarted = SessionStore(storage: storage);
    await expectLater(restarted.read(), throwsA(isA<LogoutPendingException>()));
    storage.failDelete = false;
    expect(await restarted.read(), isNull);
    expect(await storage.read(key: credentialKey), isNull);
    expect(
      await SharedPreferencesAsync().getBool(SessionStore.logoutPendingKey),
      isNull,
    );
    await restarted.save(saved);
    expect((await SessionStore().read())?.securityToken, saved.securityToken);
  });

  test('silent deletion failure does not clear logout guard', () async {
    final storage = FailingDeleteStorage()
      ..failDelete = false
      ..ignoreDelete = true;
    final store = SessionStore(storage: storage);
    await store.save(saved);
    await expectLater(store.clear(), throwsStateError);
    await expectLater(
      SessionStore(storage: storage).read(),
      throwsA(isA<LogoutPendingException>()),
    );
  });

  test('unavailable guard prevents automatic credential restore', () async {
    final preferences = FailingPreferences();
    final store = SessionStore(preferences: preferences);
    await store.save(saved);
    preferences.failRead = true;
    await expectLater(store.read(), throwsA(isA<LogoutPendingException>()));
  });

  test('guard write failure still attempts secure deletion', () async {
    final preferences = FailingPreferences();
    final store = SessionStore(preferences: preferences);
    await store.save(saved);
    preferences.failWrite = true;
    await store.clear();
    expect(await const FlutterSecureStorage().read(key: credentialKey), isNull);
    expect(await SessionStore().read(), isNull);
  });
}
