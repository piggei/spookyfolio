import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/financial_read_context.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_targets_calculator.dart';
import 'package:spookyfolio/portfolio_targets_models.dart';
import 'package:spookyfolio/portfolio_targets_page.dart';
import 'package:spookyfolio/portfolio_targets_service.dart';

import 'portfolio_targets_service_test.dart' as fixtures;

PortfolioTargetProfile makeTarget() => PortfolioTargetProfile(
  id: 'global',
  name: 'Moderate (60/40)',
  tolerance: 0.05,
  allocations: {'EQUITY': 0.6, 'FIXED_INCOME': 0.4},
);

TargetAllocationResult makeResult() => calculatePortfolioTargets(
  details: fixtures.makeSnapshot(equity: 680, bonds: 270, cash: 50),
  targets: makeTarget().allocations,
  tolerance: 0.05,
);

const accounts = [
  PortfolioAccount(
    id: fixtures.firstAccount,
    name: 'Broker EUR',
    currency: 'EUR',
  ),
  PortfolioAccount(
    id: fixtures.secondAccount,
    name: 'Broker USD',
    currency: 'USD',
  ),
];

PortfolioTargetsData readyData({
  String? accountId,
  List<PortfolioAccount> availableAccounts = accounts,
}) => PortfolioTargetsData(
  status: PortfolioTargetsReadStatus.ready,
  target: makeTarget(),
  result: makeResult(),
  accounts: availableAccounts,
  accountId: accountId,
);

Widget host(
  Widget child, {
  Brightness brightness = Brightness.light,
  double scale = 1,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  theme: ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF8250DF),
      brightness: brightness,
    ),
  ),
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(320, 640),
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(body: child),
  ),
);

Future<void> showContent(
  WidgetTester tester,
  PortfolioTargetsData data, {
  String currency = 'EUR',
  Brightness brightness = Brightness.light,
  double scale = 1,
  bool busy = false,
  ValueChanged<String?>? onAccountChanged,
  VoidCallback? onRetry,
  Future<void> Function()? onRefresh,
}) async {
  await tester.pumpWidget(
    host(
      PortfolioTargetsContent(
        data: data,
        baseCurrency: currency,
        onAccountChanged: onAccountChanged ?? (_) {},
        onRetry: onRetry ?? () {},
        onRefresh: onRefresh,
        busy: busy,
      ),
      brightness: brightness,
      scale: scale,
    ),
  );
  await tester.pumpAndSettle();
}

Finder key(String value) => find.byKey(ValueKey(value));

Finder scrollable() => find
    .descendant(
      of: find.byKey(const PageStorageKey('goals-page')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> reveal(WidgetTester tester, String id) async {
  await tester.scrollUntilVisible(
    key(id),
    250,
    scrollable: scrollable(),
    maxScrolls: 60,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('single selected account can return to all accounts', (
    tester,
  ) async {
    final selections = <String?>[];

    await showContent(
      tester,
      readyData(
        accountId: fixtures.firstAccount,
        availableAccounts: [accounts.first],
      ),
      onAccountChanged: selections.add,
    );

    await reveal(tester, 'goals-account-selector');
    await tester.tap(key('goals-account-selector'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('All accounts').last);
    await tester.pumpAndSettle();

    expect(selections, [null]);
  });

  testWidgets('renders active target and verified portfolio value', (
    tester,
  ) async {
    await showContent(tester, readyData());

    expect(find.text('Goals'), findsOneWidget);
    expect(find.text('Moderate (60/40)'), findsOneWidget);
    expect(find.textContaining('5.00%'), findsOneWidget);

    await reveal(tester, 'goals-total-value');

    final value = tester.widget<Text>(key('goals-total-value'));
    expect(value.data, '1,000.00 EUR');

    await reveal(tester, 'goals-total-drift');
    expect(tester.widget<Text>(key('goals-total-drift')).data, '13.00%');

    await reveal(tester, 'goals-max-drift');
    expect(tester.widget<Text>(key('goals-max-drift')).data, '13.00%');

    await reveal(tester, 'goals-outside-tolerance');
    expect(tester.widget<Text>(key('goals-outside-tolerance')).data, '2');
  });

  testWidgets('uses verified base currency', (tester) async {
    await showContent(tester, readyData(), currency: 'USD');

    await reveal(tester, 'goals-total-value');

    expect(tester.widget<Text>(key('goals-total-value')).data, '1,000.00 USD');
  });

  testWidgets('shows signed deviations and tolerance status', (tester) async {
    await showContent(tester, readyData());

    await reveal(tester, 'goals-row-EQUITY');

    expect(tester.widget<Text>(key('goals-drift-EQUITY')).data, '+8.00 pp');

    expect(
      find.descendant(
        of: key('goals-row-EQUITY'),
        matching: find.text('Outside tolerance'),
      ),
      findsOneWidget,
    );

    await reveal(tester, 'goals-row-FIXED_INCOME');

    expect(
      tester.widget<Text>(key('goals-drift-FIXED_INCOME')).data,
      '\u221213.00 pp',
    );

    await reveal(tester, 'goals-row-LIQUIDITY');

    expect(tester.widget<Text>(key('goals-drift-LIQUIDITY')).data, '+5.00 pp');

    expect(
      find.descendant(
        of: key('goals-row-LIQUIDITY'),
        matching: find.text('Within tolerance'),
      ),
      findsOneWidget,
    );

    expect(key('goals-row-REAL_ESTATE'), findsNothing);
    expect(key('goals-row-COMMODITY'), findsNothing);
  });

  testWidgets('account selector forwards account identity', (tester) async {
    final selections = <String?>[];

    await showContent(tester, readyData(), onAccountChanged: selections.add);

    await reveal(tester, 'goals-account-selector');
    await tester.tap(key('goals-account-selector'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Broker USD (USD)').last);
    await tester.pumpAndSettle();

    expect(selections, [fixtures.secondAccount]);
  });

  testWidgets('account selector can return to all accounts', (tester) async {
    final selections = <String?>[];

    await showContent(
      tester,
      readyData(accountId: fixtures.secondAccount),
      onAccountChanged: selections.add,
    );

    await reveal(tester, 'goals-account-selector');
    await tester.tap(key('goals-account-selector'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('All accounts').last);
    await tester.pumpAndSettle();

    expect(selections, [null]);
  });

  testWidgets('selector is hidden for a single eligible account', (
    tester,
  ) async {
    await showContent(tester, readyData(availableAccounts: [accounts.first]));

    expect(key('goals-account-selector'), findsNothing);
    expect(find.text('All accounts'), findsOneWidget);
  });

  testWidgets('busy selector cannot change account', (tester) async {
    await showContent(tester, readyData(), busy: true);

    await reveal(tester, 'goals-account-selector');

    final selector = tester.widget<DropdownButton<String>>(
      key('goals-account-selector'),
    );

    expect(selector.onChanged, isNull);
  });

  final readStates = {
    PortfolioTargetsReadStatus.restricted: 'Portfolio values are not available',
    PortfolioTargetsReadStatus.notConfigured:
        'No portfolio goal has been configured',
    PortfolioTargetsReadStatus.invalidConfiguration:
        'The portfolio goal configuration is invalid',
    PortfolioTargetsReadStatus.unsupportedVersion:
        'This portfolio goal configuration is not supported',
    PortfolioTargetsReadStatus.valuationError:
        'Ghostfolio reports incomplete portfolio valuations',
  };

  for (final entry in readStates.entries) {
    testWidgets('renders read state ${entry.key.name}', (tester) async {
      await showContent(tester, PortfolioTargetsData(status: entry.key));

      expect(find.textContaining(entry.value), findsOneWidget);
      expect(key('goals-total-value'), findsNothing);
      expect(key('goals-total-drift'), findsNothing);
      expect(key('goals-account-selector'), findsNothing);
    });
  }

  final calculationStates = {
    TargetAllocationStatus.empty:
        'The selected portfolio has no value to compare',
    TargetAllocationStatus.unavailable:
        'Some required portfolio values are unavailable',
    TargetAllocationStatus.inconsistent:
        'Portfolio values could not be reconciled',
    TargetAllocationStatus.unsupported:
        'Negative exposures, short positions or liabilities',
  };

  for (final entry in calculationStates.entries) {
    testWidgets('renders calculation state ${entry.key.name}', (tester) async {
      await showContent(
        tester,
        PortfolioTargetsData(
          status: PortfolioTargetsReadStatus.ready,
          target: makeTarget(),
          result: TargetAllocationResult(status: entry.key),
        ),
      );

      expect(find.textContaining(entry.value), findsOneWidget);
      expect(key('goals-total-value'), findsNothing);
      expect(key('goals-total-drift'), findsNothing);
      expect(key('goals-row-EQUITY'), findsNothing);
    });
  }

  testWidgets('valuation error exposes local retry', (tester) async {
    var retries = 0;

    await showContent(
      tester,
      const PortfolioTargetsData(
        status: PortfolioTargetsReadStatus.valuationError,
      ),
      onRetry: () => retries++,
    );

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(retries, 1);
  });

  testWidgets('inconsistent values expose local retry', (tester) async {
    var retries = 0;

    await showContent(
      tester,
      PortfolioTargetsData(
        status: PortfolioTargetsReadStatus.ready,
        target: makeTarget(),
        result: const TargetAllocationResult(
          status: TargetAllocationStatus.inconsistent,
        ),
      ),
      onRetry: () => retries++,
    );

    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(retries, 1);
  });

  testWidgets('pull-to-refresh invokes the supplied callback', (tester) async {
    var refreshes = 0;

    await showContent(
      tester,
      readyData(),
      onRefresh: () async {
        refreshes++;
      },
    );

    await tester.drag(
      find.byKey(const PageStorageKey('goals-page')),
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();

    expect(refreshes, 1);
  });

  testWidgets('loading does not display unverified financial data', (
    tester,
  ) async {
    final pending = Completer<FinancialRead<PortfolioTargetsData>>();

    await tester.pumpWidget(
      host(
        PortfolioTargetsPage(
          future: pending.future,
          contextRevision: 1,
          onRetry: () {},
          onAccountChanged: (_) {},
        ),
      ),
    );

    await tester.pump();

    expect(key('goals-loading'), findsOneWidget);
    expect(key('goals-total-value'), findsNothing);
  });

  testWidgets('failed request exposes local retry', (tester) async {
    final pending = Completer<FinancialRead<PortfolioTargetsData>>();

    var retries = 0;

    await tester.pumpWidget(
      host(
        PortfolioTargetsPage(
          future: pending.future,
          contextRevision: 1,
          onRetry: () => retries++,
          onAccountChanged: (_) {},
        ),
      ),
    );

    pending.completeError(const PortfolioApiException('Network error'));

    await tester.pumpAndSettle();

    expect(key('goals-error'), findsOneWidget);
    expect(key('goals-total-value'), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(retries, 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'narrow screen with enlarged text supports ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;

        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await showContent(
          tester,
          readyData(),
          brightness: brightness,
          scale: 1.5,
        );

        for (final id in [
          'goals-account-selector',
          'goals-total-value',
          'goals-total-drift',
          'goals-max-drift',
          'goals-outside-tolerance',
          'goals-row-EQUITY',
          'goals-row-FIXED_INCOME',
          'goals-row-LIQUIDITY',
        ]) {
          await reveal(tester, id);
          expect(key(id), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
