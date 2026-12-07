import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_locale_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('defaults, independent persistence and system reset', () async {
    final controller = AppLocaleController();
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.locale, isNull);
    expect(controller.regionalLocale, isNull);
    await controller.setLanguage('it');
    expect(controller.regionalLocale, isNull);
    await controller.setRegionalFormat('en-GB');
    final restored = AppLocaleController();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.locale, const Locale('it'));
    expect(restored.regionalLocale, const Locale('en', 'GB'));
    await restored.setLanguage('system');
    expect(restored.regionalLocale, const Locale('en', 'GB'));
    await restored.setRegionalFormat('system');
    await controller.load();
    expect(controller.locale, isNull);
    expect(controller.regionalLocale, isNull);
  });

  test('invalid stored preferences fall back independently', () async {
    final storage = SharedPreferencesAsync();
    await storage.setString(AppLocaleController.languageKey, 'invalid');
    await storage.setString(AppLocaleController.regionalFormatKey, 'it-IT');
    final controller = AppLocaleController();
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.locale, isNull);
    expect(controller.regionalLocale, const Locale('it', 'IT'));
    await storage.setString(AppLocaleController.regionalFormatKey, 'invalid');
    await controller.load();
    expect(controller.regionalLocale, isNull);
  });

  test('queued writes retain order and recover after invalid input', () async {
    final controller = AppLocaleController();
    addTearDown(controller.dispose);
    final first = controller.setLanguage('it');
    final invalid = expectLater(
      controller.setLanguage('invalid'),
      throwsArgumentError,
    );
    final last = controller.setLanguage('de');
    final region = controller.setRegionalFormat('it-IT');
    await Future.wait([first, invalid, last, region]);
    expect(controller.language, 'de');
    expect(controller.regionalFormat, 'it-IT');
    final storage = SharedPreferencesAsync();
    expect(await storage.getString(AppLocaleController.languageKey), 'de');
    await expectLater(
      controller.setRegionalFormat('invalid'),
      throwsArgumentError,
    );
    expect(controller.regionalFormat, 'it-IT');
  });
}
