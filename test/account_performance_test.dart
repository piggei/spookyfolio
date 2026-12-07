import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/activity_data_changes.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_detail_page_test.dart' as fixture;
import 'account_detail_refresh_test.dart' show pull;

PortfolioHistory performance(double? change, double? ratio) => PortfolioHistory(
  const [],
  changeWithCurrencyEffect: change,
  returnPercentageWithCurrencyEffect: ratio,
);

class PerformanceReader extends fixture.FakeAccountClient {
  String profileCurrency = 'EUR';

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => GhostfolioProfile(id: 'test-user', baseCurrency: profileCurrency);

  PortfolioHistory value = performance(1234.5, 0.125);
  Completer<PortfolioHistory>? pending;
  Completer<PortfolioAccount>? accountPending;
  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    if (accountPending != null) {
      detailCalls++;
      return accountPending!.future;
    }
    return super.getAccountById(
      serverUrl: serverUrl,
      jwt: jwt,
      accountId: accountId,
    );
  }

  final contexts = <(String, String, String)>[];
  Object? failure;
  @override
  Future<PortfolioHistory> getAccountOverviewPerformance({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    contexts.add((serverUrl, jwt, accountId));
    if (failure != null) return Future.error(failure!);
    return pending?.future ?? Future.value(value);
  }
}

Widget app(
  PerformanceReader reader, {
  Brightness brightness = Brightness.light,
  Locale locale = const Locale('en', 'US'),
  String jwt = 'old',
  String currency = 'EUR',
  ActivityDataChanges? changes,
  ActivitySessionLease? lease,
}) {
  final child = MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('en', 'US'), Locale('it', 'IT')],
    localizationsDelegates: appLocalizationDelegates,
    theme: ThemeData(brightness: brightness),
    home: AccountDetailPage(
      account: fixture.account,
      baseCurrency: currency,
      serverUrl: fixture.serverUrl,
      jwt: jwt,
      client: reader,
      sessionLease: lease,
    ),
  );
  return changes == null
      ? child
      : ActivityDataScope(changes: changes, child: child);
}

Finder row(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
Text value(WidgetTester tester, String label) => tester
    .widgetList<Text>(
      find.descendant(of: row(label), matching: find.byType(Text)),
    )
    .last;
Future<void> mount(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(600, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Overview follows remote base currency without reopening', (
    tester,
  ) async {
    final reader = PerformanceReader()..value = performance(100, 0.1);

    await mount(tester, app(reader));

    expect(value(tester, 'Change incl. FX').data, '100.00 EUR');

    reader.profileCurrency = 'USD';
    reader.value = performance(123, 0.1);

    await pull(tester, 'account-detail-overview');
    await tester.pumpAndSettle();

    expect(value(tester, 'Change incl. FX').data, '123.00 USD');
    expect(value(tester, 'Return incl. FX').data, '10.00%');

    reader.profileCurrency = 'EUR';
    reader.value = performance(105, 0.105);

    await pull(tester, 'account-detail-overview');
    await tester.pumpAndSettle();

    expect(value(tester, 'Change incl. FX').data, '105.00 EUR');
    expect(value(tester, 'Return incl. FX').data, '10.50%');
    expect(reader.contexts, hasLength(3));
    expect(reader.balanceCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Overview discards performance from changed currency context', (
    tester,
  ) async {
    final reader = PerformanceReader()..value = performance(100, 0.1);

    await mount(tester, app(reader));

    final pending = Completer<PortfolioHistory>();
    reader.pending = pending;

    await pull(tester, 'account-detail-overview');

    expect(reader.contexts, hasLength(2));
    expect(value(tester, 'Change incl. FX').data, '—');

    reader.profileCurrency = 'USD';
    reader.value = performance(123, 0.1);
    reader.pending = null;

    pending.complete(performance(999, 0.99));

    await tester.pumpAndSettle();

    expect(reader.contexts, hasLength(3));
    expect(value(tester, 'Change incl. FX').data, '123.00 USD');
    expect(value(tester, 'Return incl. FX').data, '10.00%');
    expect(find.text('999.00 EUR'), findsNothing);
    expect(find.text('999.00 USD'), findsNothing);
    expect(reader.balanceCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Overview invalidation reloads the remote currency context', (
    tester,
  ) async {
    final reader = PerformanceReader()..value = performance(100, 0.1);

    final clock = ActivityDataChanges();
    addTearDown(clock.dispose);

    final lease = ActivitySessionLease();

    await mount(tester, app(reader, changes: clock, lease: lease));

    expect(value(tester, 'Change incl. FX').data, '100.00 EUR');

    reader.profileCurrency = 'GBP';
    reader.value = performance(80, 0.08);

    clock.confirmed(ActivityEditorResult.updated);

    await tester.pumpAndSettle();

    expect(value(tester, 'Change incl. FX').data, '80.00 GBP');
    expect(value(tester, 'Return incl. FX').data, '8.00%');
    expect(reader.contexts, hasLength(2));
    expect(reader.balanceCalls, 0);
    expect(tester.takeException(), isNull);
  });

  for (final edition in ['standard', 'NG']) {
    test(
      'web $edition account performance query and exact authoritative fields',
      () async {
        var reads = 0;
        final api = PortfolioClient(
          clientFactory: () => MockClient((request) async {
            reads++;
            expect(request.method, 'GET');
            expect(request.url.path, '/api/v2/portfolio/performance');
            expect(request.url.queryParameters, {
              'range': 'max',
              'accounts': fixture.accountId,
              'withExcludedAccounts': 'true',
            });
            expect(request.headers['authorization'], 'Bearer token');
            expect(request.followRedirects, isFalse);
            return http.Response(
              jsonEncode({
                'performance': {
                  'currentValueInBaseCurrency': 98765,
                  'netPerformance': -999,
                  'netPerformancePercentage': -9,
                  'netPerformanceWithCurrencyEffect': 12.3456789,
                  'netPerformancePercentageWithCurrencyEffect': 0.123456789,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        final result = await api.getAccountOverviewPerformance(
          serverUrl: 'https://$edition.example.test',
          jwt: 'token',
          accountId: fixture.accountId,
        );
        expect(reads, 1);
        expect(result.changeWithCurrencyEffect, 12.3456789);
        expect(result.returnPercentageWithCurrencyEffect, 0.123456789);
      },
    );
  }
  test('invalid account rejected before performance HTTP', () async {
    final api = PortfolioClient(
      clientFactory: () => MockClient((_) async {
        fail('No HTTP allowed');
      }),
    );
    await expectLater(
      api.getAccountOverviewPerformance(
        serverUrl: fixture.serverUrl,
        jwt: 'token',
        accountId: 'invalid',
      ),
      throwsFormatException,
    );
  });
  for (final brightness in Brightness.values) {
    for (final locale in [const Locale('en', 'US'), const Locale('it', 'IT')]) {
      for (final kind in [
        'positive',
        'negative',
        'zero',
        'missing',
        'partial',
      ]) {
        testWidgets(
          '$brightness $locale $kind account indicators order currency formatting and color',
          (tester) async {
            final reader = PerformanceReader();
            final sign = kind == 'negative' ? -1.0 : 1.0;
            reader.value = performance(
              kind == 'missing'
                  ? null
                  : kind == 'zero'
                  ? 0
                  : sign * 1234.5,
              kind == 'missing' || kind == 'partial'
                  ? null
                  : kind == 'zero'
                  ? 0
                  : sign * 0.125,
            );
            await mount(
              tester,
              app(reader, brightness: brightness, locale: locale),
            );
            final l10n = AppLocalizations.of(
              tester.element(find.byType(AccountDetailPage)),
            )!;
            final comma = locale.languageCode == 'it';
            final expectedChange = kind == 'missing'
                ? '—'
                : kind == 'zero'
                ? (comma ? '0,00 EUR' : '0.00 EUR')
                : '${kind == 'negative' ? '-' : ''}${comma ? '1.234,50' : '1,234.50'} EUR';
            final expectedReturn = kind == 'missing' || kind == 'partial'
                ? '—'
                : kind == 'zero'
                ? (comma ? '0,00%' : '0.00%')
                : '${kind == 'negative' ? '-' : ''}${comma ? '12,50%' : '12.50%'}';
            expect(value(tester, l10n.portfolioChangeFx).data, expectedChange);
            expect(value(tester, l10n.portfolioReturnFx).data, expectedReturn);
            expect(
              tester.getTopLeft(row(l10n.portfolioChangeFx)).dy,
              greaterThan(tester.getTopLeft(row(l10n.accountHoldingsValue)).dy),
            );
            expect(
              tester.getTopLeft(row(l10n.portfolioReturnFx)).dy,
              greaterThan(tester.getTopLeft(row(l10n.portfolioChangeFx)).dy),
            );
            expect(
              tester.getTopLeft(row(l10n.accountPortfolioAllocation)).dy,
              greaterThan(tester.getTopLeft(row(l10n.portfolioReturnFx)).dy),
            );
            final scheme = Theme.of(tester.element(row(l10n.portfolioChangeFx)))
                .colorScheme;
            final positive = brightness == Brightness.dark
                ? const Color(0xFF81C784)
                : const Color(0xFF2E7D32);
            final negative = brightness == Brightness.dark
                ? const Color(0xFFEF9A9A)
                : const Color(0xFFC62828);
            expect(
              value(tester, l10n.portfolioChangeFx).style!.color,
              kind == 'missing' || kind == 'zero'
                  ? scheme.onSurface
                  : kind == 'negative'
                  ? negative
                  : positive,
            );
            expect(
              value(tester, l10n.portfolioReturnFx).style!.color,
              kind == 'missing' || kind == 'partial' || kind == 'zero'
                  ? scheme.onSurface
                  : kind == 'negative'
                  ? negative
                  : positive,
            );
            expect(reader.contexts, [
              (fixture.serverUrl, 'old', fixture.accountId),
            ]);
            expect(reader.balanceCalls, 0);
          },
        );
      }
    }
  }
  testWidgets(
    'small monetary values and base-currency precision remain shared',
    (tester) async {
      final reader = PerformanceReader()
        ..value = performance(0.000000001, 0.12345678);
      await mount(tester, app(reader));
      expect(value(tester, 'Change incl. FX').data, '0.000000001 EUR');
      expect(value(tester, 'Return incl. FX').data, '12.35%');
      reader.value = performance(1.23456, 0.125);
      reader.profileCurrency = 'KWD';
      await tester.pumpWidget(app(reader, jwt: 'new', currency: 'KWD'));
      await tester.pumpAndSettle();
      expect(value(tester, 'Change incl. FX').data, '1.235 KWD');
    },
  );
  testWidgets(
    'failure unavailable and next pull-to-refresh recovers without balances reads',
    (tester) async {
      final reader = PerformanceReader()
        ..failure = const PortfolioApiException('Unavailable');
      await mount(tester, app(reader));
      expect(value(tester, 'Change incl. FX').data, '—');
      expect(value(tester, 'Return incl. FX').data, '—');
      reader.failure = null;
      reader.value = performance(-55, -0.5);
      await pull(tester, 'account-detail-overview');
      await tester.pumpAndSettle();
      expect(value(tester, 'Change incl. FX').data, '-55.00 EUR');
      expect(value(tester, 'Return incl. FX').data, '-50.00%');
      expect(reader.contexts, hasLength(2));
      expect(reader.balanceCalls, 0);
    },
  );
  testWidgets(
    'overlapping Overview gestures share pending performance and stale values stay neutral',
    (tester) async {
      final reader = PerformanceReader();
      await mount(tester, app(reader));
      final next = Completer<PortfolioHistory>();
      reader.pending = next;
      await pull(tester, 'account-detail-overview');
      final indicator = tester.widget<RefreshIndicator>(
        find.byKey(const ValueKey('account-overview-pull-refresh')),
      );
      final repeated = indicator.onRefresh();
      await tester.pump();
      expect(reader.contexts, hasLength(2));
      expect(value(tester, 'Change incl. FX').data, '—');
      next.complete(performance(-25, -0.025));
      await repeated;
      await tester.pumpAndSettle();
      expect(value(tester, 'Change incl. FX').data, '-25.00 EUR');
      expect(value(tester, 'Return incl. FX').data, '-2.50%');
    },
  );
  testWidgets(
    'Activity invalidation refreshes performance and session change discards late response',
    (tester) async {
      final reader = PerformanceReader();
      final clock = ActivityDataChanges();
      addTearDown(clock.dispose);
      final lease = ActivitySessionLease();
      await mount(tester, app(reader, changes: clock, lease: lease));
      reader.value = performance(88, 0.8);
      clock.confirmed(ActivityEditorResult.updated);
      await tester.pumpAndSettle();
      expect(reader.contexts, hasLength(2));
      expect(value(tester, 'Change incl. FX').data, '88.00 EUR');
      final old = Completer<PortfolioHistory>();
      reader.pending = old;
      final indicator = tester.widget<RefreshIndicator>(
        find.byKey(const ValueKey('account-overview-pull-refresh')),
      );
      final pending = indicator.onRefresh();
      await tester.pump();
      reader.pending = null;
      reader.value = performance(7, 0.07);
      await tester.pumpWidget(
        app(reader, changes: clock, lease: ActivitySessionLease(), jwt: 'new'),
      );
      await tester.pumpAndSettle();
      old.complete(performance(99999, 9));
      await pending;
      await tester.pumpAndSettle();
      expect(value(tester, 'Change incl. FX').data, '7.00 EUR');
      expect(reader.contexts.last.$2, 'new');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'refresh does not combine new performance with the previous account bundle',
    (tester) async {
      final reader = PerformanceReader();
      await mount(tester, app(reader));
      reader.accountPending = Completer<PortfolioAccount>();
      reader.value = performance(66, 0.66);
      await pull(tester, 'account-detail-overview');
      await tester.pump();
      expect(value(tester, 'Change incl. FX').data, '—');
      expect(value(tester, 'Return incl. FX').data, '—');
      reader.accountPending!.complete(fixture.account);
      await tester.pumpAndSettle();
      expect(value(tester, 'Change incl. FX').data, '66.00 EUR');
      expect(value(tester, 'Return incl. FX').data, '66.00%');
    },
  );
}
