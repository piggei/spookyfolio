import 'package:spookyfolio/l10n/generated/app_localizations.dart';

import 'support/holding_context_fixture.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/holding_transactions.dart';
import 'package:spookyfolio/holding_detail.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'balance_test_support.dart' as balances;
import 'cash_ui_test.dart' as cash;
import 'cash_ui_polish_test.dart' as labels;
import 'cash_contract_test.dart' as contract;
import 'support/ui_layout_checks.dart';

final operation = PortfolioActivity(
  id: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
  date: DateTime.utc(2026, 12, 2),
  type: 'BUY',
  symbol: 'ETF',
  name: 'World ETF',
  currency: 'EUR',
  quantity: 1,
  unitPrice: 99,
  fee: 1,
  tax: 2,
);

class Reader extends balances.Reader {
  ActivityBatch get batch => ActivityBatch(activities: [operation], count: 1);
  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async => batch;
  @override
  Future<ActivityBatch> getActivitiesForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    int skip = 0,
    int take = 40,
  }) async => batch;
  @override
  Future<ActivityBatch> getHoldingActivities({
    required String serverUrl,
    required String jwt,
    required String dataSource,
    required String symbol,
    int skip = 0,
    int take = 20,
  }) async => batch;
}

void noTechnicalText(WidgetTester tester, Finder root) {
  final texts = tester
      .widgetList<Text>(find.descendant(of: root, matching: find.byType(Text)))
      .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
      .join('\n');
  expect(texts, isNot(matches(RegExp(r'#[0-9]+'))));
  expect(texts, isNot(contains(contract.eventId)));
  expect(texts, isNot(contains(operation.id)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAuditFont);
  for (final width in [360.0, 412.0]) {
    for (final screen in [
      'Activity Feed',
      'Account Activity',
      'Holding Activity',
    ]) {
      testWidgets(
        '$screen actual card date type amount and charges geometry width=$width',
        (tester) async {
          final reader = Reader();
          final Widget page = screen == 'Holding Activity'
              ? Scaffold(
                  body: HoldingTransactions(
                    serverUrl: 'https://example.test',
                    jwt: 'jwt',
                    dataSource: 'YAHOO',
                    symbol: 'ETF',
                    client: reader,
                  ),
                )
              : screen == 'Account Activity'
              ? AccountDetailPage(
                  account: PortfolioAccount.fromJson(reader.data),
                  baseCurrency: 'EUR',
                  serverUrl: 'https://example.test',
                  jwt: 'jwt',
                  client: reader,
                  profile: reader.balanceProfile,
                  sessionLease: ActivitySessionLease(),
                )
              : Scaffold(
                  body: ActivityFeed(
                    serverUrl: 'https://example.test',
                    jwt: 'jwt',
                    active: true,
                    client: reader,
                  ),
                );
          await mountAudit(
            tester,
            page,
            width: width,
            scale: width == 360 ? 1.3 : 1,
          );
          if (screen == 'Account Activity') {
            await tester.tap(find.text('Activity').last);
            await tester.pumpAndSettle();
          }
          final card = find.byType(ActivityCard);
          sameLine(
            tester,
            find.descendant(of: card, matching: find.text('12/2/2026')),
            find.descendant(of: card, matching: find.text('BUY')),
          );
          final header = find.byKey(const ValueKey('activity-card-header')),
              amount = find.byKey(const ValueKey('activity-card-economic')),
              charges = find.byKey(const ValueKey('activity-card-charges'));
          final instrument = find.byKey(
            const ValueKey('activity-card-instrument'),
          );
          expect(
            tester.getRect(instrument).top,
            greaterThan(tester.getRect(header).bottom),
          );
          expect(
            tester.getRect(charges).top,
            greaterThan(tester.getRect(instrument).bottom),
          );
          expect(
            tester.getRect(amount).top,
            greaterThan(tester.getRect(charges).bottom),
          );
          noTechnicalText(tester, card);
          expect(tester.takeException(), isNull);
          if (width == 360 && screen == 'Activity Feed') {
            await captureAudit(tester, 'activity-card');
          }
        },
      );
    }
  }
  testWidgets(
    'future operation type stays on first line and zero charges stay hidden',
    (tester) async {
      final item = PortfolioActivity(
        id: operation.id,
        date: operation.date,
        type: 'FUTURE_OPERATION_WITH_A_LONG_NAME',
        currency: 'EUR',
        value: 100,
        fee: 0,
        tax: 0,
      );
      await mountAudit(
        tester,
        Scaffold(body: ActivityCard(activity: item)),
        width: 320,
        scale: 1.5,
      );
      sameLine(tester, find.text('12/2/2026'), find.text(item.type));
      expect(find.byKey(const ValueKey('activity-card-charges')), findsNothing);
      expect(item.fee, 0);
      expect(item.tax, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Holding Cash is a refreshable position summary and contains no operation cards',
    (tester) async {
      await mountAudit(
        tester,
        HoldingDetailPage(
          client: HoldingContextClient(),
          financialProfile: const GhostfolioProfile(
            id: 'test-user',
            baseCurrency: 'EUR',
          ),
          holding: PortfolioHolding(
            symbol: 'EUR',
            name: 'EUR',
            dataSource: 'MANUAL',
            value: 100,
            allocation: .1,
          ),
          baseCurrency: 'EUR',
          serverUrl: 'https://example.test',
          jwt: 'jwt',
        ),
      );
      expect(find.byType(ActivityCard), findsNothing);
      expect(find.text('Cash balance'), findsOneWidget);
      expect(find.byType(RefreshIndicator), findsOneWidget);
      noTechnicalText(tester, find.byType(HoldingDetailPage));
    },
  );
  testWidgets(
    'Cash absolute balances use error only for negatives in dark theme',
    (tester) async {
      for (final value in ['-100', '0', '100']) {
        final b = cash.Backend();
        b.data = {
          ...b.data,
          'events': [
            {
              'id': contract.eventId,
              'date': '2026-12-02',
              'sequence': 1,
              'type': 'CHECKPOINT',
              'balance': value,
              'fee': '0',
            },
          ],
        };
        await mountAudit(
          tester,
          Scaffold(
            body: CashPage(
              serverUrl: 'https://example.test',
              jwt: 'jwt',
              accountId: contract.account,
              baseCurrency: 'EUR',
              lease: ActivitySessionLease(),
              profile: cash.profile(),
              service: b.service,
              onChanged: () {},
              isContextValid: () => true,
            ),
          ),
          brightness: Brightness.dark,
        );
        final text = find.text(
          'Absolute balance: ${double.parse(value).toStringAsFixed(2)} EUR',
        );
        final colors = Theme.of(tester.element(text)).colorScheme;
        expect(
          tester.widget<Text>(text).style!.color,
          value.startsWith('-') ? colors.error : colors.onSurface,
        );
        expect(b.writes, isEmpty);
        if (value == '-100') await captureAudit(tester, 'cash-checkpoint-dark');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
  testWidgets(
    'Cash source labels remain lazy for offscreen events and bounded to two reads',
    (tester) async {
      final b = cash.Backend();
      final reader = labels.LabelsReader();
      b.data = {
        ...b.data,
        'events': [
          for (var i = 0; i < 200; i++)
            {
              'id': 'aaaaaaaa-bbbb-4ccc-8ddd-${i.toString().padLeft(12, '0')}',
              'type': 'MOVEMENT',
              'amount': '-100',
              'fee': '0',
              'date': '2026-12-02',
              'sequence': i + 1,
              'orderId':
                  'cccccccc-bbbb-4ccc-8ddd-${i.toString().padLeft(12, '0')}',
            },
        ],
      };
      final service = CashService(client: b.service.client, reader: reader);
      await mountAudit(
        tester,
        Scaffold(
          body: CashPage(
            serverUrl: 'https://example.test',
            jwt: 'jwt',
            accountId: contract.account,
            baseCurrency: 'EUR',
            lease: ActivitySessionLease(),
            profile: GhostfolioProfile(
              id: 'owner',
              permissions: cash.profile().permissions,
              scopes: [...cash.profile().scopes, 'activity:read'],
              isRestrictedView: false,
            ),
            service: service,
            onChanged: () {},
            isContextValid: () => true,
          ),
        ),
      );
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(reader.calls, greaterThan(0));
      expect(
        reader.calls,
        lessThan(200),
        reason: 'Offscreen events must not enqueue activity source reads',
      );
      expect(reader.maximum, lessThanOrEqualTo(2));
      final before = reader.calls;
      await tester.drag(
        find.byKey(const ValueKey('cash-event-list')),
        const Offset(0, -600),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(reader.calls, greaterThan(before));
      expect(reader.calls, lessThan(200));
      expect(reader.maximum, lessThanOrEqualTo(2));
      expect(b.writes, isEmpty);
    },
  );
  for (final kind in [
    'manual-zero',
    'manual-fee',
    'all-optional',
    'linked',
    'checkpoint',
    'transfer',
    'partial-transfer',
    'empty-note',
    'classified',
  ]) {
    testWidgets(
      'Cash $kind card ordering optional fields and original data preserved',
      (tester) async {
        final b = cash.Backend();
        final event = <String, dynamic>{
          'id': contract.eventId,
          'date': '2026-12-02',
          'sequence': 923,
          'type': kind == 'checkpoint' ? 'CHECKPOINT' : 'MOVEMENT',
          if (kind == 'checkpoint') 'balance': '-100',
          if (kind != 'checkpoint') 'amount': '-100',
          'fee': (kind == 'manual-fee' || kind == 'all-optional')
              ? '1.125'
              : '0.000',
          'comment': kind == 'empty-note'
              ? '   '
              : (kind == 'manual-fee' || kind == 'all-optional')
              ? 'Broker fee'
              : null,
          'economicClassification':
              (kind == 'classified' || kind == 'all-optional')
              ? 'EXPENSE'
              : null,
          if (kind == 'linked')
            'orderId': 'cccccccc-bbbb-4ccc-8ddd-eeeeeeeeeeee',
          if (kind == 'transfer')
            'transferId': 'dddddddd-bbbb-4ccc-8ddd-eeeeeeeeeeee',
          if (kind == 'partial-transfer')
            'transferCounterparty': {
              'accountId': 'eeeeeeee-bbbb-4ccc-8ddd-eeeeeeeeeeee',
            },
          if (kind == 'transfer')
            'transferCounterparty': {
              'accountId': 'eeeeeeee-bbbb-4ccc-8ddd-eeeeeeeeeeee',
              'amount': '100',
              'currency': 'EUR',
            },
        };
        b.data = {
          ...b.data,
          'openingBalance': {
            'date': '0001-01-01',
            'balance': '0',
            'sequence': 0,
          },
          'events': [event],
        };
        final before = jsonEncode(b.data);
        final service = CashService(
          client: b.service.client,
          reader: labels.LabelsReader(),
        );
        await mountAudit(
          tester,
          Scaffold(
            body: CashPage(
              serverUrl: 'https://example.test',
              jwt: 'jwt',
              accountId: contract.account,
              baseCurrency: 'EUR',
              lease: ActivitySessionLease(),
              profile: GhostfolioProfile(
                id: 'owner',
                permissions: cash.profile().permissions,
                scopes: [...cash.profile().scopes, 'activity:read'],
                isRestrictedView: false,
              ),
              service: service,
              onChanged: () {},
              isContextValid: () => true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 30));
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(CashPage)),
        )!;
        final label = kind == 'linked'
            ? l10n.activityTypeBuy
            : kind == 'checkpoint'
            ? l10n.cashReconciliation
            : (kind == 'transfer' || kind == 'partial-transfer')
            ? l10n.cashTransferOut
            : (kind == 'classified' || kind == 'all-optional')
            ? l10n.cashExpense
            : l10n.cashMovement;
        final card = find.byKey(ValueKey('cash-event-${contract.eventId}'));
        final header = find.byKey(ValueKey('cash-header-${contract.eventId}')),
            amount = find.byKey(ValueKey('cash-amount-${contract.eventId}')),
            classification = find.byKey(
              ValueKey('cash-classification-${contract.eventId}'),
            );
        sameLine(
          tester,
          find.descendant(of: header, matching: find.text('12/2/2026')),
          find.descendant(of: header, matching: find.text(label)),
        );
        expect(
          tester.widget<Text>(amount).style?.color,
          kind == 'checkpoint'
              ? Theme.of(tester.element(amount)).colorScheme.error
              : isNot(Theme.of(tester.element(amount)).colorScheme.error),
        );
        expect(
          tester.getRect(amount).top - tester.getRect(header).bottom,
          closeTo(8, .1),
        );
        expect(find.text('Cash Movements (1)'), findsOneWidget);
        expect(find.text('1/1/0001'), findsNothing);
        expect(find.textContaining('Opening:'), findsNothing);
        expect(find.textContaining('running balances'), findsNothing);
        expect(find.textContaining('Balance History'), findsNothing);
        expect(find.text('Unclassified'), findsNothing);
        expect(
          find.byKey(ValueKey('cash-fee-${contract.eventId}')),
          (kind == 'manual-fee' || kind == 'all-optional')
              ? findsOneWidget
              : findsNothing,
        );
        if (kind == 'manual-fee' || kind == 'all-optional') {
          expect(
            tester.getRect(find.text('Fee: 1.13 EUR')).top,
            greaterThanOrEqualTo(tester.getRect(amount).bottom),
          );
        }
        if (kind == 'linked') {
          expect(find.text('Includes activity charges'), findsOneWidget);
        }
        if (kind == 'checkpoint') {
          expect(find.text('Absolute balance: -100.00 EUR'), findsOneWidget);
        }
        expect(
          classification,
          (kind == 'classified' || kind == 'all-optional')
              ? findsOneWidget
              : findsNothing,
        );
        if (kind == 'classified' || kind == 'all-optional') {
          expect(tester.widget<Text>(classification).data, l10n.cashExpense);
        }
        if (kind == 'classified') {
          expect(
            tester.getRect(classification).top,
            greaterThanOrEqualTo(tester.getRect(amount).bottom),
          );
        }
        expect(
          find.byKey(ValueKey('cash-notes-${contract.eventId}')),
          (kind == 'manual-fee' || kind == 'all-optional')
              ? findsOneWidget
              : findsNothing,
        );
        if (kind == 'all-optional') {
          expect(
            tester.getRect(classification).top,
            greaterThanOrEqualTo(
              tester.getRect(find.text('Fee: 1.13 EUR')).bottom,
            ),
          );
          expect(
            tester.getRect(find.text('Broker fee')).top,
            greaterThanOrEqualTo(tester.getRect(classification).bottom),
          );
        }
        final preferences = find.byKey(const ValueKey('cash-preferences')),
            add = find.byKey(const ValueKey('cash-add'));
        expect(
          tester.widget<IconButton>(preferences).tooltip,
          'Cash preferences',
        );
        expect(
          tester.getRect(add).top,
          closeTo(tester.getRect(preferences).top, .1),
        );
        expect(
          tester.getRect(preferences).left,
          greaterThanOrEqualTo(tester.getRect(add).right),
        );
        expect(tester.getRect(preferences).width, greaterThanOrEqualTo(48));
        if (kind == 'partial-transfer') {
          expect(find.textContaining('Counterparty amount:'), findsNothing);
          expect(find.textContaining('null'), findsNothing);
        }
        noTechnicalText(tester, card);
        expect(find.textContaining('eeeeeeee-bbbb'), findsNothing);
        expect(
          find.byTooltip('Edit Cash event'),
          kind == 'linked' || kind == 'transfer' || kind == 'partial-transfer'
              ? findsNothing
              : findsOneWidget,
        );
        expect(
          find.byTooltip('Delete Cash event'),
          kind == 'linked' || kind == 'transfer' || kind == 'partial-transfer'
              ? findsNothing
              : findsOneWidget,
        );
        if (kind == 'manual-zero') {
          await tester.tap(preferences);
          await tester.pumpAndSettle();
          expect(find.byType(CashEditorPage), findsOneWidget);
          expect(find.text('Always update cash balance'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
        }
        expect(b.writes, isEmpty);
        expect(jsonEncode(b.data), before);
        expect(tester.takeException(), isNull);
        if (kind == 'linked' || kind == 'manual-fee' || kind == 'checkpoint') {
          await captureAudit(tester, 'cash-$kind');
        }
      },
    );
  }
}
