import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:spookyfolio/about_page.dart';
import 'package:spookyfolio/app_localization_delegates.dart';

void main() {
  testWidgets('debug label does not depend on Android package suffix', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Spookyfolio',
      packageName: 'io.github.piggei.spookyfolio',
      version: '0.5.2',
      buildNumber: '45',
      buildSignature: '',
    );
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: SpookyfolioAboutPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('v0.5.2'), findsOneWidget);
    expect(find.textContaining('(Debug)'), findsOneWidget);
  });
}
