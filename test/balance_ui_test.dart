import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/balance_editor_page.dart';
import 'package:spookyfolio/balance_review_page.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/cash_review_page.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'balance_test_support.dart' as f;

Future<void> mount(
  WidgetTester tester,
  Widget widget, {
  double width = 700,
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      theme: ThemeData(brightness: brightness),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: widget,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Widget detail(
  f.Backend b, {
  bool ng = false,
  ActivitySessionLease? lease,
  VoidCallback? changed,
}) => AccountDetailPage(
  account: PortfolioAccount.fromJson({
    ...b.reader.data,
    if (b.reader.managed)
      'cashManagement': {
        'defaultUpdateCash': true,
        'includeCashInPortfolio': true,
        'openingDate': '1900-01-01',
      },
  }),
  baseCurrency: 'EUR',
  serverUrl: 'https://example.test',
  jwt: 'jwt',
  client: b.reader,
  profile: b.reader.balanceProfile,
  sessionLease: lease ?? ActivitySessionLease(),
  balanceService: b.service,
  cashService: b.cashService,
  isGhostfolioNg: ng,
  onCashChanged: changed,
);
Future<void> balances(WidgetTester tester) async {
  await tester.tap(find.text('Balances').last);
  await tester.pumpAndSettle();
}

Future<void> input(WidgetTester tester, String day, String value) async {
  final date = tester.widget<TextField>(
    find.byKey(const ValueKey('balance-editor-date')),
  );
  if (date.enabled != false) {
    await tester.enterText(
      find.byKey(const ValueKey('balance-editor-date')),
      day,
    );
  }
  await tester.enterText(
    find.byKey(const ValueKey('balance-editor-amount')),
    value,
  );
  await tap(tester, 'balance-editor-review');
}

void adjacency(WidgetTester tester) {
  final back = find.byKey(const ValueKey('balance-review-back')),
      save = find.byKey(const ValueKey('balance-review-save'));
  expect(
    tester.getTopLeft(save).dy - tester.getBottomLeft(back).dy,
    closeTo(8, .01),
  );
  expect(tester.getSize(back).width, tester.getSize(save).width);
}

void main() {
  for (final ng in [false, true]) {
    for (final value in ['0', '-12.5', '12.5']) {
      testWidgets(
        'CREATE and cancel style permissions precision NG=$ng balance$value',
        (tester) async {
          final b = f.Backend();
          b.reader.data['currency'] = 'GBp';
          var changed = 0;
          await mount(tester, detail(b, ng: ng, changed: () => changed++));
          await balances(tester);
          final title = find.text('Daily Balances (2)'),
              add = find.byKey(const ValueKey('balance-create'));
          expect(
            tester.getRect(add).center.dy,
            tester.getRect(title).center.dy,
          );
          await tap(tester, 'balance-create');
          expect(find.text('Currency: GBp'), findsOneWidget);
          await input(tester, '2026-01-03', value);
          adjacency(tester);
          expect(b.writes, isEmpty);
          await tap(tester, 'balance-review-back');
          expect(find.byType(BalanceEditorPage), findsOneWidget);
          expect(b.writes, isEmpty);
          await tap(tester, 'balance-editor-review');
          await tap(tester, 'balance-review-save');
          expect(b.writes.length, 1);
          expect(jsonDecode(b.writes.single.body), {
            'date': '2026-01-03',
            'balance': num.parse(value),
          });
          expect(find.text('Balance saved.'), findsOneWidget);
          await tap(tester, 'balance-review-done');
          expect(find.byType(BalanceEditorPage), findsNothing);
          expect(
            tester
                .widget<NavigationBar>(find.byType(NavigationBar))
                .selectedIndex,
            1,
          );
          expect(changed, 1);
          expect(find.text('Daily Balances (3)'), findsOneWidget);
        },
      );
    }
  }
  testWidgets(
    'CREATE same day explicitly previews replacement and preserves original note',
    (tester) async {
      final b = f.Backend();
      await mount(tester, detail(b));
      await balances(tester);
      await tap(tester, 'balance-create');
      await input(tester, '2026-01-01', '20');
      expect(
        find.textContaining('replaces the balance already recorded'),
        findsOneWidget,
      );
      expect(find.text('10.00 EUR'), findsOneWidget);
      expect(find.text('20.00 EUR'), findsOneWidget);
      expect(find.text('Keep note'), findsOneWidget);
      expect(b.writes, isEmpty);
      await tap(tester, 'balance-review-save');
      expect(b.reader.rows.length, 2);
      expect(b.reader.rows.first['id'], f.firstId);
      expect(b.reader.rows.first['comment'], 'Keep note');
      expect(b.writes.single.body.contains('comment'), isFalse);
    },
  );
  testWidgets(
    'EDIT locks date prefills exact amount and does not change current balance when editing older day',
    (tester) async {
      final b = f.Backend();
      b.reader.rows.first['value'] = .000000001;
      await mount(tester, detail(b));
      await balances(tester);
      await tap(tester, 'balance-edit-${f.firstId}');
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('balance-editor-date')),
      );
      expect(field.enabled, isFalse);
      expect(field.controller!.text, '2026-01-01');
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('balance-editor-amount')),
            )
            .controller!
            .text,
        '0.000000001',
      );
      await input(tester, '2026-01-01', '20');
      await tap(tester, 'balance-review-save');
      await tap(tester, 'balance-review-done');
      expect(b.reader.data['balance'], 100);
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      expect(find.text('100.00 EUR'), findsOneWidget);
      expect(find.text('20.00 EUR'), findsNothing);
      expect(b.writes.single.method, 'POST');
    },
  );
  testWidgets(
    'DELETE last record has adjacent destructive confirmation and reads unavailable current balance from server',
    (tester) async {
      final b = f.Backend();
      b.reader.rows = [f.row(f.firstId, '2026-01-01', 10)];
      b.reader.data['balance'] = 10;
      b.reader.balanceProfile = f.profile(save: false);
      b.afterWrite = () => b.reader.data['balance'] = null;
      await mount(tester, detail(b));
      await balances(tester);
      expect(find.byKey(const ValueKey('balance-create')), findsNothing);
      expect(find.byTooltip('Edit balance'), findsNothing);
      await tap(tester, 'balance-delete-${f.firstId}');
      adjacency(tester);
      expect(find.text('Back to balances'), findsOneWidget);
      expect(
        find.textContaining('Activities are not deleted.'),
        findsOneWidget,
      );
      expect(b.writes, isEmpty);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('balance-review-save')),
      );
      expect(
        button.style!.backgroundColor!.resolve({}),
        Theme.of(tester.element(find.byType(BalanceReviewPage)))
            .colorScheme
            .error,
      );
      await tap(tester, 'balance-review-save');
      await tap(tester, 'balance-review-done');
      expect(find.text('No recorded balances.'), findsOneWidget);
      expect(b.writes.single.method, 'DELETE');
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      expect(find.text('Cash balance'), findsNothing);
      expect(b.reader.data['balance'], isNull);
    },
  );
  testWidgets(
    'read-only view has no actions but still refreshes errors and data',
    (tester) async {
      final b = f.Backend();
      b.reader.balanceProfile = f.profile(
        save: false,
        delete: false,
        cash: false,
      );
      await mount(tester, detail(b));
      await balances(tester);
      expect(find.byKey(const ValueKey('balance-create')), findsNothing);
      expect(find.byTooltip('Edit balance'), findsNothing);
      expect(find.byTooltip('Delete balance'), findsNothing);
      final count = b.reader.balanceReads;
      tester
          .state<RefreshIndicatorState>(
            find.byKey(const ValueKey('account-balances-pull-refresh')),
          )
          .show()
          .ignore();
      await tester.pumpAndSettle();
      expect(b.reader.balanceReads, count + 1);
      expect(b.writes, isEmpty);
    },
  );
  testWidgets(
    'concurrent insert after CREATE review blocks silent replacement',
    (tester) async {
      final b = f.Backend();
      await mount(tester, detail(b));
      await balances(tester);
      await tap(tester, 'balance-create');
      await input(tester, '2026-01-03', '20');
      b.reader.rows.add(
        f.row('bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee', '2026-01-03', 999),
      );
      await tap(tester, 'balance-review-save');
      expect(b.writes, isEmpty);
      expect(
        find.textContaining('changed. Reload and review again'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'fresh permission revocation blocks save and pending reads never become writes',
    (tester) async {
      final b = f.Backend();
      await mount(tester, detail(b));
      await balances(tester);
      await tap(tester, 'balance-edit-${f.firstId}');
      await input(tester, '2026-01-01', '20');
      b.reader.balanceProfile = f.profile(save: false);
      await tap(tester, 'balance-review-save');
      expect(b.writes, isEmpty);
      expect(find.text('Balance access denied.'), findsOneWidget);
    },
  );
  testWidgets('pending balance write blocks Back and duplicates', (
    tester,
  ) async {
    final b = f.Backend()..pending = Completer();
    await mount(tester, detail(b));
    await balances(tester);
    await tap(tester, 'balance-edit-${f.firstId}');
    await input(tester, '2026-01-01', '20');
    await tester.tap(find.byKey(const ValueKey('balance-review-save')));
    await tester.pump();
    expect(b.writes.length, 1);
    expect(find.byKey(const ValueKey('balance-review-back')), findsNothing);
    expect(find.byKey(const ValueKey('balance-review-save')), findsNothing);
    await tester.pageBack();
    await tester.pump();
    expect(find.byType(BalanceReviewPage), findsOneWidget);
    b.pending!.complete(b.reply({...b.reader.rows.first, 'value': 20}));
    await tester.pumpAndSettle();
    expect(b.writes.length, 1);
    expect(find.text('Balance saved.'), findsOneWidget);
  });
  testWidgets(
    'uncertain response reconciles on system Back without retrying POST',
    (tester) async {
      final b = f.Backend()..refusal = 503;
      var changed = 0;
      await mount(tester, detail(b, changed: () => changed++));
      await balances(tester);
      await tap(tester, 'balance-edit-${f.firstId}');
      await input(tester, '2026-01-01', '20');
      await tap(tester, 'balance-review-save');
      expect(find.text('Return and refresh'), findsOneWidget);
      expect(find.byKey(const ValueKey('balance-review-save')), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(BalanceReviewPage), findsNothing);
      expect(find.byType(BalanceEditorPage), findsNothing);
      expect(changed, 1);
      expect(b.writes.length, 1);
      expect(find.text('Daily Balances (2)'), findsOneWidget);
    },
  );
  testWidgets(
    'managed projections cannot edit/delete and plus reuses Cash checkpoint with one event',
    (tester) async {
      final b = f.Backend();
      b.reader.managed = true;
      b.cashRevision = 3;
      b.reader.balanceProfile = f.profile(save: false, delete: false);
      var changed = 0;
      await mount(tester, detail(b, ng: true, changed: () => changed++));
      await tester.tap(find.text('Cash').last);
      await tester.pumpAndSettle();
      await balances(tester);
      expect(
        find.textContaining('Daily projections generated'),
        findsOneWidget,
      );
      expect(find.byTooltip('Edit balance'), findsNothing);
      expect(find.byTooltip('Delete balance'), findsNothing);
      expect(find.byTooltip('Reconcile balance'), findsOneWidget);
      await tap(tester, 'balance-create');
      expect(find.byType(CashEditorPage), findsOneWidget);
      expect(find.byType(BalanceEditorPage), findsNothing);
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const ValueKey('cash-operation')),
            )
            .initialValue,
        'CHECKPOINT',
      );
      await tester.enterText(find.byKey(const ValueKey('cash-amount')), '2000');
      await tap(tester, 'cash-editor-review');
      expect(find.byType(CashReviewPage), findsOneWidget);
      await tap(tester, 'cash-review-save');
      await tap(tester, 'cash-review-done');
      expect(b.writes.length, 1);
      expect(b.writes.single.url.path, '/api/v1/account/${f.id}/cash/events');
      expect(
        (jsonDecode(b.writes.single.body) as Map)['event']['type'],
        'CHECKPOINT',
      );
      expect(find.text('2,000.00 EUR'), findsWidgets);
      expect(changed, 1);
      await tester.tap(find.text('Cash').last);
      await tester.pumpAndSettle();
      expect(find.text('2,000.00 EUR'), findsOneWidget);
    },
  );
  testWidgets(
    'Cash activation after a legacy review prevents direct projection writes',
    (tester) async {
      final b = f.Backend();
      await mount(tester, detail(b, ng: true));
      await balances(tester);
      await tap(tester, 'balance-edit-${f.firstId}');
      await input(tester, '2026-01-01', '20');
      b.reader.managed = true;
      b.cashRevision = 3;
      await tap(tester, 'balance-review-save');
      expect(b.writes, isEmpty);
      expect(
        find.textContaining('changed. Reload and review again'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'session invalidation suppresses mutation and navigation result',
    (tester) async {
      final b = f.Backend();
      final lease = ActivitySessionLease();
      await mount(tester, detail(b, lease: lease));
      await balances(tester);
      await tap(tester, 'balance-create');
      await input(tester, '2026-01-03', '20');
      lease.invalidate();
      await tester.pumpAndSettle();
      expect(find.text('Session expired.'), findsOneWidget);
      expect(find.byKey(const ValueKey('balance-review-save')), findsNothing);
      expect(b.writes, isEmpty);
    },
  );
  testWidgets('Back from DELETE and EDIT never mutates balances', (
    tester,
  ) async {
    final b = f.Backend();
    await mount(tester, detail(b));
    await balances(tester);
    await tap(tester, 'balance-delete-${f.firstId}');
    await tap(tester, 'balance-review-back');
    expect(find.text('Daily Balances (2)'), findsOneWidget);
    await tap(tester, 'balance-edit-${f.firstId}');
    await input(tester, '2026-01-01', '25');
    await tap(tester, 'balance-review-back');
    expect(find.byType(BalanceEditorPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(b.writes, isEmpty);
  });
  for (final brightness in Brightness.values) {
    testWidgets(
      'daily balances use error color only for negatives $brightness',
      (tester) async {
        final b = f.Backend();
        b.reader.rows = [
          f.row(f.firstId, '2026-01-01', -1),
          f.row(f.lastId, '2026-01-02', 0),
          f.row('cccccccc-bbbb-4ccc-8ddd-eeeeeeeeeeee', '2026-01-03', 1),
        ];
        await mount(tester, detail(b), brightness: brightness);
        await balances(tester);
        final error = Theme.of(tester.element(find.text('Daily Balances (3)')))
            .colorScheme
            .error;
        for (final value in ['-1.00 EUR', '0.00 EUR', '1.00 EUR']) {
          final texts = tester.widgetList<Text>(find.text(value));
          expect(texts, isNotEmpty);
          for (final text in texts) {
            expect(
              text.style?.color,
              value.startsWith('-') ? error : isNot(error),
            );
          }
        }
      },
    );
  }
  for (final brightness in Brightness.values) {
    testWidgets('balance editor review fit narrow large-text $brightness', (
      tester,
    ) async {
      final b = f.Backend();
      await mount(
        tester,
        detail(b),
        width: 320,
        scale: 1.5,
        brightness: brightness,
      );
      await balances(tester);
      await tap(tester, 'balance-create');
      await input(tester, '2026-01-03', '-0.125');
      expect(tester.takeException(), isNull);
      adjacency(tester);
      expect(
        tester.widget<Text>(find.text('-0.125 EUR')).style!.color,
        Theme.of(tester.element(find.byType(BalanceReviewPage)))
            .colorScheme
            .error,
      );
      await tap(tester, 'balance-review-back');
      expect(b.writes, isEmpty);
    });
  }
}
