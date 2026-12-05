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
  for (final operation in ['create', 'update', 'delete']) {
    for (final gesture in [false, true]) {
      testWidgets(
        'real SessionGate $operation pending Back and confirmed result refresh gesture=$gesture',
        (tester) async {
          tester.view.physicalSize = const Size(800, 1600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final api = SessionPortfolio();
          await tester.pumpWidget(authenticatedApp(SessionStoreFixture(), api));
          await tester.pumpAndSettle();
          await sessionSection(tester, 'portfolio');
          await tester.tap(find.byKey(const ValueKey('destination-activity')));
          await tester.pumpAndSettle();
          final before = api.activityReads;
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
          await sessionBack(tester, predictive: gesture);
          await tester.pump();
          expect(find.byType(flow), findsOneWidget);
          expect(api.activityReads, before);
          expect(
            calls.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
          response.complete(
            http.Response(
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
          await sessionBack(tester, predictive: gesture);
          await tester.pumpAndSettle();
          expect(
            api.activityReads,
            greaterThan(before),
            reason:
                'confirmed result must reach the real Feed after Android Back',
          );
          expect(find.byType(ActivityDetailPage), findsNothing);
          expect(find.byType(ActivityEditorPage), findsNothing);
          expect(requests, hasLength(1));
          expect(
            calls.where((c) => c.method == 'SystemNavigator.pop'),
            isEmpty,
          );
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
}
