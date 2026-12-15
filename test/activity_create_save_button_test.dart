import 'package:spookyfolio/app_localization_delegates.dart';

import 'support/ui_layout_checks.dart' show revealReviewControl;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_client.dart';
import 'package:spookyfolio/activity_write_models.dart';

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

class _FakeService extends ActivityManagementService {
  int calls = 0;
  final requests = <ActivityWriteRequest>[];

  Future<Map<String, dynamic>> Function()? response;

  @override
  Future<Map<String, dynamic>> create({
    required String serverUrl,
    required String jwt,
    required ActivityWriteRequest request,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
    ActivityBackendCapabilities capabilities =
        ActivityBackendCapabilities.standard,
  }) async {
    calls++;
    requests.add(request);

    expect(serverUrl, 'https://ng.example');
    expect(jwt, 'test-jwt');
    expect(capabilities.contract, ActivityBackendContract.ghostfolioNg);
    expect(isSessionValid, isNotNull);
    expect(isSessionValid!(), isTrue);
    expect(confirmation, isNull);

    return await (response?.call() ?? Future.value({'id': 'created'}));
  }
}

Widget _app({
  required ActivitySessionLease? lease,
  required _FakeService service,
  bool completeContext = true,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: ActivityCreateFlow(
    request: _request,
    sessionLease: lease,
    serverUrl: completeContext ? 'https://ng.example' : null,
    jwt: completeContext ? 'test-jwt' : null,
    capabilities: completeContext
        ? ActivityBackendCapabilities.ghostfolioNg
        : null,
    service: service,
  ),
);

Future<void> _mount(WidgetTester tester, Widget widget) async {
  await tester.pumpWidget(widget);
  final flow = (widget as MaterialApp).home! as ActivityCreateFlow;
  final target = flow.sessionLease?.isValid != true
      ? find.byKey(const ValueKey('activity-create-session-expired'))
      : flow.serverUrl == null
      ? find.text('Back to editor')
      : find.byKey(const ValueKey('activity-create-save'));
  await revealReviewControl(tester, target);

  if (flow.sessionLease?.isValid == true && flow.serverUrl != null) {
    expect(find.byKey(const ValueKey('activity-create-status')), findsNothing);
  }
}

void main() {
  testWidgets(
    'Save is visible after scrolling and does not execute automatically',
    (tester) async {
      final service = _FakeService();

      await _mount(
        tester,
        _app(lease: ActivitySessionLease(), service: service),
      );

      await revealReviewControl(
        tester,
        find.byKey(const ValueKey('activity-create-save')),
      );
      expect(
        find.byKey(const ValueKey('activity-create-save')),
        findsOneWidget,
      );
      expect(service.calls, 0);
      expect(
        find.byKey(const ValueKey('activity-review-read-only')),
        findsNothing,
      );
    },
  );

  testWidgets('Save starts one operation and blocks repeated taps', (
    tester,
  ) async {
    final service = _FakeService();
    final pending = Completer<Map<String, dynamic>>();
    service.response = () => pending.future;

    await _mount(tester, _app(lease: ActivitySessionLease(), service: service));

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pump();

    expect(service.calls, 1);
    expect(find.text('Saving activity. Please wait.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);

    pending.complete({'id': 'created'});
    await tester.pumpAndSettle();

    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(service.calls, 1);
    expect(identical(service.requests.single, _request), isTrue);
  });

  testWidgets('definitive failure never reopens Save', (tester) async {
    final service = _FakeService();
    service.response = () async {
      throw const ActivityWriteException('Forbidden', statusCode: 403);
    };

    await _mount(tester, _app(lease: ActivitySessionLease(), service: service));

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    expect(find.text('Activity could not be created.'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(service.calls, 1);
  });

  testWidgets('unknown outcome prevents another Save', (tester) async {
    final service = _FakeService();
    service.response = () async {
      throw const ActivityWriteOutcomeUnknownException('Timeout');
    };

    await _mount(tester, _app(lease: ActivitySessionLease(), service: service));

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(service.calls, 1);
  });

  testWidgets('missing write context never exposes Save', (tester) async {
    final service = _FakeService();

    await _mount(
      tester,
      _app(
        lease: ActivitySessionLease(),
        service: service,
        completeContext: false,
      ),
    );

    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);

    expect(service.calls, 0);
  });

  testWidgets('expired lease never exposes Save', (tester) async {
    final lease = ActivitySessionLease()..invalidate();
    final service = _FakeService();

    await _mount(tester, _app(lease: lease, service: service));

    expect(find.byKey(const ValueKey('activity-create-save')), findsNothing);
    expect(
      find.byKey(const ValueKey('activity-create-session-expired')),
      findsOneWidget,
    );
    expect(service.calls, 0);
  });
}
