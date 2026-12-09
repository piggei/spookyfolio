import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:spookyfolio/activity_feed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_data_changes.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/account_detail_page.dart';
import 'package:spookyfolio/holding_detail.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/activity_models.dart';

import 'activity_data_invalidation_test.dart' show ReadProbe;
import 'cash_ui_test.dart' as cash;
import 'cash_contract_test.dart' as contract;

class ViewsProbe extends ReadProbe {
  int balances = 0, transactions = 0, accountReads = 0;
  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    accountReads++;
    return super.getAccountById(
      serverUrl: serverUrl,
      jwt: jwt,
      accountId: accountId,
    );
  }

  @override
  Future<PortfolioAccountBalances> getAccountBalances({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    balances++;
    return const PortfolioAccountBalances([]);
  }

  @override
  Future<ActivityBatch> getHoldingActivities({
    required String serverUrl,
    required String jwt,
    required String dataSource,
    required String symbol,
    int skip = 0,
    int take = 20,
  }) async {
    transactions++;
    return const ActivityBatch(activities: [], count: 0);
  }
}

class RacingActivities extends PortfolioClient {
  int reads = 0;
  final first = Completer<ActivityBatch>();
  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) {
    reads++;
    return reads == 1
        ? first.future
        : Future.value(
            ActivityBatch(
              activities: [
                PortfolioActivity(
                  id: 'fresh',
                  date: DateTime.utc(2026, 12, 4),
                  type: 'BUY',
                  name: 'Fresh authoritative activity',
                  currency: 'EUR',
                  quantity: 1,
                  unitPrice: 9,
                ),
              ],
              count: 1,
            ),
          );
  }
}

class CashHoldingProbe extends ViewsProbe {
  @override
  PortfolioSnapshot snapshot() => PortfolioSnapshot(
    holdings: [
      PortfolioHolding(
        symbol: 'EUR',
        name: 'EUR',
        value: units * 100,
        allocation: 1,
      ),
    ],
  );
}

void main() {
  for (final balancesOpened in [false, true]) {
    testWidgets(
      'loaded account invalidates overview; balances lazy=$balancesOpened',
      (tester) async {
        final api = ViewsProbe();
        final clock = ActivityDataChanges();
        addTearDown(clock.dispose);
        final account = PortfolioAccount.fromJson(api.data);
        await tester.pumpWidget(
          ActivityDataScope(
            changes: clock,
            child: MaterialApp(
              localizationsDelegates: appLocalizationDelegates,

              home: AccountDetailPage(
                account: account,
                baseCurrency: 'EUR',
                serverUrl: 'https://example.test',
                jwt: 'jwt',
                client: api,
                profile: await api.getProfile(
                  serverUrl: 'https://example.test',
                  jwt: 'jwt',
                ),
                sessionLease: ActivitySessionLease(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (balancesOpened) {
          await tester.tap(find.text('Balances'));
          await tester.pumpAndSettle();
        }
        final before = api.accountReads, reads = api.balances;
        api.data['balance'] = 77;
        clock.confirmed(ActivityEditorResult.updated);
        await tester.pumpAndSettle();
        expect(api.accountReads, greaterThan(before));
        expect(api.balances, reads + (balancesOpened ? 1 : 0));
        if (!balancesOpened) {
          expect(api.balances, 0);
          await tester.tap(find.text('Balances'));
          await tester.pumpAndSettle();
          expect(api.balances, 1);
        }
        expect(find.text('Daily Balances (0)'), findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          1,
        );
        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        expect(find.text('77.00 EUR'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final activitiesOpened in [false, true]) {
    testWidgets(
      'holding authoritative detail refreshed, Activity lazy=$activitiesOpened',
      (tester) async {
        final api = ViewsProbe();
        final clock = ActivityDataChanges();
        addTearDown(clock.dispose);
        await tester.pumpWidget(
          ActivityDataScope(
            changes: clock,
            child: MaterialApp(
              localizationsDelegates: appLocalizationDelegates,

              home: HoldingDetailPage(
                financialProfile: await api.getProfile(
                  serverUrl: 'https://example.test',
                  jwt: 'jwt',
                ),
                holding: api.snapshot().holdings.single,
                baseCurrency: 'EUR',
                serverUrl: 'https://example.test',
                jwt: 'jwt',
                client: api,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (activitiesOpened) {
          await tester.tap(find.text('Activity'));
          await tester.pumpAndSettle();
        }
        final reads = api.transactions;
        api.units = 3;
        clock.confirmed(ActivityEditorResult.deleted);
        await tester.pumpAndSettle();
        expect(api.detailsReads, 1);
        expect(api.transactions, reads + (activitiesOpened ? 1 : 0));
        if (!activitiesOpened) {
          expect(api.transactions, 0);
          await tester.tap(find.text('Activity'));
          await tester.pumpAndSettle();
          expect(api.transactions, 1);
        }
        await tester.tap(find.text('Analysis'));
        await tester.pumpAndSettle();
        expect(find.text('300.00 EUR'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'NG Cash refresh after Activity invalidation performs only GETs',
    (tester) async {
      final backend = cash.Backend();
      final clock = ActivityDataChanges();
      addTearDown(clock.dispose);
      await cash.mount(
        tester,
        ActivityDataScope(
          changes: clock,
          child: CashPage(
            serverUrl: 'https://example.test',
            jwt: 'jwt',
            accountId: contract.account,
            baseCurrency: 'EUR',
            lease: ActivitySessionLease(),
            profile: cash.profile(),
            service: backend.service,
            onChanged: () {
              fail('Activity invalidation must not be a Cash mutation');
            },
            isContextValid: () => true,
          ),
        ),
      );
      final reads = backend.calls.length;
      clock.confirmed(ActivityEditorResult.created);
      await tester.pumpAndSettle();
      expect(backend.calls.length, reads + 1);
      expect(backend.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'invalidation supersedes a pending Feed read and coalesces same-frame notifications',
    (tester) async {
      final api = RacingActivities();
      final clock = ActivityDataChanges();
      addTearDown(clock.dispose);
      await tester.pumpWidget(
        ActivityDataScope(
          changes: clock,
          child: MaterialApp(
            localizationsDelegates: appLocalizationDelegates,

            home: ActivityFeed(
              serverUrl: 'https://example.test',
              jwt: 'jwt',
              active: true,
              client: api,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(api.reads, 1);
      clock.confirmed(ActivityEditorResult.updated);
      await tester.pumpAndSettle();
      expect(api.reads, 2);
      expect(find.text('Fresh authoritative activity'), findsOneWidget);
      api.first.complete(
        ActivityBatch(
          activities: [
            PortfolioActivity(
              id: 'stale',
              date: DateTime.utc(2026, 12, 4),
              type: 'BUY',
              name: 'Stale obsolete activity',
              currency: 'EUR',
              quantity: 1,
              unitPrice: 1,
            ),
          ],
          count: 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Stale obsolete activity'), findsNothing);
      clock.confirmed(ActivityEditorResult.created);
      clock.confirmed(ActivityEditorResult.deleted);
      await tester.pumpAndSettle();
      expect(clock.revision, 3);
      expect(api.reads, 3);
      expect(find.text('Fresh authoritative activity'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Holding Cash consumes authoritative snapshot after Activity invalidation',
    (tester) async {
      final clock = ActivityDataChanges();
      addTearDown(clock.dispose);
      final api = CashHoldingProbe();
      await tester.pumpWidget(
        ActivityDataScope(
          changes: clock,
          child: MaterialApp(
            localizationsDelegates: appLocalizationDelegates,

            home: HoldingDetailPage(
              financialProfile: await api.getProfile(
                serverUrl: 'https://example.test',
                jwt: 'jwt',
              ),
              holding: api.snapshot().holdings.single,
              baseCurrency: 'EUR',
              serverUrl: 'https://example.test',
              jwt: 'jwt',
              client: api,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('100.00 EUR'), findsWidgets);
      api.units = 3;
      clock.confirmed(ActivityEditorResult.created);
      await tester.pumpAndSettle();
      expect(api.detailsReads, 1);
      expect(find.text('300.00 EUR'), findsWidgets);
      expect(find.text('100.00 EUR'), findsNothing);
    },
  );
}
