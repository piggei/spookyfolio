import 'package:spookyfolio/app_localization_delegates.dart';

import 'support/ui_layout_checks.dart' show revealReviewControl;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/asset_lookup_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const _account = '11111111-2222-3333-4444-555555555555';

const _profile = GhostfolioProfile(
  id: 'user',
  baseCurrency: 'EUR',
  isRestrictedView: false,
  permissions: ['createActivity'],
  scopes: ['activity:create'],
);

class _CashClient extends PortfolioClient {
  int reads = 0;
  int authorizations = 0;
  bool created = false;

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    authorizations++;
    return _profile;
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([
    PortfolioAccount(id: _account, name: 'Cash', currency: 'EUR'),
  ]);

  @override
  Future<AssetLookupResults> lookupAssets({
    required String serverUrl,
    required String jwt,
    required String query,
  }) async => const AssetLookupResults([
    AssetLookupItem(
      symbol: 'VWCE.MI',
      name: 'Portfolio ETF',
      currency: 'EUR',
      dataSource: 'YAHOO',
    ),
  ]);

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    reads++;

    if (!created) {
      return const ActivityBatch(activities: [], count: 0);
    }

    return ActivityBatch(
      activities: [
        PortfolioActivity.fromJson({
          'id': 'created-activity',
          'date': '2026-11-29',
          'type': 'BUY',
          'currency': 'EUR',
          'quantity': 2,
          'unitPrice': 100.25,
          'fee': 1.50,
          'value': 200.50,
          'assetProfile': {'name': 'Portfolio ETF', 'symbol': 'VWCE.MI'},
        }),
      ],
      count: 1,
    );
  }
}

void main() {
  testWidgets('Cash NG confirmation refreshes Feed only after second POST', (
    tester,
  ) async {
    final client = _CashClient();
    final lease = ActivitySessionLease();
    final payloads = <Map<String, dynamic>>[];

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/activities');

        final payload = Map<String, dynamic>.from(
          jsonDecode(request.body) as Map,
        );
        payloads.add(payload);

        if (payloads.length == 1) {
          expect(payload['type'], 'BUY');
          expect(payload['symbol'], 'VWCE.MI');
          expect(payload['accountId'], _account);
          expect(payload.containsKey('confirmNegativeBalance'), isFalse);
          expect(payload.containsKey('cashRevisions'), isFalse);

          return http.Response(
            jsonEncode({
              'message': 'Cash confirmation required',
              'code': 'CASH_CONFIRMATION_REQUIRED',
              'accountId': _account,
              'revision': 7,
              'negativeBalanceDate': '2026-11-29',
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }

        if (payloads.length == 2) {
          expect(payload['confirmNegativeBalance'], true);
          expect(payload['cashRevisions'], {_account: 7});

          client.created = true;

          return http.Response(
            jsonEncode({'id': 'created-activity'}),
            201,
            headers: {'content-type': 'application/json'},
          );
        }

        throw StateError('Unexpected third POST');
      }),
    );

    final service = ActivityManagementService(reader: client, writer: writer);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test-jwt',
          active: true,
          client: client,
          activityService: service,
          sessionLease: lease,
          isGhostfolioNg: true,
          profile: _profile,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(client.reads, 1);
    expect(client.authorizations, 0);
    expect(payloads, isEmpty);

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityEditorPage), findsOneWidget);
    expect(client.authorizations, 1);
    expect(client.reads, 1);
    expect(payloads, isEmpty);

    await tester.tap(find.byKey(const ValueKey('activity-account-null')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash · EUR').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select instrument'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'VWCE');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Portfolio ETF'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Quantity'), '2');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Unit price'),
      '100.25',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Fee'), '1.50');

    await tester.scrollUntilVisible(
      find.text('Review activity'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ActivityEditorPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.tap(find.text('Review activity'));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityCreateFlow), findsOneWidget);
    expect(payloads, isEmpty);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    expect(payloads, hasLength(1));
    expect(client.authorizations, 2);
    expect(client.reads, 1);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsOneWidget,
    );

    // A 409 must never trigger confirmation automatically.
    await tester.pump(const Duration(milliseconds: 500));
    expect(payloads, hasLength(1));

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.tap(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.pumpAndSettle();

    expect(payloads, hasLength(2));
    expect(client.authorizations, 3);
    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(client.reads, 1);

    final originalPayload = Map<String, dynamic>.of(payloads.first);
    final confirmedPayload = Map<String, dynamic>.of(payloads.last);

    expect(confirmedPayload.remove('confirmNegativeBalance'), true);
    expect(confirmedPayload.remove('cashRevisions'), {_account: 7});
    expect(confirmedPayload, originalPayload);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-done')),
    );
    expect(find.byKey(const ValueKey('activity-create-done')), findsOneWidget);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-done')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-done')));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityCreateFlow), findsNothing);
    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(client.reads, 2);
    expect(client.authorizations, 3);
    expect(find.text('Activity (1)'), findsOneWidget);
    expect(payloads, hasLength(2));
    expect(tester.takeException(), isNull);
  });
}
