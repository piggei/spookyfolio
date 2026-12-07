import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/asset_lookup_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const accountId = '11111111-2222-3333-4444-555555555555';

class _FilteredClient extends PortfolioClient {
  final accountRequests = <String>[];
  final filteredRequests = <String>[];
  final offsets = <int>[];

  @override
  Future<ActivityBatch> getActivitiesForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    int skip = 0,
    int take = 40,
  }) async {
    accountRequests.add(accountId);
    offsets.add(skip);
    return const ActivityBatch(activities: [], count: 0);
  }

  @override
  Future<ActivityBatch> getFilteredActivities({
    required String serverUrl,
    required String jwt,
    String? accountId,
    String? dataSource,
    String? symbol,
    int skip = 0,
    int take = 40,
  }) async {
    filteredRequests.add('$accountId|$dataSource|$symbol');
    offsets.add(skip);
    return const ActivityBatch(activities: [], count: 0);
  }

  @override
  Future<AssetLookupResults> lookupAssets({
    required String serverUrl,
    required String jwt,
    required String query,
  }) async {
    return const AssetLookupResults([
      AssetLookupItem(
        symbol: 'VWCE.MI',
        name: 'Portfolio ETF',
        currency: 'EUR',
        dataSource: 'YAHOO',
      ),
    ]);
  }
}

void main() {
  testWidgets('pull-to-refresh works on an empty account feed', (tester) async {
    final client = _FilteredClient();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          active: true,
          accountId: accountId,
          client: client,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(client.accountRequests, [accountId]);

    final list = find.byKey(const ValueKey('activity-page'));

    expect(list, findsOneWidget);
    expect(
      tester.widget<ListView>(list).physics,
      isA<AlwaysScrollableScrollPhysics>(),
    );

    await tester.drag(list, const Offset(0, 350));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(client.accountRequests, [accountId, accountId]);
    expect(client.offsets, [0, 0]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pull-to-refresh preserves account and asset filters', (
    tester,
  ) async {
    final client = _FilteredClient();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          active: true,
          accountId: accountId,
          enableAssetFilter: true,
          client: client,
        ),
      ),
    );

    await tester.pumpAndSettle();

    await tester.tap(find.text('Filter by asset'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'VWCE');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Portfolio ETF'));
    await tester.pumpAndSettle();

    expect(client.filteredRequests, ['$accountId|YAHOO|VWCE.MI']);

    await tester.drag(
      find.byKey(const ValueKey('activity-page')),
      const Offset(0, 350),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(client.filteredRequests, [
      '$accountId|YAHOO|VWCE.MI',
      '$accountId|YAHOO|VWCE.MI',
    ]);
    expect(client.offsets, [0, 0, 0]);
    expect(find.text('VWCE.MI · YAHOO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh preserves account filter', (tester) async {
    final client = _FilteredClient();
    final feedKey = GlobalKey<ActivityFeedState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          key: feedKey,
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          active: true,
          accountId: accountId,
          client: client,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(client.accountRequests, [accountId]);

    await feedKey.currentState!.refresh();
    await tester.pumpAndSettle();

    expect(client.accountRequests, [accountId, accountId]);
    expect(client.offsets, [0, 0]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh preserves asset and account filters', (tester) async {
    final client = _FilteredClient();
    final feedKey = GlobalKey<ActivityFeedState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          key: feedKey,
          serverUrl: 'https://ghostfol.io',
          jwt: 'test',
          active: true,
          accountId: accountId,
          enableAssetFilter: true,
          client: client,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(client.accountRequests, [accountId]);

    await tester.tap(find.text('Filter by asset'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'VWCE');

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Portfolio ETF'));
    await tester.pumpAndSettle();

    expect(client.filteredRequests, ['$accountId|YAHOO|VWCE.MI']);

    await feedKey.currentState!.refresh();
    await tester.pumpAndSettle();

    expect(client.filteredRequests, [
      '$accountId|YAHOO|VWCE.MI',
      '$accountId|YAHOO|VWCE.MI',
    ]);

    expect(client.offsets, [0, 0, 0]);
    expect(find.text('VWCE.MI · YAHOO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
