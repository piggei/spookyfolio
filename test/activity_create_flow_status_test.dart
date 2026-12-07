import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';
import 'package:spookyfolio/activity_create_flow.dart';
import 'package:spookyfolio/activity_write_client.dart';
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

Future<void> mount(
  WidgetTester tester,
  ActivityCreateCoordinator coordinator,
) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationDelegates,

      home: ActivityCreateFlow(request: _request, coordinator: coordinator),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('idle status is displayed without Save', (tester) async {
    var calls = 0;
    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      return {'id': 'created'};
    });

    await mount(tester, coordinator);

    expect(
      find.text('Activity validated. Saving is not enabled yet.'),
      findsOneWidget,
    );
    expect(find.text('Save activity'), findsNothing);
    expect(calls, 0);
  });

  testWidgets('submitting status displays progress', (tester) async {
    var calls = 0;
    final pending = Completer<Map<String, dynamic>>();

    final coordinator = ActivityCreateCoordinator(() {
      calls++;
      return pending.future;
    });

    final operation = coordinator.submit();

    await mount(tester, coordinator);

    expect(find.text('Saving activity. Please wait.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(calls, 1);

    pending.complete({'id': 'created'});
    await operation;
  });

  testWidgets('completed status is displayed', (tester) async {
    final coordinator = ActivityCreateCoordinator(
      () async => {'id': 'created'},
    );

    await coordinator.submit();
    await mount(tester, coordinator);

    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(find.text('Save activity'), findsNothing);
  });

  testWidgets('failed status is displayed', (tester) async {
    final coordinator = ActivityCreateCoordinator(() async {
      throw const ActivityWriteException('Forbidden', statusCode: 403);
    });

    await coordinator.submit();
    await mount(tester, coordinator);

    expect(find.text('Activity could not be created.'), findsOneWidget);
  });

  testWidgets('unknown outcome warns against retry', (tester) async {
    final coordinator = ActivityCreateCoordinator(() async {
      throw const ActivityWriteOutcomeUnknownException('Timeout');
    });

    await coordinator.submit();
    await mount(tester, coordinator);

    expect(
      find.text(
        'The result is uncertain. Check the activity list before trying again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Save activity'), findsNothing);
  });
}
