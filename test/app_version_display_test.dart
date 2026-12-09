import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:spookyfolio/about_page.dart';
import 'package:spookyfolio/app_version_title.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void configurePackage({required bool debug}) {
    PackageInfo.setMockInitialValues(
      appName: 'Spookyfolio',
      packageName: debug
          ? 'io.github.piggei.spookyfolio.debug'
          : 'io.github.piggei.spookyfolio',
      version: '0.5.0',
      buildNumber: '42',
      buildSignature: '',
    );
  }

  Widget application(Widget child) {
    return MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );
  }

  for (final debug in [true, false]) {
    final variant = debug ? 'debug package' : 'standard package';

    testWidgets('$variant title excludes build number', (tester) async {
      configurePackage(debug: debug);

      await tester.pumpWidget(
        application(Scaffold(appBar: AppBar(title: const AppVersionTitle()))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Spookyfolio 0.5.0'), findsOneWidget);
      expect(find.textContaining('42'), findsNothing);
    });

    testWidgets('$variant About displays debug build information', (
      tester,
    ) async {
      configurePackage(debug: debug);

      await tester.pumpWidget(application(const SpookyfolioAboutPage()));
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(SpookyfolioAboutPage));
      final l10n = AppLocalizations.of(context)!;
      // A mock package identifier does not change Flutter's build mode.
      // Widget tests run in debug mode, even with the standard identifier.
      final expected = 'v0.5.0 - ${l10n.aboutBuild('42')} (Debug)';

      expect(find.text(expected), findsOneWidget);

      expect(find.textContaining('(Debug)'), findsOneWidget);
    });
  }
}
