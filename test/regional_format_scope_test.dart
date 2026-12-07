import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_locale_controller.dart';
import 'package:spookyfolio/display_format.dart';
import 'package:spookyfolio/regional_format_scope.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('language and financial format update independently', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final controller = AppLocaleController();
    addTearDown(controller.dispose);
    await controller.setLanguage('en');
    await controller.setRegionalFormat('it-IT');
    await tester.pumpWidget(
      AnimatedBuilder(
        animation: controller,
        builder: (context, child) => RegionalFormatScope(
          controller: controller,
          child: MaterialApp(
            locale: controller.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: appLocalizationDelegates,
            home: Builder(
              builder: (context) => Column(
                children: [
                  Text(AppLocalizations.of(context)!.commonSave),
                  Text(DisplayFormat.of(context).money(1250.75, 'EUR')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('1.250,75 EUR'), findsOneWidget);
    await controller.setLanguage('it');
    await tester.pumpAndSettle();
    expect(find.text('Salva'), findsOneWidget);
    expect(find.text('1.250,75 EUR'), findsOneWidget);
    await controller.setRegionalFormat('en-GB');
    await tester.pumpAndSettle();
    expect(find.text('Salva'), findsOneWidget);
    expect(find.text('1,250.75 EUR'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
