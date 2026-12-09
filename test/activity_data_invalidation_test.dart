import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/server_info.dart';
import 'package:spookyfolio/login_page.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_detail_page.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_update_flow.dart';
import 'package:spookyfolio/activity_delete_flow.dart';

import 'support/authenticated_session_fixture.dart';
import 'invested_earned_navigation_test.dart' as navigation;

import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/activity_data_changes.dart';
import 'package:spookyfolio/activity_editor_result.dart';
import 'package:spookyfolio/mobile_shell.dart';

class ReadProbe extends SessionPortfolio {
  int detailsReads = 0, allocationReads = 0;
  final histories = <(String?, String?)>[];
  final activityAccounts = <String>[];
  Completer<PortfolioSnapshot>? delayedDetails;
  final profileCurrencies = <String>[];
  bool alternateSubscriptionHint = false;
  int profileReads = 0;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    final profile = await super.getProfile(serverUrl: serverUrl, jwt: jwt);
    profileReads++;
    if (profileCurrencies.isEmpty && !alternateSubscriptionHint) return profile;
    return GhostfolioProfile(
      id: profile.id,
      baseCurrency: profileCurrencies.isEmpty
          ? profile.baseCurrency
          : profileCurrencies.removeAt(0),
      locale: profile.locale,
      performanceCalculationType: profile.performanceCalculationType,
      permissions: [
        ...profile.permissions,
        if (alternateSubscriptionHint && profileReads.isEven)
          'enableSubscriptionInterstitial',
      ],
      scopes: profile.scopes,
      isRestrictedView: profile.isRestrictedView,
      portfolioTargets: profile.portfolioTargets,
    );
  }

  PortfolioSnapshot snapshot() => PortfolioSnapshot(
    holdings: [
      PortfolioHolding(
        symbol: 'ETF',
        name: 'World ETF',
        dataSource: 'YAHOO',
        value: units * 100,
        allocation: 1,
      ),
    ],
  );
  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    detailsReads++;
    return delayedDetails?.future ?? Future.value(snapshot());
  }

  @override
  Future<PortfolioSnapshot> getDetailsForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) => getDetails(serverUrl: serverUrl, jwt: jwt);
  @override
  Future<PortfolioSnapshot> getAllocationDetails({
    required String serverUrl,
    required String jwt,
    String? accountId,
    bool withMarkets = true,
  }) async {
    allocationReads++;
    return snapshot();
  }

  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async {
    histories.add((null, range));
    return const PortfolioHistory([]);
  }

  @override
  Future<PortfolioHistory> getHistoryForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    String? range,
  }) async {
    histories.add((accountId, range));
    return const PortfolioHistory([]);
  }

  @override
  Future<ActivityBatch> getActivitiesForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    int skip = 0,
    int take = 40,
  }) {
    activityAccounts.add(accountId);
    return getActivities(
      serverUrl: serverUrl,
      jwt: jwt,
      skip: skip,
      take: take,
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
  });
  tearDown(
    () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  for (final scenario in [
    'create false',
    'create true',
    'update',
    'delete',
    'update uncertain',
    'delete uncertain',
  ]) {
    final operation = scenario.split(' ').first;
    final uncertain = scenario.endsWith('uncertain');
    for (final gesture in [false, true]) {
      testWidgets(
        'invalidation $scenario warmed=$gesture returns through system Back',
        (tester) async {
          tester.view.physicalSize = const Size(800, 1600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final api = ReadProbe();
          await tester.pumpWidget(authenticatedApp(SessionStoreFixture(), api));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Select account'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Brokerage'));
          await tester.pumpAndSettle();
          await navigation.range(tester, 'YTD');
          if (gesture) {
            await tester.tap(
              find.byKey(const ValueKey('destination-allocations')),
            );
            await tester.pumpAndSettle();
          }
          await sessionSection(tester, 'portfolio');
          if (gesture) {
            await tester.tap(
              find.byKey(const ValueKey('destination-accounts')),
            );
            await tester.pumpAndSettle();
          }

          await tester.tap(find.byKey(const ValueKey('destination-activity')));
          await tester.pumpAndSettle();
          final before = api.activityReads;
          final detailsBefore = api.detailsReads,
              allocationsBefore = api.allocationReads,
              historiesBefore = api.histories.length;
          final clock = ActivityDataScope.read(
            tester.element(find.byType(MobileShell)),
          )!;
          expect(clock.revision, 0);

          late String saveKey;
          late Type flow;
          if (operation == 'create') {
            await tester.tap(find.byKey(const ValueKey('add-activity')));
            await tester.pumpAndSettle();
            await tester.tap(find.text('BUY').first);
            await tester.pumpAndSettle();
            await tester.tap(find.text('FEE').last);
            await tester.pumpAndSettle();
            Finder field(String label) => find.byWidgetPredicate(
              (w) => w is TextField && w.decoration?.labelText == label,
            );
            await tester.enterText(field('Description'), 'New fee');
            await tester.enterText(field('Amount'), '1');
            if (scenario == 'create true') {
              await tester.tap(
                find.byKey(const ValueKey('activity-update-cash-balance')),
              );
              await tester.pumpAndSettle();
            }
            await tester.ensureVisible(find.text('Review activity'));
            await tester.tap(find.text('Review activity'));
            await tester.pumpAndSettle();
            saveKey = 'activity-create-save';
            flow = ActivityCreateFlow;
          } else {
            await tester.tap(find.byType(ActivityCard));
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(
                ValueKey(
                  'activity-detail-${operation == 'update' ? 'edit' : 'delete'}',
                ),
              ),
            );
            await tester.pumpAndSettle();
            if (operation == 'update') {
              final quantity = find.byWidgetPredicate(
                (w) => w is TextField && w.decoration?.labelText == 'Quantity',
              );
              await tester.enterText(quantity, '3');
              await tester.ensureVisible(find.text('Review changes'));
              await tester.tap(find.text('Review changes'));
              await tester.pumpAndSettle();
              saveKey = 'activity-update-save';
              flow = ActivityUpdateFlow;
            } else {
              saveKey = 'activity-delete-confirm';
              flow = ActivityDeleteFlow;
            }
          }
          expect(find.byType(flow), findsOneWidget);
          final response = Completer<http.Response>();
          final requests = <http.Request>[];
          http.runWithClient(
            () {
              tester
                  .widget<FilledButton>(find.byKey(ValueKey(saveKey)))
                  .onPressed!();
            },
            () => MockClient((request) async {
              requests.add(request);
              final answer = await response.future;
              if (scenario == 'create true') api.data['balance'] = 77;
              if (operation == 'delete') {
                api.removed = true;
              }
              if (operation == 'update') {
                api.units = (jsonDecode(request.body)['quantity'] as num)
                    .toDouble();
              }
              if (operation == 'create') {
                api.extra.add(
                  PortfolioActivity(
                    id: 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
                    date: DateTime.utc(2026, 12, 4),
                    type: 'FEE',
                    name: 'New fee',
                    currency: 'EUR',
                    quantity: 1,
                    unitPrice: 0,
                    fee: 1,
                  ),
                );
              }
              return answer;
            }),
          );
          for (var i = 0; i < 5 && requests.isEmpty; i++) {
            await tester.pump();
          }
          expect(requests, hasLength(1));
          if (operation == 'create') {
            expect(
              jsonDecode(requests.single.body)['updateAccountBalance'],
              scenario == 'create true',
            );
          }
          final catalogBefore = api.catalogCalls;
          await sessionBack(tester, predictive: gesture);
          await tester.pump();
          expect(find.byType(flow), findsOneWidget);
          expect(api.activityReads, before);
          expect(clock.revision, 0);
          expect(api.detailsReads, detailsBefore);
          expect(api.allocationReads, allocationsBefore);
          expect(
            calls.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
          response.complete(
            uncertain
                ? http.Response(
                    '<html>Gateway timeout</html>',
                    504,
                    headers: {'content-type': 'text/html'},
                  )
                : http.Response(
                    jsonEncode({
                      'id': operation == 'create'
                          ? 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee'
                          : operationId,
                    }),
                    200,
                    headers: {'content-type': 'application/json'},
                  ),
          );
          await tester.pumpAndSettle();
          if (uncertain) {
            expect(
              find.text(
                'The result is uncertain. Check the activity list before trying again.',
              ),
              findsOneWidget,
            );
            expect(
              find.byKey(ValueKey('activity-$operation-done')),
              findsNothing,
            );
            expect(find.byKey(ValueKey(saveKey)), findsNothing);
            expect(clock.revision, 0);
          }
          await sessionBack(tester, predictive: gesture);
          await tester.pumpAndSettle();
          expect(
            api.activityReads,
            greaterThan(before),
            reason:
                'confirmed or uncertain result must reach the Feed after Back',
          );
          expect(find.byType(ActivityDetailPage), findsNothing);
          expect(find.byType(ActivityEditorPage), findsNothing);
          expect(requests, hasLength(1));
          expect(
            calls.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
          expect(clock.revision, 1);
          expect(api.activityReads, before + 1);
          expect(api.detailsReads, detailsBefore + (gesture ? 0 : 1));
          expect(api.allocationReads, allocationsBefore + (gesture ? 1 : 0));
          expect(api.histories.length, historiesBefore + 1);
          expect(api.histories.last, (api.data['id'], 'ytd'));
          expect(api.catalogCalls, catalogBefore + (gesture ? 1 : 0));
          expect(api.activityAccounts.last, api.data['id']);
          if (!gesture) {
            // Neither catalog page nor Allocations was visited: no eager load.
            expect(api.allocationReads, 0);
            await tester.tap(
              find.byKey(const ValueKey('destination-accounts')),
            );
            await tester.pumpAndSettle();
            expect(api.catalogCalls, catalogBefore + 1);
            await tester.tap(
              find.byKey(const ValueKey('destination-activity')),
            );
            await tester.pumpAndSettle();
            expect(api.activityReads, before + 1);
          }
          await tester.tap(find.byKey(const ValueKey('destination-accounts')));
          await tester.pumpAndSettle();
          if (scenario == 'create true') {
            expect(find.text('77.00 EUR'), findsOneWidget);
          }
          final catalogAfter = api.catalogCalls;
          await tester.tap(find.byTooltip('Select account'));
          await tester.pumpAndSettle();
          expect(
            api.catalogCalls,
            catalogAfter,
            reason: 'selector reuses catalog already reloaded by Accounts',
          );
          await tester.tap(find.text('Brokerage').last);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('destination-activity')));
          await tester.pumpAndSettle();
          expect(api.activityReads, before + 1);
          if (operation == 'delete') {
            expect(find.text('No transactions yet.'), findsOneWidget);
          }
          if (operation == 'update') {
            expect(find.text('Quantity: 3'), findsOneWidget);
          }
          if (operation == 'create') {
            expect(find.text('New fee'), findsOneWidget);
          }
        },
      );
    }
  }
  for (final uncertain in [false, true]) {
    testWidgets(
      'reconcile uncertain outcome but not cancelled review: $uncertain',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = ReadProbe();
        await tester.pumpWidget(authenticatedApp(SessionStoreFixture(), api));
        await tester.pumpAndSettle();
        await sessionSection(tester, 'portfolio');
        await tester.tap(find.byKey(const ValueKey('destination-activity')));
        await tester.pumpAndSettle();
        final clock = ActivityDataScope.read(
          tester.element(find.byType(MobileShell)),
        )!;
        final details = api.detailsReads, reads = api.activityReads;
        await tester.tap(find.byType(ActivityCard));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('activity-detail-delete')));
        await tester.pumpAndSettle();
        final requests = <http.Request>[];
        if (uncertain) {
          http.runWithClient(
            () => tester
                .widget<FilledButton>(
                  find.byKey(const ValueKey('activity-delete-confirm')),
                )
                .onPressed!(),
            () => MockClient((request) async {
              requests.add(request);
              return http.Response('{}', 503);
            }),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ActivityDeleteFlow), findsOneWidget);
        }
        await sessionBack(tester);
        await tester.pumpAndSettle();
        if (!uncertain) {
          await sessionBack(tester);
          await tester.pumpAndSettle();
        }
        expect(clock.revision, uncertain ? 1 : 0);
        expect(api.detailsReads, details + (uncertain ? 1 : 0));
        expect(api.activityReads, reads + (uncertain ? 1 : 0));
        expect(requests, hasLength(uncertain ? 1 : 0));
      },
    );
  }
  testWidgets('activity invalidation ignores a changing subscription hint', (
    tester,
  ) async {
    final api = ReadProbe();
    await tester.pumpWidget(authenticatedApp(SessionStoreFixture(), api));
    await tester.pumpAndSettle();
    final clock = ActivityDataScope.read(
      tester.element(find.byType(MobileShell)),
    )!;
    final before = api.detailsReads;
    final profiles = api.profileReads;
    api.alternateSubscriptionHint = true;
    api.units = 3;
    clock.confirmed(ActivityEditorResult.updated);
    await tester.pumpAndSettle();
    expect(clock.revision, 1);
    expect(api.detailsReads, before + 1);
    expect(api.profileReads, profiles + 2);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('activity invalidation recovers from two unstable reads', (
    tester,
  ) async {
    final api = ReadProbe();
    await tester.pumpWidget(authenticatedApp(SessionStoreFixture(), api));
    await tester.pumpAndSettle();
    final clock = ActivityDataScope.read(
      tester.element(find.byType(MobileShell)),
    )!;
    final before = api.detailsReads;
    api.profileCurrencies.addAll(['EUR', 'USD', 'EUR', 'USD']);
    api.units = 3;
    clock.confirmed(ActivityEditorResult.updated);
    await tester.pumpAndSettle();
    expect(clock.revision, 1);
    expect(api.detailsReads, before + 3);
    expect(api.profileCurrencies, isEmpty);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'session replacement discards pending invalidation reads and its notifier',
    (tester) async {
      final api = ReadProbe();
      final store = SessionStoreFixture();
      await tester.pumpWidget(authenticatedApp(store, api));
      await tester.pumpAndSettle();
      final old = tester.widget<MobileShell>(find.byType(MobileShell));
      final clock = ActivityDataScope.read(
        tester.element(find.byType(MobileShell)),
      )!;
      final response = Completer<PortfolioSnapshot>();
      api.delayedDetails = response;
      clock.confirmed(ActivityEditorResult.updated);
      await tester.pump();
      await tester.pump();
      expect(api.detailsReads, 2);
      await old.onSignOut();
      await tester.pumpAndSettle();
      api.delayedDetails = null;
      tester.widget<ConnectionPage>(find.byType(ConnectionPage)).onConnected!(
        'https://example.test',
        const ServerInfo(isGhostfolioNg: false),
      );
      await tester.pumpAndSettle();
      await tester
          .widget<LoginPage>(find.byType(LoginPage))
          .onAuthenticated('new-token', 'new-jwt');
      await tester.pumpAndSettle();
      final current = ActivityDataScope.read(
        tester.element(find.byType(MobileShell)),
      )!;
      expect(identical(current, clock), isFalse);
      expect(current.revision, 0);
      response.complete(
        const PortfolioSnapshot(
          holdings: [
            PortfolioHolding(
              symbol: 'OLD',
              name: 'Old session stale value',
              value: 999999,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Old session stale value'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
