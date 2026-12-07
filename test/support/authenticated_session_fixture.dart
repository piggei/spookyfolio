import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/session_store.dart';
import 'package:spookyfolio/auth_client.dart';
import 'package:spookyfolio/server_info.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/holding_detail_data.dart';

import '../account_management_shell_test.dart' as accounts;

// Same restoration/authentication seams as session_gate_logout_test.dart.
class SessionStoreFixture extends SessionStore {
  SavedCredentials? credentials = const SavedCredentials(
    serverUrl: 'https://example.test',
    securityToken: 'saved',
  );
  int clears = 0, saves = 0;
  @override
  Future<SavedCredentials?> read() async => credentials;
  @override
  Future<void> clear() async {
    clears++;
    credentials = null;
  }

  @override
  Future<void> save(SavedCredentials value) async {
    saves++;
    credentials = value;
  }
}

class AuthFixture extends AuthClient {
  @override
  Future<String> authenticate({
    required String serverUrl,
    required String accessToken,
  }) async => 'jwt-$accessToken';
}

const operationId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';

class SessionPortfolio extends accounts.ShellAccounts {
  int activityReads = 0;
  bool removed = false;
  double units = 1;
  final extra = <PortfolioActivity>[];
  Completer<PortfolioActivity>? pendingActivity;
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => const GhostfolioProfile(
    id: 'owner',
    isRestrictedView: false,
    baseCurrency: 'EUR',
    permissions: [
      'createActivity',
      'updateActivity',
      'deleteActivity',
      'createAccount',
      'updateAccount',
      'deleteAccount',
    ],
    scopes: [
      'activity:create',
      'activity:update',
      'activity:delete',
      'account:read',
      'account:create',
      'account:update',
      'account:delete',
      'portfolio:read:values',
    ],
  );
  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioSnapshot(
    holdings: [
      PortfolioHolding(
        symbol: 'ETF',
        name: 'World ETF',
        dataSource: 'YAHOO',
        value: 100,
        allocation: 1,
      ),
    ],
  );
  @override
  Future<HoldingDetailData> getHoldingDetail({
    required String serverUrl,
    required String jwt,
    required String dataSource,
    required String symbol,
  }) async => const HoldingDetailData(
    assetCurrency: 'EUR',
    marketPrice: 99,
    quantity: 1,
  );
  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    activityReads++;
    final rows = [if (!removed) activity, ...extra];
    return ActivityBatch(activities: rows, count: rows.length);
  }

  PortfolioActivity get activity => PortfolioActivity(
    id: operationId,
    date: DateTime.utc(2026, 12, 4),
    type: 'BUY',
    name: 'Activity ETF',
    symbol: 'ETF',
    currency: 'EUR',
    quantity: units,
    unitPrice: 99,
    fee: 1,
    dataSource: 'YAHOO',
  );
  @override
  Future<PortfolioActivity> getActivityById({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) => pendingActivity?.future ?? Future.value(activity);
  @override
  Future<Map<String, dynamic>> getEditableActivityJson({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) async => {
    'id': operationId,
    'date': '2026-12-04',
    'type': 'BUY',
    'currency': 'EUR',
    'quantity': units,
    'unitPrice': 99,
    'fee': 1,
    'accountId': data['id'],
    'assetProfile': {
      'symbol': 'ETF',
      'dataSource': 'YAHOO',
      'currency': 'EUR',
      'name': 'Activity ETF',
    },
  };
  @override
  Future<PortfolioAccountBalances> getAccountBalances({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async => const PortfolioAccountBalances([]);
}

Widget authenticatedApp(
  SessionStoreFixture store,
  SessionPortfolio api, {
  Key? gateKey,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: SessionGate(
    key: gateKey,
    inspect: (_) async => const ServerInfo(isGhostfolioNg: false),
    sessionStore: store,
    authClient: AuthFixture(),
    portfolioClient: api,
  ),
);

Future<void> sessionBack(
  WidgetTester tester, {
  bool predictive = false,
  bool cancel = false,
}) async {
  if (!predictive) {
    await tester.binding.handlePopRoute();
    await tester.pump();
    return;
  }
  for (final call in [
    const MethodCall('startBackGesture', {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    }),
    const MethodCall('updateBackGestureProgress', {
      'touchOffset': [120.0, 300.0],
      'progress': 0.6,
      'swipeEdge': 0,
    }),
    MethodCall(cancel ? 'cancelBackGesture' : 'commitBackGesture'),
  ]) {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/backgesture',
      const StandardMethodCodec().encodeMethodCall(call),
      (_) {},
    );
    await tester.pump();
  }
}

Future<void> sessionSection(WidgetTester tester, String section) async {
  await tester.tap(find.byKey(const ValueKey('main-navigation')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('section-$section')));
  await tester.pumpAndSettle();
}
