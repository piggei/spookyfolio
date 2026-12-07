import 'package:spookyfolio/app_localization_delegates.dart';

import 'support/ui_layout_checks.dart' show revealReviewControl;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const account = '11111111-2222-3333-4444-555555555555';

const activity = ActivityWriteRequest(
  type: 'BUY',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'VWCE.MI',
  dataSource: 'YAHOO',
  quantity: '2',
  unitPrice: '100.25',
  fee: '1.50',
  tax: '0.75',
  accountId: account,
  updateAccountBalance: true,
);

void main() {
  testWidgets('Cash confirmation requires a second explicit tap', (
    tester,
  ) async {
    final confirmationStarted = Completer<void>();
    final confirmationResponse = Completer<http.Response>();

    var profileReads = 0;
    var writes = 0;
    final payloads = <Map<String, dynamic>>[];

    final reader = PortfolioClient(
      clientFactory: () => MockClient((request) async {
        profileReads++;

        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/user');
        expect(request.headers['authorization'], 'Bearer test-jwt');

        return http.Response(
          jsonEncode({
            'id': 'user',
            'settings': <String, dynamic>{},
            'permissions': ['createActivity'],
            'scopes': ['activity:create'],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        writes++;

        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/activities');
        expect(request.headers['authorization'], 'Bearer test-jwt');
        expect(request.followRedirects, isFalse);

        payloads.add(
          Map<String, dynamic>.from(jsonDecode(request.body) as Map),
        );

        if (writes == 1) {
          return http.Response(
            jsonEncode({
              'message': 'Cash confirmation required',
              'code': 'CASH_CONFIRMATION_REQUIRED',
              'accountId': account,
              'revision': 7,
              'negativeBalanceDate': '2026-11-28',
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }

        if (writes == 2) {
          confirmationStarted.complete();
          return confirmationResponse.future;
        }

        throw StateError('Unexpected third POST');
      }),
    );

    final service = ActivityManagementService(reader: reader, writer: writer);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateFlow(
          request: activity,
          sessionLease: ActivitySessionLease(),
          serverUrl: 'https://ng.example',
          jwt: 'test-jwt',
          capabilities: ActivityBackendCapabilities.ghostfolioNg,
          service: service,
        ),
      ),
    );

    expect(writes, 0);
    expect(profileReads, 0);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    expect(find.byKey(const ValueKey('activity-create-save')), findsOneWidget);

    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsNothing,
    );

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    // A 409 challenge must not trigger the second POST automatically.
    expect(writes, 1);
    expect(profileReads, 1);

    expect(find.text('Cash balance confirmation required.'), findsOneWidget);
    expect(find.text('Account: $account'), findsOneWidget);
    expect(find.text('Cash revision: 7'), findsOneWidget);
    expect(find.text('Negative balance date: 11/28/2026'), findsOneWidget);

    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsOneWidget,
    );

    // Explicit user confirmation starts the second POST.
    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.tap(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );

    await confirmationStarted.future;
    await tester.pump();

    expect(writes, 2);
    expect(profileReads, 2);
    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsNothing,
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    final originalPayload = Map<String, dynamic>.of(payloads.first);
    final confirmedPayload = Map<String, dynamic>.of(payloads.last);

    expect(originalPayload, activity.toCreateJson());
    expect(originalPayload.containsKey('confirmNegativeBalance'), isFalse);
    expect(originalPayload.containsKey('cashRevisions'), isFalse);

    expect(confirmedPayload.remove('confirmNegativeBalance'), true);
    expect(confirmedPayload.remove('cashRevisions'), {account: 7});
    expect(confirmedPayload, originalPayload);

    confirmationResponse.complete(
      http.Response(
        jsonEncode({'id': 'created'}),
        201,
        headers: {'content-type': 'application/json'},
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsNothing,
    );

    expect(writes, 2);
    expect(profileReads, 2);
    expect(tester.takeException(), isNull);
  });
}
