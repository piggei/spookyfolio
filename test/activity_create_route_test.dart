import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/activity_create_route.dart';
import 'package:spookyfolio/activity_editor_result.dart';

void main() {
  testWidgets('route returns null when no CREATE completed', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    ActivityEditorResult? received;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        navigatorKey: navigatorKey,
        home: const Scaffold(body: Text('Editor')),
      ),
    );

    final pending = navigatorKey.currentState!.push<ActivityEditorResult>(
      ActivityCreateRoute(
        result: () => null,
        builder: (_) => const Scaffold(body: Text('Review')),
      ),
    );

    await tester.pumpAndSettle();

    navigatorKey.currentState!.pop();
    received = await pending;

    await tester.pumpAndSettle();

    expect(received, isNull);
    expect(find.text('Editor'), findsOneWidget);
  });

  testWidgets('route returns created after confirmed CREATE', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    var completed = false;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        navigatorKey: navigatorKey,
        home: const Scaffold(body: Text('Editor')),
      ),
    );

    final pending = navigatorKey.currentState!.push<ActivityEditorResult>(
      ActivityCreateRoute(
        result: () => completed ? ActivityEditorResult.created : null,
        builder: (_) => const Scaffold(body: Text('Review')),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Review'), findsOneWidget);

    completed = true;
    navigatorKey.currentState!.pop();

    final received = await pending;

    await tester.pumpAndSettle();

    expect(received, ActivityEditorResult.created);
    expect(find.text('Editor'), findsOneWidget);
  });

  testWidgets('explicit pop result takes precedence', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        navigatorKey: navigatorKey,
        home: const Scaffold(body: Text('Editor')),
      ),
    );

    final pending = navigatorKey.currentState!.push<ActivityEditorResult>(
      ActivityCreateRoute(
        result: () => null,
        builder: (_) => const Scaffold(body: Text('Review')),
      ),
    );

    await tester.pumpAndSettle();

    navigatorKey.currentState!.pop(ActivityEditorResult.created);

    expect(await pending, ActivityEditorResult.created);
  });
}
