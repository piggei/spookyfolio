import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:spookyfolio/app_locale_controller.dart';
import 'package:spookyfolio/app_localization_delegates.dart';
import 'package:spookyfolio/l10n/generated/app_localizations.dart';
import 'package:spookyfolio/main.dart';
import 'package:spookyfolio/regional_format_scope.dart';
import 'package:spookyfolio/server_info.dart';

Widget _connectionApp(AppLocaleController controller, ConnectionPage page) =>
    AnimatedBuilder(
      animation: controller,
      child: page,
      builder: (context, child) => RegionalFormatScope(
        controller: controller,
        child: MaterialApp(
          locale: controller.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationDelegates,
          home: child,
        ),
      ),
    );

void _smallViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.resetViewInsets);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<AppLocaleController> _controller() async {
  final controller = AppLocaleController();
  addTearDown(controller.dispose);
  await controller.setLanguage('en');
  return controller;
}

AppLocalizations _strings(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(ConnectionPage)))!;

Finder get _scrollable => find
    .descendant(
      of: find.byKey(const ValueKey('connection-scroll')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _reachControl(WidgetTester tester, Finder control) async {
  await tester.scrollUntilVisible(control, 120, scrollable: _scrollable);
  await tester.pumpAndSettle();
}

Future<void> _enterServer(WidgetTester tester, String address) async {
  final cloud = find.byType(SwitchListTile);
  await _reachControl(tester, cloud);
  await tester.tap(cloud);
  await tester.pumpAndSettle();
  final field = find.byKey(const ValueKey('connection-address'));
  await _reachControl(tester, field);
  await tester.enterText(field, address);
  await tester.pumpAndSettle();
}

void _expectOnScreen(WidgetTester tester, Finder target) {
  expect(target, findsOneWidget);
  expect(target.hitTestable(), findsOneWidget);
  final rect = tester.getRect(target);
  final ratio = tester.view.devicePixelRatio;
  final size = tester.view.physicalSize / ratio;
  final keyboard = tester.view.viewInsets.bottom / ratio;
  final top = tester.getBottomLeft(find.byType(AppBar)).dy;
  expect(rect.top, greaterThanOrEqualTo(top - 1));
  expect(rect.bottom, lessThanOrEqualTo(size.height - keyboard + 1));
  expect(rect.left, greaterThanOrEqualTo(-1));
  expect(rect.right, lessThanOrEqualTo(size.width + 1));
}

bool _fieldFullyVisible(WidgetTester tester, Finder field) {
  if (field.hitTestable().evaluate().length != 1) return false;
  final rect = tester.getRect(field);
  return rect.top >= tester.getBottomLeft(find.byType(AppBar)).dy &&
      rect.bottom <=
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('connection branding is centred near the top on a small screen', (
    tester,
  ) async {
    _smallViewport(tester);
    final controller = await _controller();
    var inspections = 0;
    await tester.pumpWidget(
      _connectionApp(
        controller,
        ConnectionPage(
          inspect: (_) async {
            inspections++;
            return const ServerInfo(isGhostfolioNg: true);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final branding = find.byKey(const ValueKey('connection-branding-frame'));
    _expectOnScreen(tester, branding);
    final rect = tester.getRect(branding);
    final bodyTop = tester.getBottomLeft(find.byType(AppBar)).dy;
    expect(rect.center.dx, closeTo(160, 1));
    expect(rect.top - bodyTop, lessThanOrEqualTo(24));
    expect(inspections, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('successful inspection reveals its result and continue action', (
    tester,
  ) async {
    _smallViewport(tester);
    final controller = await _controller();
    final pending = Completer<ServerInfo>();
    final inspected = <String>[];
    String? continuedAddress;
    ServerInfo? continuedInfo;
    const info = ServerInfo(isGhostfolioNg: true);
    await tester.pumpWidget(
      _connectionApp(
        controller,
        ConnectionPage(
          inspect: (address) {
            inspected.add(address);
            return pending.future;
          },
          onConnected: (address, info) {
            continuedAddress = address;
            continuedInfo = info;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final check = find.byKey(const ValueKey('connection-check'));
    await _reachControl(tester, check);
    await tester.tap(check);
    await tester.pump();
    expect(inspected, ['https://ghostfol.io']);

    pending.complete(info);
    await tester.pumpAndSettle();

    // Nothing scrolls the test to the result: the page must reveal it itself.
    _expectOnScreen(tester, find.text('Ghostfolio NG'));
    _expectOnScreen(tester, find.text(_strings(tester).connectionIdentified));
    final continueButton = find.byKey(const ValueKey('connection-continue'));
    _expectOnScreen(tester, continueButton);
    await tester.tap(continueButton);
    expect(continuedAddress, 'https://ghostfol.io');
    expect(continuedInfo, same(info));
    expect(inspected, ['https://ghostfol.io']);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('inspection error is revealed above a simulated keyboard', (
    tester,
  ) async {
    _smallViewport(tester);
    final controller = await _controller();
    final pending = Completer<ServerInfo>();
    final inspected = <String>[];
    const address = 'https://portfolio.example.test';
    await tester.pumpWidget(
      _connectionApp(
        controller,
        ConnectionPage(
          inspect: (address) {
            inspected.add(address);
            return pending.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _enterServer(tester, address);
    await tester.showKeyboard(find.byKey(const ValueKey('connection-address')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    final check = find.byKey(const ValueKey('connection-check'));
    await _reachControl(tester, check);
    await tester.tap(check);
    await tester.pump();

    pending.completeError(TimeoutException('private network diagnostic'));
    await tester.pumpAndSettle();

    // Keep the inset while the response arrives, as during keyboard dismissal.
    _expectOnScreen(tester, find.text(_strings(tester).errorTimeout));
    expect(find.text('private network diagnostic'), findsNothing);
    expect(inspected, [address]);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual scrolling returns to the retained server form', (
    tester,
  ) async {
    _smallViewport(tester);
    final controller = await _controller();
    final inspected = <String>[];
    const address = 'https://my-portfolio.example.test';
    await tester.pumpWidget(
      _connectionApp(
        controller,
        ConnectionPage(
          inspect: (address) async {
            inspected.add(address);
            return const ServerInfo(isGhostfolioNg: false);
          },
          onConnected: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _enterServer(tester, address);
    final check = find.byKey(const ValueKey('connection-check'));
    await _reachControl(tester, check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    _expectOnScreen(tester, find.text(_strings(tester).connectionContinue));

    final scroll = tester.state<ScrollableState>(_scrollable);
    final resultOffset = scroll.position.pixels;
    await tester.drag(_scrollable, const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, lessThan(resultOffset));

    final field = find.byKey(const ValueKey('connection-address'));
    for (
      var attempt = 0;
      attempt < 8 && !_fieldFullyVisible(tester, field);
      attempt++
    ) {
      final aboveViewport =
          tester.getTopLeft(field).dy <
          tester.getBottomLeft(find.byType(AppBar)).dy;
      await tester.drag(_scrollable, Offset(0, aboveViewport ? 120 : -120));
      await tester.pumpAndSettle();
    }
    _expectOnScreen(tester, field);
    expect(tester.widget<TextField>(field).controller!.text, address);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );

    // A rebuild must not pull the user back to an old inspection result.
    await controller.setLanguage('it');
    await tester.pumpAndSettle();
    _expectOnScreen(tester, field);
    expect(tester.widget<TextField>(field).controller!.text, address);
    expect(inspected, [address]);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final staleFailure in [false, true]) {
    testWidgets('address edit supersedes pending inspection: $staleFailure', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = await _controller();
      final first = Completer<ServerInfo>();
      final second = Completer<ServerInfo>();
      final inspected = <String>[];
      final continued = <String>[];
      const a = 'https://first.example.test';
      const b = 'https://second.example.test';
      await tester.pumpWidget(
        _connectionApp(
          controller,
          ConnectionPage(
            inspect: (address) {
              inspected.add(address);
              return address == a ? first.future : second.future;
            },
            onConnected: (address, info) => continued.add(address),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _enterServer(tester, a);
      final check = find.byKey(const ValueKey('connection-check'));
      final field = find.byKey(const ValueKey('connection-address'));
      final next = find.byKey(const ValueKey('connection-continue'));
      await tester.tap(check);
      await tester.pump();
      await tester.enterText(field, b);
      await tester.pumpAndSettle();
      expect(next, findsNothing);
      await tester.tap(check);
      await tester.pump();
      second.complete(const ServerInfo(isGhostfolioNg: false));
      await tester.pumpAndSettle();
      expect(next, findsOneWidget);
      if (staleFailure) {
        first.completeError(TimeoutException('obsolete inspection'));
      } else {
        first.complete(const ServerInfo(isGhostfolioNg: true));
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('connection-error')), findsNothing);
      expect(find.text('Ghostfolio NG'), findsNothing);
      await tester.tap(next);
      expect(continued, [b]);
      expect(inspected, [a, b]);
      await tester.enterText(field, a);
      await tester.pumpAndSettle();
      expect(next, findsNothing);
      expect(find.byKey(const ValueKey('connection-result')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('locale changes preserve a pending inspection and its result', (
    tester,
  ) async {
    _smallViewport(tester);
    final controller = await _controller();
    final pending = Completer<ServerInfo>();
    var inspections = 0;
    await tester.pumpWidget(
      _connectionApp(
        controller,
        ConnectionPage(
          inspect: (_) {
            inspections++;
            return pending.future;
          },
          onConnected: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(ConnectionPage));
    final check = find.byKey(const ValueKey('connection-check'));
    await _reachControl(tester, check);
    await tester.tap(check);
    await tester.pump();

    await controller.setLanguage('it');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final loading = find.widgetWithText(
      FilledButton,
      _strings(tester).connectionConnecting,
    );
    expect(loading, findsOneWidget);
    expect(tester.widget<FilledButton>(loading).onPressed, isNull);
    expect(inspections, 1);
    expect(tester.state(find.byType(ConnectionPage)), same(state));

    pending.complete(const ServerInfo(isGhostfolioNg: true));
    await tester.pumpAndSettle();
    _expectOnScreen(tester, find.text(_strings(tester).connectionIdentified));
    _expectOnScreen(tester, find.text(_strings(tester).connectionContinue));

    await controller.setLanguage('de');
    await tester.pumpAndSettle();
    expect(find.text(_strings(tester).connectionIdentified), findsOneWidget);
    expect(find.text(_strings(tester).connectionContinue), findsOneWidget);
    expect(inspections, 1);
    expect(tester.state(find.byType(ConnectionPage)), same(state));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
