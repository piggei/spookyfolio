import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/asset_lookup_models.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/portfolio_client.dart';

const _activityId = '11111111-2222-4333-8444-555555555555';

class _ReadClient extends PortfolioClient {
  int reads = 0;
  int filteredReads = 0;
  int lookups = 0;
  bool deny = false;
  bool denyProfile = false;
  int profileReads = 0;

  ActivityBatch get batch => ActivityBatch(
    activities: [
      PortfolioActivity(
        id: _activityId,
        date: DateTime.utc(2026, 11, 28),
        type: 'BUY',
        name: 'User instrument',
        symbol: 'ETF',
        currency: 'EUR',
        quantity: 2,
        unitPrice: 3,
        fee: 0,
        value: 6,
      ),
    ],
    count: 1,
  );

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profileReads++;
    if (denyProfile) {
      throw const PortfolioApiException(
        'Private profile diagnostic',
        statusCode: 503,
      );
    }
    return const GhostfolioProfile(
      isRestrictedView: false,
      id: 'user',
      baseCurrency: 'EUR',
    );
  }

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    reads++;
    if (deny) {
      throw const PortfolioApiException(
        'Private server diagnostic',
        statusCode: 403,
      );
    }
    return batch;
  }

  @override
  Future<ActivityBatch> getFilteredActivities({
    required String serverUrl,
    required String jwt,
    String? dataSource,
    String? symbol,
    String? accountId,
    int skip = 0,
    int take = 40,
  }) async {
    filteredReads++;
    return batch;
  }

  @override
  Future<AssetLookupResults> lookupAssets({
    required String serverUrl,
    required String jwt,
    required String query,
  }) async {
    lookups++;
    return const AssetLookupResults([
      AssetLookupItem(
        symbol: 'ETF',
        currency: 'EUR',
        dataSource: 'YAHOO',
        name: 'User instrument',
      ),
    ]);
  }
}

class _PendingUpdate extends ActivityManagementService {
  int calls = 0;
  final pending = Completer<Map<String, dynamic>>();
  @override
  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String activityId,
    required ActivityWriteRequest request,
    bool clearAccount = false,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) {
    calls++;
    return pending.future;
  }
}

Widget _app(ValueNotifier<Locale> locale, Widget child) =>
    ValueListenableBuilder<Locale>(
      valueListenable: locale,
      child: child,
      builder: (context, value, child) => MaterialApp(
        locale: value,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: child,
      ),
    );

AppLocalizations _strings(WidgetTester tester, Type widget) =>
    AppLocalizations.of(tester.element(find.byType(widget)))!;

void main() {
  test('presentation metadata never enters an activity REST payload', () {
    const request = ActivityWriteRequest(
      type: 'FEE',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'User fee',
      dataSource: 'MANUAL',
      quantity: '0',
      unitPrice: '0',
      fee: '2.5',
      cashDescription: ActivityCashDescription.keepExisting,
    );
    expect(request.toCreateJson(), {
      'type': 'FEE',
      'date': '2026-11-28',
      'currency': 'EUR',
      'symbol': 'User fee',
      'dataSource': 'MANUAL',
      'quantity': 0,
      'unitPrice': 0,
      'fee': 2.5,
    });
  });

  testWidgets(
    'locale change preserves loaded activity and active asset filter without REST reads',
    (tester) async {
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      final client = _ReadClient();
      await tester.pumpWidget(
        _app(
          locale,
          ActivityFeed(
            serverUrl: 'https://example.test',
            jwt: 'token',
            active: true,
            client: client,
            enableAssetFilter: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(client.reads, 1);
      await tester.tap(find.text('Filter by asset'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ETF');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('User instrument').last);
      await tester.pumpAndSettle();
      expect(client.filteredReads, 1);
      final state = tester.state(find.byType(ActivityFeed));
      locale.value = const Locale('it');
      await tester.pumpAndSettle();
      final l10n = _strings(tester, ActivityFeed);
      expect(find.text(l10n.activityCount(1)), findsOneWidget);
      expect(find.text('User instrument'), findsWidgets);
      expect(find.text('ETF · YAHOO'), findsOneWidget);
      expect(client.reads, 1);
      expect(client.filteredReads, 1);
      expect(client.lookups, 1);
      expect(identical(state, tester.state(find.byType(ActivityFeed))), isTrue);
    },
  );

  testWidgets(
    'displayed activity errors translate without retrying the failed request',
    (tester) async {
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      final client = _ReadClient()..deny = true;
      await tester.pumpWidget(
        _app(
          locale,
          ActivityFeed(
            serverUrl: 'https://example.test',
            jwt: 'token',
            active: true,
            client: client,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(_strings(tester, ActivityFeed).portfolioAccessDenied),
        findsOneWidget,
      );
      locale.value = const Locale('de');
      await tester.pumpAndSettle();
      expect(
        find.text(_strings(tester, ActivityFeed).portfolioAccessDenied),
        findsOneWidget,
      );
      expect(find.text('Private server diagnostic'), findsNothing);
      expect(client.reads, 1);
    },
  );

  testWidgets(
    'visible activity snackbar follows locale without repeating the profile read',
    (tester) async {
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      final client = _ReadClient()..denyProfile = true;
      await tester.pumpWidget(
        _app(
          locale,
          Scaffold(
            body: ActivityFeed(
              serverUrl: 'https://example.test',
              jwt: 'token',
              active: true,
              client: client,
              profile: const GhostfolioProfile(
                isRestrictedView: false,
                id: 'user',
                baseCurrency: 'EUR',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-activity')));
      await tester.pumpAndSettle();
      expect(
        find.text(_strings(tester, ActivityFeed).activityVerifyContextFailed),
        findsOneWidget,
      );
      locale.value = const Locale('it');
      await tester.pumpAndSettle();
      expect(
        find.text(_strings(tester, ActivityFeed).activityVerifyContextFailed),
        findsOneWidget,
      );
      expect(client.profileReads, 1);
      expect(client.reads, 1);
      expect(find.text('Private profile diagnostic'), findsNothing);
    },
  );

  testWidgets(
    'activity validation and retained editor input survive a locale change',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final locale = ValueNotifier(const Locale('en'));
      addTearDown(locale.dispose);
      final drafts = <ActivityWriteRequest>[];
      await tester.pumpWidget(
        _app(
          locale,
          ActivityEditorPage(
            serverUrl: 'https://example.test',
            jwt: 'token',
            baseCurrency: 'EUR',
            accounts: const [],
            onDraftReady: drafts.add,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('BUY').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('FEE').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description'),
        'User note: commissione',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount'),
        'invalid-number',
      );
      await tester.tap(find.text('Review activity'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(ActivityEditorPage));
      final english = _strings(tester, ActivityEditorPage);
      expect(
        find.text(english.activityInvalidAmount(english.activityFee)),
        findsOneWidget,
      );
      locale.value = const Locale('it');
      await tester.pumpAndSettle();
      final italian = _strings(tester, ActivityEditorPage);
      expect(
        find.text(italian.activityInvalidAmount(italian.activityFee)),
        findsOneWidget,
      );
      expect(find.text('User note: commissione'), findsOneWidget);
      expect(find.text('invalid-number'), findsOneWidget);
      expect(drafts, isEmpty);
      expect(
        identical(state, tester.state(find.byType(ActivityEditorPage))),
        isTrue,
      );
    },
  );

  testWidgets(
    'locale change during PUT keeps write lock and does not repeat the write',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final locale = ValueNotifier(const Locale('en'));
      final lease = ActivitySessionLease();
      addTearDown(locale.dispose);
      addTearDown(lease.dispose);
      final service = _PendingUpdate();
      await tester.pumpWidget(
        _app(
          locale,
          ActivityUpdateFlow(
            activityId: _activityId,
            serverUrl: 'https://example.test',
            jwt: 'token',
            sessionLease: lease,
            service: service,
            request: const ActivityWriteRequest(
              type: 'FEE',
              date: '2026-11-28',
              currency: 'EUR',
              symbol: 'User fee',
              dataSource: 'MANUAL',
              quantity: '0',
              unitPrice: '0',
              fee: '2.5',
              cashDescription: ActivityCashDescription.keepExisting,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('activity-update-save')));
      await tester.pump();
      locale.value = const Locale('it');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final l10n = _strings(tester, ActivityUpdateFlow);
      expect(find.text(l10n.activityUpdating), findsOneWidget);
      expect(find.text(l10n.activityKeepCashLink), findsOneWidget);
      expect(service.calls, 1);
      expect(
        tester
            .state<ActivityUpdateFlowState>(find.byType(ActivityUpdateFlow))
            .status,
        ActivityUpdateStatus.saving,
      );
      expect(
        tester.widget<PopScope<String>>(find.byType(PopScope<String>)).canPop,
        isFalse,
      );
      service.pending.complete({'id': _activityId});
      await tester.pumpAndSettle();
      expect(find.text(l10n.activityUpdatedSuccess), findsOneWidget);
      expect(service.calls, 1);
    },
  );
}
