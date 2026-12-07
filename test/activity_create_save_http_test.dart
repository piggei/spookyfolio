import 'package:spookyfolio/app_localization_delegates.dart';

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

const _account = '11111111-2222-3333-4444-555555555555';

const _request = ActivityWriteRequest(
  type: 'BUY',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'VWCE.MI',
  dataSource: 'YAHOO',
  quantity: '2',
  unitPrice: '100.25',
  fee: '1.50',
  tax: '0.75',
  accountId: _account,
  updateAccountBalance: true,
);

void main() {
  testWidgets('Save sends exactly one validated HTTP CREATE', (tester) async {
    final lease = ActivitySessionLease();
    final postStarted = Completer<void>();
    final postResponse = Completer<http.Response>();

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

        postStarted.complete();
        return postResponse.future;
      }),
    );

    final service = ActivityManagementService(reader: reader, writer: writer);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityCreateFlow(
          request: _request,
          sessionLease: lease,
          serverUrl: 'https://ng.example',
          jwt: 'test-jwt',
          capabilities: ActivityBackendCapabilities.ghostfolioNg,
          service: service,
        ),
      ),
    );

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('activity-create-save')),
      200,
    );
    await tester.pumpAndSettle();
    // Building or scrolling the review must never authorize or write.
    expect(profileReads, 0);
    expect(writes, 0);
    expect(find.text('Activity validated. Ready to save.'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-create-save')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-create-save')));

    // Wait until the simulated transport has received the POST.
    await postStarted.future;
    await tester.pump();

    expect(profileReads, 1);
    expect(writes, 1);
    expect(payloads, [_request.toCreateJson()]);
    expect(find.text('Saving activity. Please wait.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);

    postResponse.complete(
      http.Response(
        jsonEncode({'id': 'created'}),
        201,
        headers: {'content-type': 'application/json'},
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(profileReads, 1);
    expect(writes, 1);
    expect(tester.takeException(), isNull);
  });
}
