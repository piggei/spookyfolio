import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_pnl_calculator.dart';
import 'package:spookyfolio/portfolio_pnl_models.dart';

PortfolioHistory history(List<(String, double?)> points) =>
    PortfolioHistory.fromJson({
      'chart': [
        for (final (date, amount) in points)
          {'date': date, 'netPerformanceWithCurrencyEffect': amount},
      ],
    });

void main() {
  test('monetary deltas, zero, missing and incomplete totals', () {
    final series = PnlSeries(history([
      ('2024-02-28', 100), ('2024-02-29', 110),
      ('2024-03-01', 110), ('2024-03-03', 130),
      ('2024-03-04', 125),
    ]));
    final today = DateTime.utc(2024, 3, 4);
    double? amount(String start, String end) =>
        series.amount(PnlPeriod(pnlDate(start)!, pnlDate(end)!), today);
    expect(amount('2024-02-29', '2024-02-29'), 10);
    expect(amount('2024-03-01', '2024-03-01'), 0);
    expect(amount('2024-03-03', '2024-03-03'), isNull);
    expect(amount('2024-03-04', '2024-03-04'), -5);
    expect(amount('2024-03-01', '2024-03-04'), isNull);
  });

  test('initial baseline is not profit; a later missing day invalidates the total', () {
    final today = DateTime.utc(2024, 3, 5);
    final period = PnlPeriod(DateTime.utc(2024, 3), today);
    final complete = PnlSeries(history([
      ('2024-03-03', 100),
      ('2024-03-04', 105),
      ('2024-03-05', 103),
    ]));
    expect(complete.amount(period, today), 3);
    final gap = PnlSeries(history([
      ('2024-03-02', 100),
      ('2024-03-04', 105),
      ('2024-03-05', 103),
    ]));
    expect(gap.amount(period, today), isNull);
  });

  test('equal-date points preserve NG stable adjacent-pair semantics', () {
    final today = DateTime.utc(2024, 3, 3);
    final series = PnlSeries(history([
      ('2024-03-03', 115),
      ('2024-03-02', 105),
      ('2024-03-01', 100),
      ('2024-03-02', 110),
    ]));
    final day2 = DateTime.utc(2024, 3, 2);
    expect(series.amount(PnlPeriod(day2, day2), today), 5);
    expect(series.amount(PnlPeriod(today, today), today), 5);
    expect(series.amount(PnlPeriod(day2, today), today), 10);
  });

  test('missing cumulative observations still invalidate adjacent days', () {
    final today = DateTime.utc(2024, 3, 4);
    final series = PnlSeries(history([
      ('2024-03-01', 100),
      ('2024-03-02', null),
      ('2024-03-03', 115),
      ('2024-03-04', 117),
    ]));
    final day2 = DateTime.utc(2024, 3, 2);
    final day3 = DateTime.utc(2024, 3, 3);
    expect(series.amount(PnlPeriod(day2, day2), today), isNull);
    expect(series.amount(PnlPeriod(day3, day3), today), isNull);
    expect(series.amount(PnlPeriod(today, today), today), 2);
  });

  test('weeks clipped to month and no future percentage periods', () {
    final today = DateTime.utc(2024, 3, 15);
    final calendar = PnlCalendar(PnlView.weekly, today, today);
    expect(calendar.cells.first.period.start, DateTime.utc(2024, 3));
    expect(calendar.cells.first.period.end, DateTime.utc(2024, 3, 3));
    expect(calendar.cells.last.period.end, DateTime.utc(2024, 3, 31));
    expect(calendar.percentagePeriods.every((p) => !p.end.isAfter(today)), isTrue);
  });

  test('calendar result preserves percent units and rejects foreign periods', () {
    final date = DateTime.utc(2024, 1, 2);
    final period = PnlPeriod(date, date);
    expect(parsePnlPercentages([{
      ...period.toJson(), 'percentage': 1.25,
    }], [period])[period], 1.25);
    expect(parsePnlPercentages([period.toJson()], [period])[period], isNull);
    expect(() => parsePnlPercentages([], [period]), throwsFormatException);
    expect(pnlDate('2024-02-30'), isNull);
  });
}
