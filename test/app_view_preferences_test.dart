import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_view_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('defaults inherit server settings independently', () async {
    final controller = AppViewPreferences();
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.forcePresentation, isFalse);
    expect(controller.forceZen, isFalse);
    for (final server in [false, true]) {
      expect(controller.presentationEnabled(server), server);
      expect(controller.zenEnabled(server), server);
    }
  });

  test(
    'local preferences persist independently across controller instances',
    () async {
      final controller = AppViewPreferences();
      addTearDown(controller.dispose);
      await controller.setPresentation(true);
      expect(controller.forceZen, isFalse);
      await controller.setZen(true);

      final restored = AppViewPreferences();
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.forcePresentation, isTrue);
      expect(restored.forceZen, isTrue);
      await restored.setPresentation(false);
      expect(restored.forceZen, isTrue);
      await controller.load();
      expect(controller.forcePresentation, isFalse);
      expect(controller.forceZen, isTrue);
    },
  );

  test('local choices never override active server restrictions', () async {
    final controller = AppViewPreferences();
    addTearDown(controller.dispose);
    for (final local in [false, true]) {
      await controller.setPresentation(local);
      await controller.setZen(local);
      for (final server in [false, true]) {
        expect(controller.presentationEnabled(server), server || local);
        expect(controller.zenEnabled(server), server || local);
      }
    }
  });

  test(
    'queued writes preserve ordering and notify on actual changes',
    () async {
      final controller = AppViewPreferences();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);
      await Future.wait([
        controller.setZen(true),
        controller.setPresentation(true),
        controller.setZen(false),
        controller.setZen(false),
      ]);
      expect(notifications, 3);
      expect(controller.forceZen, isFalse);
      expect(controller.forcePresentation, isTrue);
      final storage = SharedPreferencesAsync();
      expect(
        await storage.getString('${AppViewPreferences.zenKey}.choice'),
        'followServer',
      );
      expect(
        await storage.getString('${AppViewPreferences.presentationKey}.choice'),
        'enabled',
      );
    },
  );
  test('legacy booleans migrate and explicit disabled persists', () async {
    final storage = SharedPreferencesAsync();
    await storage.setBool(AppViewPreferences.presentationKey, true);
    await storage.setBool(AppViewPreferences.zenKey, false);
    final controller = AppViewPreferences();
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.presentationChoice, DisplayPreference.enabled);
    expect(controller.zenChoice, DisplayPreference.followServer);
    await controller.setPresentationChoice(DisplayPreference.disabled);
    await controller.setZenChoice(DisplayPreference.disabled);
    final restored = AppViewPreferences();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.presentationChoice, DisplayPreference.disabled);
    expect(restored.zenChoice, DisplayPreference.disabled);
    expect(restored.presentationEnabled(false), isFalse);
    expect(restored.presentationEnabled(true), isTrue);
    expect(restored.zenEnabled(true), isFalse);
  });
}
