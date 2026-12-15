import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/portfolio_pnl_chart.dart';
import 'package:spookyfolio/portfolio_pnl_chart_data.dart';
import 'package:spookyfolio/portfolio_pnl_models.dart';

import 'portfolio_pnl_navigation_test.dart' as fixture;

Future<void> reveal(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  final scrollable = find.descendant(
    of: find.byKey(const ValueKey('pnl-page')),
    matching: find.byType(Scrollable),
  );
  // The target may be in the list cache but not in the viewport.
  await tester.scrollUntilVisible(finder, 150, scrollable: scrollable.first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('calendar and charts share a single Daily NAV response', (
    tester,
  ) async {
    final api = fixture.PnlApi()..unavailableToday = true;
    await tester.pumpWidget(fixture.app(api));
    await tester.pumpAndSettle();
    await fixture.select(tester, 'pnl');
    await reveal(tester, 'pnl-chart-daily');
    final daily = tester.widget<PortfolioPnlChart>(
      find.byKey(const ValueKey('pnl-chart-daily')),
    );
    expect(daily.points.last.daily, isNull);
    expect(daily.points.last.cumulative, isNull);
    expect(daily.points.first.daily, 10);
    await reveal(tester, 'pnl-chart-cumulative');
    final cumulative = tester.widget<PortfolioPnlChart>(
      find.byKey(const ValueKey('pnl-chart-cumulative')),
    );
    expect(identical(daily.points, cumulative.points), isTrue);
    expect(cumulative.cumulative, isTrue);
    expect(api.dailyRequests, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('calendar percentage mode preserves monetary chart data', (
    tester,
  ) async {
    final api = fixture.PnlApi();
    await tester.pumpWidget(fixture.app(api));
    await tester.pumpAndSettle();
    await fixture.select(tester, 'pnl');
    await fixture.tapKey(tester, 'pnl-unit-percent');
    await reveal(tester, 'pnl-chart-daily');
    final daily = tester.widget<PortfolioPnlChart>(
      find.byKey(const ValueKey('pnl-chart-daily')),
    );
    expect(daily.points.last.daily, 10);
    expect(daily.currency, 'EUR');
    expect(api.dailyRequests, hasLength(1));
    expect(api.percentages, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'all range choices exist and an independent range survives calendar changes',
    (tester) async {
      final api = fixture.PnlApi();
      await tester.pumpWidget(fixture.app(api));
      await tester.pumpAndSettle();
      await fixture.select(tester, 'pnl');
      await reveal(tester, 'pnl-chart-range');
      final finder = find.byKey(const ValueKey('pnl-chart-range'));
      final dropdown = tester.widget<DropdownButton<PnlChartRange>>(finder);
      expect(dropdown.items!.map((i) => i.value), PnlChartRange.values);
      dropdown.onChanged!(PnlChartRange.max);
      await tester.pumpAndSettle();
      await reveal(tester, 'pnl-chart-interval');
      final before = tester
          .widget<Text>(find.byKey(const ValueKey('pnl-chart-interval')))
          .data;
      final list = find.byKey(const ValueKey('pnl-page'));
      await tester.drag(list, const Offset(0, 1800));
      await tester.pumpAndSettle();
      await fixture.tapKey(tester, 'pnl-view-monthly');
      await reveal(tester, 'pnl-chart-range');
      expect(
        tester.widget<DropdownButton<PnlChartRange>>(finder).value,
        PnlChartRange.max,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('pnl-chart-interval')))
            .data,
        before,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MAX requests contiguous bounded ranges and accumulates across chunks',
    (tester) async {
      final api = fixture.PnlApi()..historyDays = 800;
      await tester.pumpWidget(fixture.app(api));
      await tester.pumpAndSettle();
      await fixture.select(tester, 'pnl');
      await reveal(tester, 'pnl-chart-range');
      final finder = find.byKey(const ValueKey('pnl-chart-range'));
      tester.widget<DropdownButton<PnlChartRange>>(finder).onChanged!(
        PnlChartRange.max,
      );
      await tester.pumpAndSettle();
      final range = PnlChartInterval(
        api.today.subtract(Duration(days: api.historyDays)),
        api.today,
      );
      final requests = api.dailyRequests.skip(1).map((r) => jsonDecode(r.body));
      expect(requests, range.requests.map((p) => p.toJson()));
      await reveal(tester, 'pnl-chart-cumulative');
      final chart = tester.widget<PortfolioPnlChart>(
        find.byKey(const ValueKey('pnl-chart-cumulative')),
      );
      expect(chart.points.length, api.historyDays + 1);
      expect(
        chart.points.last.cumulative,
        (api.historyDays + 1) * api.dailyAmount,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a failed MAX chunk does not publish a partial chart', (
    tester,
  ) async {
    final api = fixture.PnlApi()
      ..historyDays = 800
      ..failDailyAfter = 2;
    await tester.pumpWidget(fixture.app(api));
    await tester.pumpAndSettle();
    await fixture.select(tester, 'pnl');
    await reveal(tester, 'pnl-chart-range');
    final finder = find.byKey(const ValueKey('pnl-chart-range'));
    tester.widget<DropdownButton<PnlChartRange>>(finder).onChanged!(
      PnlChartRange.max,
    );
    await tester.pumpAndSettle();
    expect(api.dailyRequests, hasLength(3));
    expect(find.byKey(const ValueKey('pnl-chart-cumulative')), findsNothing);
    expect(find.byKey(const ValueKey('pnl-chart-daily')), findsNothing);
    api.failDailyAfter = null;
    final retry = find.descendant(
      of: find.byKey(const ValueKey('pnl-charts')),
      matching: find.byType(OutlinedButton),
    );
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await reveal(tester, 'pnl-chart-cumulative');
    expect(
      tester
          .widget<PortfolioPnlChart>(
            find.byKey(const ValueKey('pnl-chart-cumulative')),
          )
          .points
          .length,
      801,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing chart range discards a pending obsolete response', (
    tester,
  ) async {
    final api = fixture.PnlApi()..historyDays = 800;
    await tester.pumpWidget(fixture.app(api));
    await tester.pumpAndSettle();
    await fixture.select(tester, 'pnl');
    await reveal(tester, 'pnl-chart-range');
    final finder = find.byKey(const ValueKey('pnl-chart-range'));
    final pending = Completer<http.Response>();
    api.pendingDaily = pending;
    tester.widget<DropdownButton<PnlChartRange>>(finder).onChanged!(
      PnlChartRange.max,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.dailyRequests, hasLength(2));
    tester.widget<DropdownButton<PnlChartRange>>(finder).onChanged!(
      PnlChartRange.calendar,
    );
    await tester.pump();
    api.pendingDaily = null;
    pending.complete(api.response({}));
    await tester.pumpAndSettle();
    await reveal(tester, 'pnl-chart-daily');
    final chart = tester.widget<PortfolioPnlChart>(
      find.byKey(const ValueKey('pnl-chart-daily')),
    );
    expect(
      chart.points.first.date,
      pnlDate(jsonDecode(api.dailyRequests.first.body)['startDate'] as String),
    );
    expect(chart.points.last.daily, api.dailyAmount);
    expect(api.dailyRequests, hasLength(2));
    expect(tester.takeException(), isNull);
  });
}
