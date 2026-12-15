import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/portfolio_pnl_calculator.dart';
import 'package:spookyfolio/portfolio_pnl_chart_data.dart';
import 'package:spookyfolio/portfolio_pnl_models.dart';

void main() {
  final today = DateTime.utc(2028, 3, 31);
  final inception = DateTime.utc(2024, 1, 1);
  final calendar = PnlCalendar(PnlView.daily, today, today);
  PnlChartInterval? resolve(
    PnlChartRange range, {
    DateTime? start,
    DateTime? end,
    DateTime? first,
  }) => resolvePnlChartRange(
    range: range,
    calendar: calendar,
    inception: first ?? inception,
    customStart: start,
    customEnd: end,
  );

  test('rolling months clamp calendar day; YTD and MAX are independent', () {
    expect(resolve(PnlChartRange.oneMonth)!.start, DateTime.utc(2028, 2, 29));
    expect(
      resolve(PnlChartRange.threeMonths)!.start,
      DateTime.utc(2027, 12, 31),
    );
    expect(resolve(PnlChartRange.sixMonths)!.start, DateTime.utc(2027, 9, 30));
    expect(resolve(PnlChartRange.oneYear)!.start, DateTime.utc(2027, 3, 31));
    expect(resolve(PnlChartRange.ytd)!.start, DateTime.utc(2028, 1, 1));
    expect(resolve(PnlChartRange.max)!.start, inception);
    expect(resolve(PnlChartRange.oneYear, first: today)!.start, today);
  });

  test(
    'weekly chart follows complete displayed weeks, but never future days',
    () {
      final reference = DateTime.utc(2028, 2, 1);
      final c = PnlCalendar(PnlView.weekly, reference, today);
      final range = resolvePnlChartRange(
        range: PnlChartRange.calendar,
        calendar: c,
        inception: inception,
      )!;
      expect(range.start, c.cells.first.period.start);
      expect(range.end, c.cells.last.period.end);
      final current = PnlCalendar(PnlView.weekly, today, today);
      expect(
        resolvePnlChartRange(
          range: PnlChartRange.calendar,
          calendar: current,
          inception: inception,
        )!.end,
        today,
      );
    },
  );

  test('custom ranges reject out-of-history, future and reversed dates', () {
    expect(
      resolve(
        PnlChartRange.custom,
        start: inception.subtract(const Duration(days: 1)),
        end: today,
      ),
      isNull,
    );
    expect(
      resolve(
        PnlChartRange.custom,
        start: inception,
        end: today.add(const Duration(days: 1)),
      ),
      isNull,
    );
    expect(resolve(PnlChartRange.custom, start: today, end: inception), isNull);
    expect(
      resolve(PnlChartRange.custom, start: today, end: today)!.start,
      today,
    );
    expect(
      resolve(PnlChartRange.custom, start: inception, end: today)!.end,
      today,
    );
  });

  test('MAX partitions into bounded inclusive, contiguous requests', () {
    final range = resolve(PnlChartRange.max)!;
    final requests = range.requests.toList();
    expect(requests.length, greaterThan(1));
    expect(requests.first.start, inception);
    expect(requests.last.end, today);
    for (var i = 0; i < requests.length; i++) {
      final period = requests[i];
      expect(
        period.end.difference(period.start).inDays,
        lessThanOrEqualTo(365),
      );
      if (i > 0) {
        expect(period.start, requests[i - 1].end.add(const Duration(days: 1)));
      }
      expect(period.toJson()['startDate'], pnlKey(period.start));
    }
    expect(
      requests.fold<int>(0, (n, p) => n + p.end.difference(p.start).inDays + 1),
      today.difference(inception).inDays + 1,
    );
  });

  test('daily monetary deltas are not differenced again; zero is measured', () {
    final dates = List.generate(6, (i) => inception.add(Duration(days: i)));
    final points = buildPnlChartPoints(
      PnlChartInterval(dates.first, dates.last),
      {dates[0]: 100, dates[1]: -30, dates[2]: 0, dates[3]: null, dates[4]: 80},
    );
    expect(points.map((p) => p.daily), [100, -30, 0, null, 80, null]);
    expect(points.map((p) => p.cumulative), [100, 70, 70, null, null, null]);
  });

  test('a gap on a chunk boundary invalidates the cumulative series', () {
    final range = resolve(PnlChartRange.max)!;
    final days = <DateTime, double?>{};
    final boundary = range.requests.elementAt(1).start;
    for (final request in range.requests) {
      for (
        var d = request.start;
        !d.isAfter(request.end);
        d = d.add(const Duration(days: 1))
      ) {
        if (d != boundary) days[d] = 1;
      }
    }
    final points = buildPnlChartPoints(range, days);
    final gap = points.indexWhere((p) => p.date == boundary);
    expect(points[gap - 1].cumulative, gap.toDouble());
    expect(points[gap].daily, isNull);
    expect(points[gap + 1].daily, 1);
    expect(points.skip(gap).every((p) => p.cumulative == null), isTrue);
  });

  test('overflow or nonfinite observations cannot become financial values', () {
    final second = inception.add(const Duration(days: 1));
    final third = second.add(const Duration(days: 1));
    final points = buildPnlChartPoints(PnlChartInterval(inception, third), {
      inception: 1.7e308,
      second: 1.7e308,
      third: double.nan,
    });
    expect(points[0].cumulative, 1.7e308);
    expect(points[1].cumulative, isNull);
    expect(points[2].daily, isNull);
  });
}
