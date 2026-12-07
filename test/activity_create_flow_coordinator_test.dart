import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_models.dart';

const _request = ActivityWriteRequest(
  type: 'FEE',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'Stamp duty',
  dataSource: 'MANUAL',
  quantity: '0',
  unitPrice: '0',
  fee: '2.50',
);

Widget _app({
  required ActivitySessionLease? lease,
  required ActivityManagementService service,
  ActivityWriteRequest request = _request,
  String serverUrl = 'https://ng.example',
  String jwt = 'test-jwt',
  ActivityBackendCapabilities capabilities =
      ActivityBackendCapabilities.ghostfolioNg,
  ActivityCreateCoordinator? coordinator,
}) => MaterialApp(
  localizationsDelegates: appLocalizationDelegates,

  home: ActivityCreateFlow(
    request: request,
    sessionLease: lease,
    serverUrl: serverUrl,
    jwt: jwt,
    capabilities: capabilities,
    service: service,
    coordinator: coordinator,
  ),
);

void main() {
  testWidgets('valid context creates an idle coordinator', (tester) async {
    final lease = ActivitySessionLease();

    await tester.pumpWidget(
      _app(lease: lease, service: ActivityManagementService()),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(state.effectiveCoordinator, isNotNull);
    expect(state.effectiveCoordinator!.status, ActivityCreateStatus.idle);
    expect(find.text('Activity validated. Ready to save.'), findsOneWidget);
  });

  testWidgets('normal rebuild preserves coordinator identity', (tester) async {
    final lease = ActivitySessionLease();
    final service = ActivityManagementService();

    await tester.pumpWidget(_app(lease: lease, service: service));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final original = state.effectiveCoordinator;

    await tester.pumpWidget(_app(lease: lease, service: service));

    expect(identical(state.effectiveCoordinator, original), isTrue);
  });

  testWidgets('lease replacement creates a distinct coordinator', (
    tester,
  ) async {
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();
    final service = ActivityManagementService();

    await tester.pumpWidget(_app(lease: oldLease, service: service));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final original = state.effectiveCoordinator;

    oldLease.invalidate();

    await tester.pumpWidget(_app(lease: newLease, service: service));

    expect(state.effectiveCoordinator, isNotNull);
    expect(identical(state.effectiveCoordinator, original), isFalse);
    expect(oldLease.isValid, isFalse);
    expect(newLease.isValid, isTrue);
  });

  testWidgets('request replacement creates a distinct coordinator', (
    tester,
  ) async {
    final lease = ActivitySessionLease();
    final service = ActivityManagementService();

    await tester.pumpWidget(_app(lease: lease, service: service));

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    final original = state.effectiveCoordinator;

    const revised = ActivityWriteRequest(
      type: 'FEE',
      date: '2026-11-28',
      currency: 'EUR',
      symbol: 'Stamp duty',
      dataSource: 'MANUAL',
      quantity: '0',
      unitPrice: '0',
      fee: '3.75',
    );

    await tester.pumpWidget(
      _app(lease: lease, service: service, request: revised),
    );

    expect(identical(state.effectiveCoordinator, original), isFalse);
  });

  testWidgets('missing lease cannot create coordinator', (tester) async {
    await tester.pumpWidget(
      _app(lease: null, service: ActivityManagementService()),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(state.effectiveCoordinator, isNull);
    expect(find.text('Save activity'), findsNothing);
  });

  testWidgets('injected coordinator takes precedence', (tester) async {
    final injected = ActivityCreateCoordinator(() async => {'id': 'created'});

    await tester.pumpWidget(
      _app(
        lease: ActivitySessionLease(),
        service: ActivityManagementService(),
        coordinator: injected,
      ),
    );

    final state = tester.state<ActivityCreateFlowState>(
      find.byType(ActivityCreateFlow),
    );

    expect(identical(state.effectiveCoordinator, injected), isTrue);
  });
}
