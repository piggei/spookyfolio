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
import 'package:spookyfolio/portfolio_client.dart';

const _profile = GhostfolioProfile(
  id: 'user',
  baseCurrency: 'EUR',
  isRestrictedView: false,
  permissions: ['createActivity'],
  scopes: ['activity:create'],
);

class _SessionClient extends PortfolioClient {
  final reads = <String>[];

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([]);

  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => _profile;

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    reads.add(jwt);
    return const ActivityBatch(activities: [], count: 0);
  }
}

class _SessionHarness extends StatefulWidget {
  const _SessionHarness({
    super.key,
    required this.client,
    required this.service,
    required this.initialLease,
  });

  final _SessionClient client;
  final ActivityManagementService service;
  final ActivitySessionLease initialLease;

  @override
  State<_SessionHarness> createState() => _SessionHarnessState();
}

class _SessionHarnessState extends State<_SessionHarness> {
  late ActivitySessionLease lease = widget.initialLease;
  String jwt = 'session-a';

  void replace(ActivitySessionLease replacement) {
    setState(() {
      lease = replacement;
      jwt = 'session-b';
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    localizationsDelegates: appLocalizationDelegates,

    home: ActivityFeed(
      key: const ValueKey('persistent-feed'),
      serverUrl: 'https://ghostfol.io',
      jwt: jwt,
      active: true,
      client: widget.client,
      activityService: widget.service,
      sessionLease: lease,
      profile: _profile,
    ),
  );
}

void main() {
  testWidgets('old CREATE result cannot refresh replacement session', (
    tester,
  ) async {
    final client = _SessionClient();
    final oldLease = ActivitySessionLease();
    final newLease = ActivitySessionLease();
    final harnessKey = GlobalKey<_SessionHarnessState>();

    var writes = 0;

    final writer = ActivityWriteClient(
      clientFactory: () => MockClient((request) async {
        writes++;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/activities');

        return http.Response(
          jsonEncode({'id': 'created'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final service = ActivityManagementService(reader: client, writer: writer);

    await tester.pumpWidget(
      _SessionHarness(
        key: harnessKey,
        client: client,
        service: service,
        initialLease: oldLease,
      ),
    );
    await tester.pumpAndSettle();

    expect(client.reads, ['session-a']);

    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('BUY').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FEE').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Stamp duty',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '2.50',
    );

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

    await revealReviewControl(
      tester,
      find.byKey(const ValueKey('activity-create-save')),
    );
    await tester.tap(find.byKey(const ValueKey('activity-create-save')));
    await tester.pumpAndSettle();

    expect(writes, 1);
    expect(find.text('Activity created successfully.'), findsOneWidget);
    expect(client.reads, ['session-a']);

    // Replace the Feed session without invalidating the old lease.
    harnessKey.currentState!.replace(newLease);
    await tester.pumpAndSettle();

    expect(client.reads, ['session-a', 'session-b']);

    // The old Flow and Editor routes still belong to session A.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // No additional refresh is allowed from the old CREATE result.
    expect(client.reads, ['session-a', 'session-b']);
    expect(writes, 1);
    expect(tester.takeException(), isNull);
  });
}
