import 'package:spookyfolio/app_localization_delegates.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> loadAuditFont() async {
  final path = Platform.environment['SPOOKY_UI_FONT'];
  if (path == null) return;
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await loader.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File('${File(path).parent.path}/MaterialIcons-Regular.otf')
              .readAsBytesSync(),
        ),
      ),
    );
  await icons.load();
}

Future<void> mountAudit(
  WidgetTester tester,
  Widget widget, {
  double width = 360,
  double height = 800,
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('audit-screen'),
      child: MaterialApp(
        localizationsDelegates: appLocalizationDelegates,

        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto', brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: widget,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void sameLine(WidgetTester tester, Finder date, Finder type) {
  final a = tester.getRect(date), b = tester.getRect(type);
  expect(a.top, closeTo(b.top, 1));
  expect(a.bottom, closeTo(b.bottom, 1));
  expect(a.right, lessThan(b.left));
}

Future<void> reviewGeometry(
  WidgetTester tester, {
  Finder? status,
  Finder? absentStatus,
  required Finder back,
  required Finder action,
}) async {
  if (action.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      action,
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  final card = find.byType(Card).first;
  expect(card, findsOneWidget);
  expect(status != null || absentStatus != null, isTrue);

  if (absentStatus != null) {
    expect(absentStatus, findsNothing);
  }

  if (status != null) {
    expect(status, findsOneWidget);
    expect(
      tester.getRect(card).bottom,
      lessThanOrEqualTo(tester.getRect(status).top),
    );
  }
  Set<Widget> lineage(Finder target) {
    final element = tester.element(target);
    final widgets = Set<Widget>.identity()..add(element.widget);
    element.visitAncestorElements((e) {
      widgets.add(e.widget);
      return true;
    });
    return widgets;
  }

  final list = tester.widget<ListView>(
    find.ancestor(of: back, matching: find.byType(ListView)).first,
  );
  final children = (list.childrenDelegate as SliverChildListDelegate).children;
  final backLineage = lineage(back), actionLineage = lineage(action);
  final backIndex = children.indexWhere(backLineage.contains),
      actionIndex = children.indexWhere(actionLineage.contains);
  expect(backIndex, greaterThanOrEqualTo(0));
  expect(
    actionIndex,
    backIndex + 2,
    reason: 'Only normal spacing may separate Back and confirmation',
  );
  final spacing = children[backIndex + 1];
  expect(spacing, isA<SizedBox>());
  expect((spacing as SizedBox).height, 8);
  expect(spacing.child, isNull);
  final b = tester.getRect(back), a = tester.getRect(action);

  final cardBottom = tester.getRect(card).bottom;

  expect(cardBottom, lessThanOrEqualTo(b.top));

  if (status != null) {
    expect(tester.getRect(status).bottom, lessThanOrEqualTo(b.top));
  } else {
    expect(
      b.top - cardBottom,
      lessThanOrEqualTo(24),
      reason: 'Compact reviews must not retain an empty status area',
    );
  }
  expect(a.top - b.bottom, closeTo(8, .1));
  expect(a.left, closeTo(b.left, .1));
  expect(a.width, closeTo(b.width, .1));
  expect(b.top, greaterThanOrEqualTo(0));
  expect(a.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));
  for (final element in find.byType(Text).evaluate()) {
    final box = element.findRenderObject();
    if (box is! RenderBox || !box.hasSize) continue;
    final top = box.localToGlobal(Offset.zero).dy;
    expect(
      top > b.bottom && top < a.top,
      false,
      reason: 'Text between Back and confirmation: ${element.widget}',
    );
  }
  expect(tester.takeException(), isNull);
}

Future<void> captureAudit(WidgetTester tester, String name) async {
  final directory = Platform.environment['SPOOKY_UI_SCREENSHOTS'];
  if (directory == null) return;
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('audit-screen')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$directory/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Future<void> revealReviewControl(WidgetTester tester, Finder target) async {
  final list = find.byKey(const ValueKey('activity-create-review'));
  final scroll = find
      .descendant(of: list, matching: find.byType(Scrollable))
      .first;
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 200, scrollable: scroll);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}
