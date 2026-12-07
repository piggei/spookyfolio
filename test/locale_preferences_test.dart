import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_locale_controller.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/locale_preferences.dart';
import 'package:spookyfolio/regional_format_scope.dart';

Widget preferencesApp(AppLocaleController controller, {double textScale = 1}) =>
    AnimatedBuilder(
      animation: controller,
      builder: (context, child) => RegionalFormatScope(
        controller: controller,
        child: MaterialApp(
          locale: controller.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: LocalePreferences()),
          ),
        ),
      ),
    );

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('selectors update independent preferences', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('en', 'US'),
    ];

    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);

    final controller = AppLocaleController();
    addTearDown(controller.dispose);

    await controller.setLanguage('en');

    await tester.pumpWidget(preferencesApp(controller));
    await tester.pumpAndSettle();

    final selectors = find.byType(DropdownButton<String>);

    expect(selectors, findsNWidgets(2));

    await tester.tap(selectors.at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Italiano').last);
    await tester.pumpAndSettle();

    expect(controller.language, 'it');
    expect(controller.regionalFormat, 'system');
    expect(find.text('Lingua'), findsOneWidget);
    expect(find.text('Formato regionale'), findsOneWidget);

    await tester.tap(selectors.at(1));
    await tester.pumpAndSettle();

    await tester.tap(find.text('en-GB').last);
    await tester.pumpAndSettle();

    expect(controller.language, 'it');
    expect(controller.regionalFormat, 'en-GB');

    await tester.tap(selectors.at(0));
    await tester.pumpAndSettle();
    final scrollables = find.byType(Scrollable);
    expect(scrollables, findsNWidgets(2));

    final menuState = tester.state<ScrollableState>(scrollables.last);

    menuState.position.jumpTo(menuState.position.minScrollExtent);

    await tester.pumpAndSettle();

    final systemOption = find.text('Predefinito di sistema').hitTestable();

    expect(systemOption, findsOneWidget);

    await tester.tap(systemOption);
    await tester.pumpAndSettle();

    expect(controller.language, 'system');
    expect(controller.regionalFormat, 'en-GB');

    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final language in AppLocaleController.languages) {
    testWidgets('preferences fit narrow display for $language', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = AppLocaleController();
      addTearDown(controller.dispose);

      await controller.setLanguage(language);

      await tester.pumpWidget(preferencesApp(controller, textScale: 1.3));
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButton<String>), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
