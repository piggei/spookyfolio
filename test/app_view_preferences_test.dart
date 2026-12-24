import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_view_preferences.dart';

class NavigationTestStorage extends SharedPreferencesAsync {
  NavigationTestStorage({this.writeStarted, this.writeGate});

  final failedReads = <String>{};
  final failedWrites = <String>{};

  final Completer<void>? writeStarted;
  final Completer<void>? writeGate;

  @override
  Future<bool?> getBool(String key) async {
    if (failedReads.contains(key)) {
      throw StateError('Navigation preference read failed');
    }
    return super.getBool(key);
  }

  @override
  Future<void> setBool(String key, bool value) async {
    if (failedWrites.contains(key)) {
      throw StateError('Navigation preference write failed');
    }

    final gate = writeGate;
    if (gate != null) {
      writeStarted?.complete();
      await gate.future;
    }

    await super.setBool(key, value);
  }
}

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

  group('local navigation preferences', () {
    test('both destinations are visible by default', () async {
      final controller = AppViewPreferences();
      addTearDown(controller.dispose);

      expect(controller.showPnl, isTrue);
      expect(controller.showTargets, isTrue);

      await controller.load();

      expect(controller.showPnl, isTrue);
      expect(controller.showTargets, isTrue);
    });

    test('all visibility combinations persist independently', () async {
      final controller = AppViewPreferences();
      addTearDown(controller.dispose);

      for (final pnl in [false, true]) {
        for (final targets in [false, true]) {
          await controller.setShowPnl(pnl);
          await controller.setShowTargets(targets);

          final restored = AppViewPreferences();
          try {
            await restored.load();
            expect(restored.showPnl, pnl);
            expect(restored.showTargets, targets);
          } finally {
            restored.dispose();
          }
        }
      }
    });

    test('navigation changes preserve display choices', () async {
      final controller = AppViewPreferences();
      addTearDown(controller.dispose);

      await controller.setZenChoice(DisplayPreference.disabled);
      await controller.setPresentationChoice(DisplayPreference.enabled);

      await controller.setShowPnl(false);
      expect(controller.showTargets, isTrue);

      await controller.setShowTargets(false);
      expect(controller.showPnl, isFalse);

      expect(controller.zenChoice, DisplayPreference.disabled);
      expect(controller.presentationChoice, DisplayPreference.enabled);

      await controller.setZenChoice(DisplayPreference.enabled);
      await controller.setPresentationChoice(DisplayPreference.disabled);

      expect(controller.showPnl, isFalse);
      expect(controller.showTargets, isFalse);
      expect(controller.presentationEnabled(true), isTrue);
    });

    test(
      'queued writes preserve order and avoid duplicate notifications',
      () async {
        final controller = AppViewPreferences();
        addTearDown(controller.dispose);

        var notifications = 0;
        controller.addListener(() => notifications++);

        await Future.wait([
          controller.setShowPnl(false),
          controller.setShowTargets(false),
          controller.setShowPnl(true),
          controller.setShowPnl(true),
        ]);

        expect(notifications, 3);
        expect(controller.showPnl, isTrue);
        expect(controller.showTargets, isFalse);

        final storage = SharedPreferencesAsync();
        expect(await storage.getBool(AppViewPreferences.showPnlKey), isTrue);
        expect(
          await storage.getBool(AppViewPreferences.showTargetsKey),
          isFalse,
        );
      },
    );

    test(
      'stored navigation values are restored without display changes',
      () async {
        final storage = SharedPreferencesAsync();

        await storage.setBool(AppViewPreferences.showPnlKey, false);
        await storage.setBool(AppViewPreferences.showTargetsKey, true);

        final controller = AppViewPreferences();
        addTearDown(controller.dispose);

        await controller.load();

        expect(controller.showPnl, isFalse);
        expect(controller.showTargets, isTrue);
        expect(controller.zenChoice, DisplayPreference.followServer);
        expect(controller.presentationChoice, DisplayPreference.followServer);
      },
    );
  });

  group('navigation persistence edge cases', () {
    test('failed PnL read preserves its value and restores targets', () async {
      final storage = NavigationTestStorage();
      final controller = AppViewPreferences(preferences: storage);
      addTearDown(controller.dispose);

      await controller.setShowPnl(false);
      await storage.setBool(AppViewPreferences.showPnlKey, true);
      await storage.setBool(AppViewPreferences.showTargetsKey, false);

      storage.failedReads.add(AppViewPreferences.showPnlKey);

      await controller.load();

      expect(controller.showPnl, isFalse);
      expect(controller.showTargets, isFalse);

      storage.failedReads.clear();
      await controller.load();

      expect(controller.showPnl, isTrue);
      expect(controller.showTargets, isFalse);
    });

    test('failed targets read does not prevent PnL restoration', () async {
      final storage = NavigationTestStorage();
      final controller = AppViewPreferences(preferences: storage);
      addTearDown(controller.dispose);

      await controller.setShowTargets(false);
      await storage.setBool(AppViewPreferences.showTargetsKey, true);
      await storage.setBool(AppViewPreferences.showPnlKey, false);

      storage.failedReads.add(AppViewPreferences.showTargetsKey);

      await controller.load();

      expect(controller.showPnl, isFalse);
      expect(controller.showTargets, isFalse);

      storage.failedReads.clear();
      await controller.load();

      expect(controller.showPnl, isFalse);
      expect(controller.showTargets, isTrue);
    });

    test('failed writes preserve state and the queue remains usable', () async {
      final storage = NavigationTestStorage();
      final controller = AppViewPreferences(preferences: storage);
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);

      storage.failedWrites.add(AppViewPreferences.showPnlKey);

      await expectLater(controller.setShowPnl(false), throwsStateError);

      expect(controller.showPnl, isTrue);
      expect(notifications, 0);
      expect(await storage.getBool(AppViewPreferences.showPnlKey), isNull);

      await controller.setShowTargets(false);

      expect(controller.showTargets, isFalse);
      expect(notifications, 1);

      storage.failedWrites.clear();
      await controller.setShowPnl(false);

      expect(controller.showPnl, isFalse);
      expect(notifications, 2);

      storage.failedWrites.add(AppViewPreferences.showTargetsKey);

      await expectLater(controller.setShowTargets(true), throwsStateError);

      expect(controller.showTargets, isFalse);
      expect(notifications, 2);

      storage.failedWrites.clear();
      await controller.setShowTargets(true);

      expect(controller.showTargets, isTrue);
      expect(notifications, 3);
    });

    test('dispose prevents late notifications and queued writes', () async {
      final storage = NavigationTestStorage(
        writeStarted: Completer<void>(),
        writeGate: Completer<void>(),
      );

      final controller = AppViewPreferences(preferences: storage);

      var notifications = 0;
      controller.addListener(() => notifications++);

      final pending = controller.setShowPnl(false);
      await storage.writeStarted!.future;

      final queued = controller.setShowTargets(false);

      controller.dispose();

      storage.writeGate!.complete();

      await pending;
      await queued;

      expect(notifications, 0);
      expect(controller.showPnl, isTrue);
      expect(controller.showTargets, isTrue);

      expect(await storage.getBool(AppViewPreferences.showPnlKey), isFalse);

      expect(await storage.getBool(AppViewPreferences.showTargetsKey), isNull);
    });
  });
}
