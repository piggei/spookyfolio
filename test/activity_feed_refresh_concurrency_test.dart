import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

class _DelayedActivitiesClient extends PortfolioClient {
  final requests = <Completer<ActivityBatch>>[];
  final offsets = <int>[];

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) {
    offsets.add(skip);
    final pending = Completer<ActivityBatch>();
    requests.add(pending);
    return pending.future;
  }
}

ActivityBatch _batch(String id, String name) {
  final activity = PortfolioActivity.fromJson({
    'id': id,
    'date': '2026-11-29',
    'type': 'BUY',
    'currency': 'EUR',
    'quantity': 1,
    'unitPrice': 10,
    'fee': 0,
    'value': 10,
    'assetProfile': {'name': name, 'symbol': 'TEST.MI'},
  });

  return ActivityBatch(activities: [activity], count: 1);
}

void main() {
  testWidgets('refresh supersedes pending load and ignores stale response', (
    tester,
  ) async {
    final client = _DelayedActivitiesClient();
    final feedKey = GlobalKey<ActivityFeedState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          key: feedKey,
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          active: true,
          client: client,
        ),
      ),
    );

    await tester.pump();

    expect(client.requests, hasLength(1));
    expect(client.offsets, [0]);

    // Refresh while the original request is still pending.
    final refresh = feedKey.currentState!.refresh();

    await tester.pump();

    expect(client.requests, hasLength(2));
    expect(client.offsets, [0, 0]);

    // The replacement response arrives first.
    client.requests[1].complete(_batch('new', 'Updated ETF'));

    await refresh;
    await tester.pump();

    expect(find.text('Updated ETF'), findsOneWidget);
    expect(find.text('Old ETF'), findsNothing);

    // The original response arrives later and must be ignored.
    client.requests[0].complete(_batch('old', 'Old ETF'));

    await tester.pumpAndSettle();

    expect(find.text('Updated ETF'), findsOneWidget);
    expect(find.text('Old ETF'), findsNothing);
    expect(client.requests, hasLength(2));
    expect(tester.takeException(), isNull);
  });
}
