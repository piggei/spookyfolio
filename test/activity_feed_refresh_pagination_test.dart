import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

class _PagedClient extends PortfolioClient {
  final offsets = <int>[];
  final pending = <Completer<ActivityBatch>>[];

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) {
    offsets.add(skip);
    final request = Completer<ActivityBatch>();
    pending.add(request);
    return request.future;
  }
}

ActivityBatch _batch(String id, int count) {
  return ActivityBatch(
    activities: [
      PortfolioActivity.fromJson({
        'id':
            '00000000-0000-4000-8000-${id.hashCode.abs().toRadixString(16).padLeft(12, '0')}',
        'date': '2026-11-29',
        'type': 'BUY',
        'currency': 'EUR',
        'quantity': 1,
        'unitPrice': 10,
        'fee': 0,
        'value': 10,
        'assetProfile': {'name': id, 'symbol': 'TEST.MI'},
      }),
    ],
    count: count,
  );
}

void main() {
  testWidgets('refresh restarts pagination at zero', (tester) async {
    final client = _PagedClient();
    final key = GlobalKey<ActivityFeedState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          key: key,
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          active: true,
          client: client,
        ),
      ),
    );

    await tester.pump();

    expect(client.offsets, [0]);

    client.pending[0].complete(_batch('First page', 2));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Load more (1 of 2)'));
    await tester.tap(find.text('Load more (1 of 2)'));
    await tester.pump();

    expect(client.offsets, [0, 1]);

    // While page two is pending, duplicate pagination is blocked.
    expect(client.pending, hasLength(2));

    client.pending[1].complete(_batch('Second page', 2));
    await tester.pumpAndSettle();

    expect(find.text('First page'), findsOneWidget);
    expect(find.text('Second page'), findsOneWidget);

    final refresh = key.currentState!.refresh();
    await tester.pump();

    expect(client.offsets, [0, 1, 0]);

    client.pending[2].complete(_batch('Updated page', 1));
    await refresh;
    await tester.pumpAndSettle();

    expect(find.text('Updated page'), findsOneWidget);
    expect(find.text('First page'), findsNothing);
    expect(find.text('Second page'), findsNothing);
  });
}
