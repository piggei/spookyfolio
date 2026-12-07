import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'invested_earned_navigation_test.dart' as fixture;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/display_format.dart';

class IncompleteApi extends fixture.Api {
  bool failure = false;
  final snapshot = const PortfolioSnapshot(holdings: [], hasError: true);
  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    if (failure) throw const PortfolioApiException('Actual portfolio failure');
    return snapshot;
  }
}

void main() {
  testWidgets(
    'Overview hides completeness banner but preserves missing values and real errors',
    (tester) async {
      final api = IncompleteApi();
      await tester.pumpWidget(fixture.app(api));
      await tester.pumpAndSettle();
      expect(find.text('—'), findsWidgets);
      expect(find.text('0.00 EUR'), findsNothing);
      await tester.drag(
        find.byKey(const ValueKey('overview-pull-refresh')),
        const Offset(0, -1800),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Ghostfolio reported incomplete portfolio data.'),
        findsNothing,
      );
      expect(api.snapshot.hasError, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      api.failure = true;
      await tester.pumpWidget(fixture.app(api));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(Scaffold).first),
      )!;
      expect(find.text(l10n.portfolioLoadFailed), findsOneWidget);
      expect(find.text('Actual portfolio failure'), findsNothing);
      expect(find.text(l10n.commonRetry), findsOneWidget);
    },
  );

  for (final locale in [const Locale('it', 'IT'), const Locale('en', 'US')]) {
    test(
      '$locale ordinary numbers capped at four decimals without false zeros',
      () {
        final f = DisplayFormat(locale), comma = locale.languageCode == 'it';
        expect(f.quantity('3.200000'), comma ? '3,2' : '3.2');
        expect(f.quantity('3.123456789'), comma ? '3,1235' : '3.1235');
        expect(f.quantity('3.999999'), '4');
        expect(
          f.price('123.123456789', 'EUR'),
          comma ? '123,1235 EUR' : '123.1235 EUR',
        );
        expect(
          f.money('1.23456789', 'EUR', detailed: true),
          comma ? '1,2346 EUR' : '1.2346 EUR',
        );
        expect(f.money('1.23456789', 'EUR'), comma ? '1,23 EUR' : '1.23 EUR');
        expect(
          f.quantity('0.000000000123'),
          comma ? '0,000000000123' : '0.000000000123',
        );
        expect(
          f.price('0.000000000123', 'EUR'),
          comma ? '0,000000000123 EUR' : '0.000000000123 EUR',
        );
      },
    );
  }
  test('Android manifest explicitly enables native predictive callback', () {
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('android:enableOnBackInvokedCallback="true"'),
    );
  });
}
