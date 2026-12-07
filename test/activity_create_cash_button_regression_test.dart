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

http.Response _profile() => http.Response(
  jsonEncode({
    'id': 'user',
    'settings': <String, dynamic>{},
    'permissions': ['createActivity'],
    'scopes': ['activity:create'],
  }),
  200,
  headers: {'content-type': 'application/json'},
);

http.Response _challenge() => http.Response(
  jsonEncode({
    'message': 'Cash confirmation required',
    'code': 'CASH_CONFIRMATION_REQUIRED',
    'accountId': _account,
    'revision': 7,
    'negativeBalanceDate': '2026-11-28',
  }),
  409,
  headers: {'content-type': 'application/json'},
);

class _Harness {
  _Harness({required this.onWrite});

  final Future<http.Response> Function(int call) onWrite;

  int profileReads = 0;
  int writes = 0;

  late final reader = PortfolioClient(
    clientFactory: () => MockClient((request) async {
      profileReads++;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/user');
      return _profile();
    }),
  );

  late final writer = ActivityWriteClient(
    clientFactory: () => MockClient((request) async {
      writes++;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/activities');
      return onWrite(writes);
    }),
  );

  late final service = ActivityManagementService(
    reader: reader,
    writer: writer,
  );
}

Widget _app(_Harness harness, ActivitySessionLease lease) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: ActivityCreateFlow(
    request: _request,
    sessionLease: lease,
    serverUrl: 'https://ng.example',
    jwt: 'test-jwt',
    capabilities: ActivityBackendCapabilities.ghostfolioNg,
    service: harness.service,
  ),
);

Future<void> _reachCashChallenge(WidgetTester tester) async {
  await revealReviewControl(
    tester,
    find.byKey(const ValueKey('activity-create-save')),
  );
  await tester.tap(find.byKey(const ValueKey('activity-create-save')));
  await tester.pumpAndSettle();

  expect(find.text('Cash balance confirmation required.'), findsOneWidget);
  await revealReviewControl(
    tester,
    find.byKey(const ValueKey('activity-create-confirm-cash')),
  );
  expect(
    find.byKey(const ValueKey('activity-create-confirm-cash')),
    findsOneWidget,
  );
}

void main() {
  testWidgets('second Cash conflict ends without third POST', (tester) async {
    final harness = _Harness(onWrite: (_) async => _challenge());

    await tester.pumpWidget(_app(harness, ActivitySessionLease()));

    await _reachCashChallenge(tester);

    expect(harness.writes, 1);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.tap(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.pumpAndSettle();

    expect(harness.writes, 2);
    expect(harness.profileReads, 2);
    expect(find.text('Activity could not be created.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uncertain Cash confirmation cannot be retried', (tester) async {
    final harness = _Harness(
      onWrite: (call) async {
        if (call == 1) return _challenge();

        throw const ActivityWriteOutcomeUnknownException(
          'Connection interrupted',
        );
      },
    );

    await tester.pumpWidget(_app(harness, ActivitySessionLease()));

    await _reachCashChallenge(tester);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.tap(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.pumpAndSettle();

    expect(harness.writes, 2);
    expect(harness.profileReads, 2);
    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late Cash response after logout cannot restore old UI', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    final pending = Completer<http.Response>();
    final secondPostStarted = Completer<void>();

    final harness = _Harness(
      onWrite: (call) {
        if (call == 1) return Future.value(_challenge());

        secondPostStarted.complete();
        return pending.future;
      },
    );

    await tester.pumpWidget(_app(harness, lease));

    await _reachCashChallenge(tester);

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );
    await tester.tap(
      find.byKey(const ValueKey('activity-create-confirm-cash')),
    );

    await secondPostStarted.future;
    await tester.pump();

    expect(harness.writes, 2);

    lease.invalidate();

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: appLocalizationDelegates,
        home: Scaffold(body: Text('Connection screen')),
      ),
    );

    pending.complete(
      http.Response(
        jsonEncode({'id': 'created'}),
        201,
        headers: {'content-type': 'application/json'},
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Connection screen'), findsOneWidget);
    expect(find.byType(ActivityCreateFlow), findsNothing);
    expect(find.text('Activity created successfully.'), findsNothing);
    expect(harness.writes, 2);
    expect(tester.takeException(), isNull);
  });
}
