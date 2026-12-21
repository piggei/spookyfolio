import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_feed.dart';
import 'package:spookyfolio/activity_editor_page.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

class FakeActivitiesClient extends PortfolioClient {
  int profileReads = 0;

  GhostfolioProfile currentProfile = const GhostfolioProfile(
    isRestrictedView: false,
    id: 'user-id',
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

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async => const PortfolioAccountsCatalog([]);

  int requests = 0;
  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async {
    requests++;
    final activity = PortfolioActivity.fromJson({
      'id': 'buy-1',
      'date': '2026-11-16',
      'type': 'BUY',
      'currency': 'EUR',
      'quantity': 1,
      'unitPrice': 169.10,
      'fee': 0,
      'value': 169.10,
      'assetProfile': {'name': 'Vanguard ETF', 'symbol': 'VWCE.MI'},
    });
    return ActivityBatch(activities: [activity], count: 1);
  }
}

void main() {
  testWidgets('hides technical UUID symbols but preserves asset symbols', (
    tester,
  ) async {
    const technicalId = '11111111-2222-3333-4444-555555555555';

    PortfolioActivity item(String type, String symbol, String name) =>
        PortfolioActivity.fromJson({
          'id': 'test-$type',
          'date': '2026-11-20',
          'type': type,
          'currency': 'EUR',
          'quantity': 1,
          'unitPrice': 10,
          'fee': 0,
          'value': 10,
          'assetProfile': {'name': name, 'symbol': symbol},
        });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: Scaffold(
          body: ListView(
            children: [
              ActivityCard(
                activity: item('FEE', technicalId, 'Bollo portafoglio titoli'),
              ),
              ActivityCard(activity: item('BUY', 'VWCE.MI', 'Vanguard ETF')),
            ],
          ),
        ),
      ),
    );

    expect(find.text(technicalId), findsNothing);
    expect(find.text('Bollo portafoglio titoli'), findsOneWidget);
    expect(find.text('VWCE.MI'), findsOneWidget);
    expect(find.text('Vanguard ETF'), findsOneWidget);
  });

  testWidgets('loads lazily when activity tab becomes active', (tester) async {
    final client = FakeActivitiesClient();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'jwt',
          client: client,
          active: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(client.requests, 0);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        home: ActivityFeed(
          serverUrl: 'https://ghostfol.io',
          jwt: 'jwt',
          client: client,
          active: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(client.requests, 1);
    expect(find.text('Vanguard ETF'), findsOneWidget);
    expect(find.text('Activity value: 169.10 EUR'), findsOneWidget);
    expect(find.text('Total cost: 169.10 EUR'), findsOneWidget);
    expect(find.text('Quantity: 1'), findsOneWidget);
  });

  testWidgets('draft editor requires an authenticated profile', (tester) async {
    const allowed = GhostfolioProfile(
      id: 'user-id',
      baseCurrency: 'EUR',
      isRestrictedView: false,
      permissions: ['createActivity'],
      scopes: ['activity:create'],
    );
    const denied = GhostfolioProfile(id: 'user-id', baseCurrency: 'EUR');
    final client = FakeActivitiesClient();

    Future<void> mount(GhostfolioProfile? profile) async {
      client.currentProfile = profile ?? denied;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,

          home: Scaffold(
            body: ActivityFeed(
              serverUrl: 'https://ghostfol.io',
              jwt: 'jwt',
              active: false,
              client: client,
              profile: profile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount(null);
    expect(find.byKey(const ValueKey('add-activity')), findsNothing);
    expect(client.profileReads, 0);

    await mount(denied);
    expect(find.byKey(const ValueKey('add-activity')), findsNothing);
    expect(client.profileReads, 0);

    await mount(allowed);
    expect(find.byKey(const ValueKey('add-activity')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('add-activity')));
    await tester.pumpAndSettle();
    expect(find.text('New activity'), findsOneWidget);
    expect(client.requests, 0);
    expect(client.profileReads, 1);
    expect(
      tester
          .widget<ActivityEditorPage>(find.byType(ActivityEditorPage))
          .baseCurrency,
      'EUR',
    );
    expect(tester.takeException(), isNull);
  });

  for (final isNg in [false, true]) {
    testWidgets('activity editor receives structured backend edition: $isNg', (
      tester,
    ) async {
      final client = FakeActivitiesClient();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationDelegates,

          home: Scaffold(
            body: ActivityFeed(
              serverUrl: 'https://ghostfol.io',
              jwt: 'jwt',
              active: false,
              client: client,
              profile: client.currentProfile,
              isGhostfolioNg: isNg,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('add-activity')));
      await tester.pumpAndSettle();

      final editor = tester.widget<ActivityEditorPage>(
        find.byType(ActivityEditorPage),
      );

      expect(editor.isGhostfolioNg, isNg);
      expect(editor.baseCurrency, 'EUR');
      expect(client.requests, 0);
      expect(client.profileReads, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
