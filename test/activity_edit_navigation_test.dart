import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_detail_page.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_management_service.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/activity_write_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const activityId = '11111111-2222-4333-8444-555555555555';
const otherId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';

const editable = EditableActivity(
  id: activityId,
  type: 'BUY',
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'VWCE.MI',
  dataSource: 'YAHOO',
  assetCurrency: 'EUR',
  quantity: 3,
  unitPrice: 99.123456,
  fee: 1.25,
);

class FakeReader extends PortfolioClient {
  int profileReads = 0;

  GhostfolioProfile currentProfile = const GhostfolioProfile(
    id: 'user',
    baseCurrency: 'EUR',
  );

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profileReads++;
    return currentProfile;
  }

  int detailCalls = 0;
  int catalogCalls = 0;
  String type = 'BUY';

  @override
  Future<PortfolioActivity> getActivityById({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) async {
    detailCalls++;
    return PortfolioActivity(
      id: activityId,
      type: type,
      date: DateTime.utc(2026, 11, 28),
      symbol: 'VWCE.MI',
      currency: 'EUR',
      quantity: 3,
      unitPrice: 99.123456,
      fee: 1.25,
    );
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogCalls++;
    return const PortfolioAccountsCatalog([]);
  }
}

class FakeManagement extends ActivityManagementService {
  FakeManagement();

  int loadCalls = 0;
  Completer<EditableActivity>? pending;
  EditableActivity result = editable;

  @override
  Future<EditableActivity> load({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) {
    loadCalls++;
    return pending?.future ?? Future.value(result);
  }
}

GhostfolioProfile profile({bool permitted = true}) => GhostfolioProfile(
  id: 'user',
  baseCurrency: 'EUR',
  isRestrictedView: false,
  permissions: permitted ? const ['updateActivity'] : const [],
  scopes: permitted ? const ['activity:update'] : const [],
);

Widget app({
  required FakeReader reader,
  required FakeManagement management,
  required ActivitySessionLease lease,
  bool permitted = true,
}) {
  reader.currentProfile = profile(permitted: permitted);

  return MaterialApp(
    localizationsDelegates: appLocalizationDelegates,

    home: ActivityDetailPage(
      activityId: activityId,
      serverUrl: 'https://example.test',
      jwt: 'test-token',
      baseCurrency: 'EUR',
      client: reader,
      activityService: management,
      sessionLease: lease,
      profile: reader.currentProfile,
    ),
  );
}

class GuardManagement extends FakeManagement {
  int updates = 0;
  int deletes = 0;
  @override
  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String activityId,
    required ActivityWriteRequest request,
    bool clearAccount = false,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) async {
    updates++;
    throw StateError('No mutation is expected in navigation guard tests');
  }

  @override
  Future<Map<String, dynamic>> delete({
    required String serverUrl,
    required String jwt,
    required String activityId,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) async {
    deletes++;
    throw StateError('No mutation is expected in navigation guard tests');
  }
}

EditableActivity activityOfType(String type) => EditableActivity(
  id: activityId,
  type: type,
  date: '2026-11-28',
  currency: 'EUR',
  symbol: 'TEST',
  dataSource: 'MANUAL',
  assetCurrency: 'EUR',
  quantity: 1,
  unitPrice: 10,
  fee: 0,
);
Widget guardApp(
  FakeReader reader,
  GuardManagement management, {
  required bool ng,
  bool edit = true,
  bool delete = false,
}) {
  reader.currentProfile = GhostfolioProfile(
    id: 'user',
    baseCurrency: 'EUR',
    isRestrictedView: false,
    permissions: [if (edit) 'updateActivity', if (delete) 'deleteActivity'],
    scopes: [if (edit) 'activity:update', if (delete) 'activity:delete'],
  );

  return MaterialApp(
    localizationsDelegates: appLocalizationDelegates,

    home: ActivityDetailPage(
      activityId: activityId,
      serverUrl: 'https://example.test',
      jwt: 'test-token',
      baseCurrency: 'EUR',
      client: reader,
      activityService: management,
      sessionLease: ActivitySessionLease(),
      isGhostfolioNg: ng,
      profile: reader.currentProfile,
    ),
  );
}

void expectNoMutations(GuardManagement service) {
  expect(service.updates, 0);
  expect(service.deletes, 0);
}

void main() {
  for (final ng in [false, true]) {
    for (final authorized in [false, true]) {
      testWidgets(
        'LIABILITY never exposes Edit with authorized=$authorized NG=$ng',
        (tester) async {
          final reader = FakeReader()..type = 'LIABILITY';
          final service = GuardManagement();
          await tester.pumpWidget(
            guardApp(reader, service, ng: ng, edit: authorized),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('activity-detail-edit')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('activity-detail-content')),
            findsOneWidget,
          );
          expect(find.text('LIABILITY'), findsNWidgets(2));
          expect(service.loadCalls, 0);
          expectNoMutations(service);
          expect(tester.takeException(), isNull);
        },
      );
    }
    testWidgets('unknown future type hides Edit safely NG=$ng', (tester) async {
      final reader = FakeReader()..type = 'FUTURE_ACTIVITY';
      final service = GuardManagement();
      await tester.pumpWidget(guardApp(reader, service, ng: ng));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-detail-content')),
        findsOneWidget,
      );
      expect(reader.detailCalls, 1);
      expect(reader.profileReads, 2);
      expect(find.byKey(const ValueKey('activity-detail-edit')), findsNothing);
      expect(service.loadCalls, 0);
      expectNoMutations(service);
      expect(tester.takeException(), isNull);
    });
    testWidgets('supported authorized type navigates to editor NG=$ng', (
      tester,
    ) async {
      final service = GuardManagement();
      await tester.pumpWidget(guardApp(FakeReader(), service, ng: ng));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('activity-detail-edit')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('activity-detail-edit')));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityEditorPage), findsOneWidget);
      expect(find.text('Edit activity'), findsOneWidget);
      expect(service.loadCalls, 1);
      expectNoMutations(service);
      expect(tester.takeException(), isNull);
    });
    for (final type in ['LIABILITY', 'FUTURE_ACTIVITY']) {
      testWidgets(
        'fresh GET changing BUY to $type prevents navigation NG=$ng',
        (tester) async {
          final service = GuardManagement()
            ..pending = Completer<EditableActivity>();
          await tester.pumpWidget(guardApp(FakeReader(), service, ng: ng));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('activity-detail-edit')));
          await tester.pump();
          service.pending!.complete(activityOfType(type));
          await tester.pumpAndSettle();
          expect(find.byType(ActivityEditorPage), findsNothing);
          expect(
            find.byKey(const ValueKey('activity-detail-content')),
            findsOneWidget,
          );
          expect(
            find.text('Editing is not supported for this activity type.'),
            findsOneWidget,
          );
          expect(service.loadCalls, 1);
          expectNoMutations(service);
          expect(tester.takeException(), isNull);
        },
      );
      testWidgets(
        'direct editor rejects $type safely without catalog or writes NG=$ng',
        (tester) async {
          final reader = FakeReader();
          final service = GuardManagement();
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: appLocalizationDelegates,

              home: ActivityEditorPage(
                serverUrl: 'https://example.test',
                jwt: 'test-token',
                client: reader,
                activityService: service,
                sessionLease: ActivitySessionLease(),
                initialActivity: activityOfType(type),
                isGhostfolioNg: ng,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text('Editing is not supported for this activity type.'),
            findsOneWidget,
          );
          expect(find.byType(TextFormField), findsNothing);
          expect(reader.catalogCalls, 0);
          expectNoMutations(service);
          expect(tester.takeException(), isNull);
        },
      );
    }
    for (final (edit, delete) in [(true, false), (false, true)]) {
      testWidgets(
        'LIABILITY DELETE availability is independent of Edit=$edit DELETE=$delete NG=$ng',
        (tester) async {
          final service = GuardManagement();
          await tester.pumpWidget(
            guardApp(
              FakeReader()..type = 'LIABILITY',
              service,
              ng: ng,
              edit: edit,
              delete: delete,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('activity-detail-edit')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('activity-detail-content')),
            findsOneWidget,
          );
          final button = find.byKey(const ValueKey('activity-detail-delete'));
          expect(button, delete ? findsOneWidget : findsNothing);
          if (delete) {
            await tester.tap(button);
            await tester.pumpAndSettle();
            expect(find.text('Delete activity'), findsOneWidget);
            expect(find.text('LIABILITY'), findsOneWidget);
            await tester.tap(
              find.byKey(const ValueKey('activity-delete-back')),
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('activity-detail-content')),
              findsOneWidget,
            );
          }
          expect(service.loadCalls, 0);
          expectNoMutations(service);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('no UPDATE permission hides Edit', (tester) async {
    final reader = FakeReader();
    final management = FakeManagement();

    await tester.pumpWidget(
      app(
        reader: reader,
        management: management,
        lease: ActivitySessionLease(),
        permitted: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-detail-content')),
      findsOneWidget,
    );
    expect(reader.detailCalls, 1);
    expect(reader.profileReads, 2);
    expect(find.byKey(const ValueKey('activity-detail-edit')), findsNothing);
    expect(management.loadCalls, 0);
  });

  testWidgets('authorized Edit loads and opens prefilled editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final reader = FakeReader();
    final management = FakeManagement();

    await tester.pumpWidget(
      app(
        reader: reader,
        management: management,
        lease: ActivitySessionLease(),
      ),
    );
    await tester.pumpAndSettle();

    expect(reader.profileReads, 2);
    expect(reader.detailCalls, 1);

    await tester.tap(find.byKey(const ValueKey('activity-detail-edit')));
    await tester.pumpAndSettle();

    expect(reader.profileReads, 3);
    expect(reader.detailCalls, 1);
    expect(management.loadCalls, 1);
    expect(find.byType(ActivityEditorPage), findsOneWidget);
    expect(find.text('Edit activity'), findsOneWidget);

    final review = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review changes'),
    );
    expect(review.onPressed, isNotNull);
    expect(find.text('Save changes'), findsNothing);
  });

  testWidgets('pending GET blocks duplicate Edit requests', (tester) async {
    final reader = FakeReader();
    final management = FakeManagement()
      ..pending = Completer<EditableActivity>();

    await tester.pumpWidget(
      app(
        reader: reader,
        management: management,
        lease: ActivitySessionLease(),
      ),
    );
    await tester.pumpAndSettle();

    final edit = find.byKey(const ValueKey('activity-detail-edit'));

    await tester.tap(edit);
    await tester.pump();

    expect(management.loadCalls, 1);
    expect(tester.widget<IconButton>(edit).onPressed, isNull);

    management.pending!.complete(editable);
    await tester.pumpAndSettle();

    expect(management.loadCalls, 1);
    expect(find.byType(ActivityEditorPage), findsOneWidget);
  });

  testWidgets('expired session during GET prevents navigation', (tester) async {
    final reader = FakeReader();
    final management = FakeManagement()
      ..pending = Completer<EditableActivity>();
    final lease = ActivitySessionLease();

    await tester.pumpWidget(
      app(reader: reader, management: management, lease: lease),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-detail-edit')));
    await tester.pump();

    lease.invalidate();
    management.pending!.complete(editable);
    await tester.pumpAndSettle();

    expect(management.loadCalls, 1);
    expect(find.byType(ActivityEditorPage), findsNothing);
  });

  testWidgets('mismatched activity identity prevents navigation', (
    tester,
  ) async {
    final reader = FakeReader();
    final management = FakeManagement()
      ..result = const EditableActivity(
        id: otherId,
        type: 'BUY',
        date: '2026-11-28',
        currency: 'EUR',
        symbol: 'VWCE.MI',
        dataSource: 'YAHOO',
        quantity: 3,
        unitPrice: 99,
        fee: 0,
      );

    await tester.pumpWidget(
      app(
        reader: reader,
        management: management,
        lease: ActivitySessionLease(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('activity-detail-edit')));
    await tester.pumpAndSettle();

    expect(management.loadCalls, 1);
    expect(find.byType(ActivityEditorPage), findsNothing);
    expect(
      find.byKey(const ValueKey('activity-detail-edit-error')),
      findsOneWidget,
    );
  });
}
