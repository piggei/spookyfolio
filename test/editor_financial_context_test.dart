import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_detail_page.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/account_editor_page.dart';
import 'package:spookyfolio/balance_editor_page.dart';
import 'package:spookyfolio/cash_page.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'activity_edit_integration_test.dart' as activity;
import 'account_management_ui_test.dart' as accounts;
import 'account_test_support.dart' as a;
import 'balance_ui_test.dart' as balances;
import 'balance_test_support.dart' as b;
import 'cash_ui_test.dart' as cash;
import 'cash_contract_test.dart' as contract;

GhostfolioProfile currencyProfile(GhostfolioProfile p, String currency) =>
    GhostfolioProfile(
      id: p.id,
      baseCurrency: currency,
      permissions: p.permissions,
      scopes: p.scopes,
      isRestrictedView: p.isRestrictedView,
    );

class ActivityReader extends activity.IntegrationReader {
  ActivityReader(super.backend);
  String currency = 'EUR';
  Completer<GhostfolioProfile>? pendingProfile;
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async =>
      pendingProfile?.future ??
      currencyProfile(activity.writableProfile(), currency);
}

class CashReader extends cash.Reader {
  String currency = 'USD';
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => currencyProfile(cash.profile(), currency);
}

void main() {
  testWidgets(
    'Activity EDIT opens with current base currency and preserves transaction EUR',
    (tester) async {
      final backend = activity.BackendState(),
          reader = ActivityReader(activity.BackendState());
      await accounts.mount(
        tester,
        ActivityDetailPage(
          activityId: activity.activityId,
          serverUrl: 'https://test.invalid',
          jwt: 'jwt',
          baseCurrency: 'EUR',
          profile: activity.writableProfile(),
          client: reader,
          activityService: activity.IntegrationManagement(backend),
          sessionLease: ActivitySessionLease(),
        ),
      );
      reader.currency = 'USD';
      await accounts.tapKey(tester, 'activity-detail-edit');
      final editor = tester.widget<ActivityEditorPage>(
        find.byType(ActivityEditorPage),
      );
      expect(editor.baseCurrency, 'USD');
      expect(editor.initialActivity!.currency, 'EUR');
      expect(backend.writes, 0);
      expect(backend.deletes, 0);
    },
  );
  testWidgets(
    'Activity CREATE rereads opening context instead of cached feed profile',
    (tester) async {
      final backend = activity.BackendState();
      final reader = ActivityReader(backend)..currency = 'USD';
      await accounts.mount(
        tester,
        ActivityFeed(
          active: true,
          serverUrl: 'https://test.invalid',
          jwt: 'jwt',
          baseCurrency: 'EUR',
          client: reader,
          profile: activity.writableProfile(),
          sessionLease: ActivitySessionLease(),
        ),
      );
      await accounts.tapKey(tester, 'add-activity');
      expect(
        tester
            .widget<ActivityEditorPage>(find.byType(ActivityEditorPage))
            .baseCurrency,
        'USD',
      );
      expect(backend.writes, 0);
    },
  );
  testWidgets(
    'Activity opening response is ignored after session lease invalidation',
    (tester) async {
      final backend = activity.BackendState();
      final reader = ActivityReader(backend);
      final lease = ActivitySessionLease();
      await accounts.mount(
        tester,
        ActivityFeed(
          active: true,
          serverUrl: 'https://test.invalid',
          jwt: 'jwt',
          baseCurrency: 'EUR',
          client: reader,
          profile: activity.writableProfile(),
          sessionLease: lease,
        ),
      );
      final pending = reader.pendingProfile = Completer<GhostfolioProfile>();
      await tester.tap(find.byKey(const ValueKey('add-activity')));
      await tester.pump();
      lease.invalidate();
      pending.complete(currencyProfile(activity.writableProfile(), 'USD'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityEditorPage), findsNothing);
      expect(backend.writes, 0);
    },
  );
  testWidgets(
    'Account CREATE uses verified catalog profile rather than widget base currency',
    (tester) async {
      final reader = a.AccountReader();
      final writer = a.AccountWriter(reader);
      await accounts.mount(
        tester,
        accounts.accounts(reader, writer, ActivitySessionLease()),
      );
      reader.profile = currencyProfile(reader.profile, 'USD');
      await accounts.tapKey(tester, 'account-create');
      expect(
        tester
            .widget<AccountEditorPage>(find.byType(AccountEditorPage))
            .baseCurrency,
        'USD',
      );
      expect(writer.writes, 0);
    },
  );
  testWidgets(
    'Account EDIT rereads opening context and keeps original account currency',
    (tester) async {
      final reader = a.AccountReader();
      final writer = a.AccountWriter(reader);
      await accounts.mount(
        tester,
        accounts.accounts(reader, writer, ActivitySessionLease()),
      );
      await accounts.openDetail(tester);
      reader.profile = currencyProfile(reader.profile, 'USD');
      await accounts.tapKey(tester, 'account-detail-edit');
      final editor = tester.widget<AccountEditorPage>(
        find.byType(AccountEditorPage),
      );
      expect(editor.baseCurrency, 'USD');
      expect(editor.original!.currency, 'EUR');
      expect(writer.writes, 0);
    },
  );
  testWidgets(
    'Cash editor uses fresh base context while event and account remain EUR',
    (tester) async {
      final backend = cash.Backend();
      final reader = CashReader();
      final service = CashService(
        reader: reader,
        client: backend.service.client,
      );
      await accounts.mount(
        tester,
        CashPage(
          serverUrl: 'https://test.invalid',
          jwt: 'jwt',
          accountId: contract.account,
          baseCurrency: 'EUR',
          lease: ActivitySessionLease(),
          profile: cash.profile(),
          service: service,
          onChanged: () {},
          isContextValid: () => true,
        ),
      );
      await accounts.tapKey(tester, 'cash-add');
      final editor = tester.widget<CashEditorPage>(find.byType(CashEditorPage));
      expect(editor.baseCurrency, 'USD');
      expect(editor.account.currency, 'EUR');
      expect(editor.snapshot.currency, 'EUR');
      expect(backend.calls.where((r) => r.method != 'GET'), isEmpty);
    },
  );
  testWidgets(
    'Legacy balance editor retains account currency under different base context',
    (tester) async {
      final backend = b.Backend();
      backend.reader.balanceProfile = currencyProfile(
        backend.reader.balanceProfile,
        'USD',
      );
      await balances.mount(tester, balances.detail(backend));
      await balances.balances(tester);
      await balances.tap(tester, 'balance-create');
      expect(find.byType(BalanceEditorPage), findsOneWidget);
      expect(find.text('Currency: EUR'), findsOneWidget);
      expect(backend.writes, isEmpty);
    },
  );
  testWidgets(
    'Managed balance shortcut passes current base currency to existing reconciliation',
    (tester) async {
      final backend = b.Backend()..cashRevision = 3;
      backend.reader.managed = true;
      backend.reader.balanceProfile = currencyProfile(
        backend.reader.balanceProfile,
        'USD',
      );
      await balances.mount(tester, balances.detail(backend, ng: true));
      await balances.balances(tester);
      await balances.tap(tester, 'balance-create');
      final editor = tester.widget<CashEditorPage>(find.byType(CashEditorPage));
      expect(editor.baseCurrency, 'USD');
      expect(editor.account.currency, 'EUR');
      expect(editor.mode, 'CHECKPOINT');
      expect(backend.writes, isEmpty);
    },
  );
}
