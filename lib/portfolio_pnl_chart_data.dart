import 'portfolio_pnl_calculator.dart';
import 'portfolio_pnl_models.dart';

const _day = Duration(days: 1);

enum PnlChartRange {
  calendar,
  oneMonth,
  threeMonths,
  sixMonths,
  ytd,
  oneYear,
  max,
  custom,
}

/// A display interval is not a bounded REST request.
class PnlChartInterval {
  PnlChartInterval(this.start, this.end) {
    if (pnlDate(pnlKey(start)) != start ||
        pnlDate(pnlKey(end)) != end ||
        start.isAfter(end)) {
      throw const FormatException('Invalid chart interval');
    }
  }
  final DateTime start;
  final DateTime end;

  /// Inclusive chunks: no overlap, no missing boundary day.
  Iterable<PnlPeriod> get requests sync* {
    for (var date = start; !date.isAfter(end);) {
      final limit = date.add(const Duration(days: 365));
      final last = limit.isBefore(end) ? limit : end;
      yield PnlPeriod(date, last);
      date = last.add(_day);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PnlChartInterval && start == other.start && end == other.end;
  @override
  int get hashCode => Object.hash(start, end);
}

DateTime _monthsBefore(DateTime date, int months) {
  final target = DateTime.utc(date.year, date.month - months);
  final last = DateTime.utc(target.year, target.month + 1, 0).day;
  return DateTime.utc(
    target.year,
    target.month,
    date.day > last ? last : date.day,
  );
}

PnlChartInterval? resolvePnlChartRange({
  required PnlChartRange range,
  required PnlCalendar calendar,
  required DateTime? inception,
  DateTime? customStart,
  DateTime? customEnd,
}) {
  if (inception == null || inception.isAfter(calendar.today)) return null;
  if (range == PnlChartRange.calendar) {
    // Charts follow the full ISO weeks, even on a legacy calendar server.
    final period = PnlCalendar(
      calendar.view,
      calendar.reference,
      calendar.today,
    ).dailyRange(inception);
    return period == null ? null : PnlChartInterval(period.start, period.end);
  }
  final today = calendar.today;
  if (range == PnlChartRange.custom) {
    if (customStart == null ||
        customEnd == null ||
        customStart.isBefore(inception) ||
        customEnd.isAfter(today) ||
        customStart.isAfter(customEnd)) {
      return null;
    }
    return PnlChartInterval(customStart, customEnd);
  }
  final start = switch (range) {
    PnlChartRange.oneMonth => _monthsBefore(today, 1),
    PnlChartRange.threeMonths => _monthsBefore(today, 3),
    PnlChartRange.sixMonths => _monthsBefore(today, 6),
    PnlChartRange.ytd => DateTime.utc(today.year),
    PnlChartRange.oneYear => _monthsBefore(today, 12),
    _ => inception,
  };
  return PnlChartInterval(start.isBefore(inception) ? inception : start, today);
}

class PnlChartPoint {
  const PnlChartPoint(this.date, this.daily, this.cumulative);
  final DateTime date;
  final double? daily;
  final double? cumulative;
}

/// Daily NAV amounts are already deltas. A missing day invalidates all later
/// cumulative values, including across REST chunk boundaries.
List<PnlChartPoint> buildPnlChartPoints(
  PnlChartInterval interval,
  Map<DateTime, double?> amounts,
) {
  double? cumulative = 0;
  final points = <PnlChartPoint>[];
  for (
    var date = interval.start;
    !date.isAfter(interval.end);
    date = date.add(_day)
  ) {
    final raw = amounts[date];
    final daily = raw != null && raw.isFinite ? raw : null;
    final sum = cumulative == null || daily == null ? null : cumulative + daily;
    cumulative = sum != null && sum.isFinite ? sum : null;
    points.add(PnlChartPoint(date, daily, cumulative));
  }
  return List.unmodifiable(points);
}
