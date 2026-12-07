import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/app_locale_controller.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';

void main() {
  test('all catalogs match the English keys and placeholders', () {
    Map<String, dynamic> read(String language) =>
        jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync())
            as Map<String, dynamic>;
    final english = read('en');
    final keys = english.keys.where((key) => !key.startsWith('@')).toSet();
    final placeholder = RegExp(r'\{(\w+)\}');
    expect(
      AppLocalizations.supportedLocales
          .map((locale) => locale.languageCode)
          .toSet(),
      AppLocaleController.languages,
    );
    expect(AppLocalizations.supportedLocales.first, const Locale('en'));
    for (final language in AppLocaleController.languages) {
      final catalog = read(language);
      expect(
        catalog.keys.where((key) => !key.startsWith('@')).toSet(),
        keys,
        reason: language,
      );
      for (final key in keys) {
        final value = catalog[key] as String;
        expect(value.trim(), isNotEmpty, reason: '$language/$key');
        expect(
          placeholder.allMatches(value).map((m) => m[1]).toSet(),
          placeholder
              .allMatches(english[key] as String)
              .map((m) => m[1])
              .toSet(),
          reason: '$language/$key',
        );
      }
    }
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('loads application catalog for $locale', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          home: Builder(
            builder: (context) {
              final strings = AppLocalizations.of(context)!;
              expect(strings.localeName, locale.languageCode);
              return Text(strings.holdingsCount(37));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('37'), findsOneWidget);
    });
  }
}
