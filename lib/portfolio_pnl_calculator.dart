import 'portfolio_client.dart';
import 'portfolio_pnl_models.dart';

const _day = Duration(days: 1);

enum PnlView { daily, weekly, monthly, last30 }

class PnlCell {
  const PnlCell(this.period, {this.outside = false});
  final PnlPeriod period;
  final bool outside;
}

class PnlCalendar {
  PnlCalendar(
    this.view,
    DateTime reference,
    this.today, {
    this.fullWeeks = true,
  }) : reference = view == PnlView.last30
           ? today
           : DateTime.utc(reference.year, reference.month, 1);

  final PnlView view;
  final DateTime reference;
  final DateTime today;
  final bool fullWeeks;

  DateTime get _monthStart => DateTime.utc(reference.year, reference.month);
  DateTime get _monthEnd =>
      DateTime.utc(reference.year, reference.month + 1, 0);

  PnlPeriod get period => switch (view) {
    PnlView.last30 => PnlPeriod(
      today.subtract(const Duration(days: 29)),
      today,
    ),
    PnlView.monthly => PnlPeriod(
      DateTime.utc(reference.year),
      DateTime.utc(reference.year, 12, 31),
    ),
    _ => PnlPeriod(_monthStart, _monthEnd),
  };

  List<PnlCell> get cells {
    if (view == PnlView.monthly) {
      return [
        for (var month = 1; month <= 12; month++)
          PnlCell(
            PnlPeriod(
              DateTime.utc(reference.year, month),
              DateTime.utc(reference.year, month + 1, 0),
            ),
          ),
      ];
    }
    final range = period;
    final monday = range.start.subtract(
      Duration(days: range.start.weekday - 1),
    );
    final sunday = range.end.add(Duration(days: 7 - range.end.weekday));
    final result = <PnlCell>[];
    for (
      var day = monday;
      !day.isAfter(sunday);
      day = day.add(Duration(days: view == PnlView.weekly ? 7 : 1))
    ) {
      if (view == PnlView.weekly) {
        final end = day.add(const Duration(days: 6));
        result.add(
          PnlCell(
            PnlPeriod(
              !fullWeeks && day.isBefore(range.start) ? range.start : day,
              !fullWeeks && end.isAfter(range.end) ? range.end : end,
            ),
          ),
        );
      } else {
        result.add(
          PnlCell(
            PnlPeriod(day, day),
            outside: day.isBefore(range.start) || day.isAfter(range.end),
          ),
        );
      }
    }
    return result;
  }

  PnlPeriod? elapsed(PnlPeriod period) => period.start.isAfter(today)
      ? null
      : PnlPeriod(period.start, period.end.isAfter(today) ? today : period.end);

  // Weekly cells cover complete ISO weeks; the total remains the month.
  PnlPeriod? dailyRange(DateTime? inception) {
    var start = period.start;
    var end = period.end;
    if (view == PnlView.weekly && fullWeeks) {
      start = cells.first.period.start;
      end = cells.last.period.end;
    }
    if (inception != null && inception.isAfter(start)) start = inception;
    if (end.isAfter(today)) end = today;
    return start.isAfter(end) ? null : PnlPeriod(start, end);
  }

  List<PnlPeriod> get percentagePeriods => {
    for (final cell in cells)
      if (!cell.outside && elapsed(cell.period) != null) elapsed(cell.period)!,
    if (elapsed(period) != null) elapsed(period)!,
  }.toList();
}

/// Mirrors the NG monetary helper: deltas only on consecutive civil days.
/// No estimates from portfolio value, deposits or cumulative percentages.
class PnlSeries {
  PnlSeries(PortfolioHistory history) : _serverDaily = false {
    final points = <({DateTime date, double? amount, int index})>[];
    for (var index = 0; index < history.points.length; index++) {
      final point = history.points[index];
      final date = pnlDate(point.calendarDate);
      if (date == null) continue;
      points.add((
        date: date,
        amount: point.netPerformanceWithCurrencyEffect,
        index: index,
      ));
    }
    // Preserve NG web's stable date sort and adjacent-pair semantics.
    // Same-day pairs are skipped; valid neighboring pairs remain visible.
    points.sort((a, b) {
      final order = a.date.compareTo(b.date);
      return order == 0 ? a.index.compareTo(b.index) : order;
    });
    firstHistoricalDate = points.isEmpty ? null : points.first.date;
    for (var index = 1; index < points.length; index++) {
      final previous = points[index - 1];
      final current = points[index];
      final a = previous.amount;
      final b = current.amount;
      if (current.date == previous.date.add(_day) &&
          a != null &&
          b != null &&
          (b - a).isFinite) {
        _days[current.date] = b - a;
      }
    }
    final observed = _days.keys.toList()..sort();
    _firstObserved = observed.isEmpty ? null : observed.first;
  }

  // Server amounts are already daily deltas, including inception day
  // when available. Never subtract consecutive observations again.
  PnlSeries.daily(Map<DateTime, double?> days, this.firstHistoricalDate)
    : _serverDaily = true {
    for (final entry in days.entries) {
      final value = entry.value;
      if (value != null && value.isFinite) _days[entry.key] = value;
    }
    final observed = _days.keys.toList()..sort();
    _firstObserved = observed.isEmpty ? null : observed.first;
  }

  final _days = <DateTime, double>{};
  final bool _serverDaily;
  DateTime? firstHistoricalDate;
  DateTime? _firstObserved;
  bool get isEmpty => _days.isEmpty;

  double? amount(PnlPeriod period, DateTime today, {bool complete = true}) {
    final end = period.end.isAfter(today) ? today : period.end;
    var start = period.start;
    final inception = firstHistoricalDate;
    final observed = _firstObserved;
    if (inception != null && observed != null && !inception.isBefore(start)) {
      // Only pre-inception dates (and the baseline itself) can be ignored.
      // An absent day after a known baseline is a gap, not pre-history.
      start = _serverDaily ? inception : inception.add(_day);
    }
    if (start.isAfter(end)) return null;
    double? total;
    for (var date = start; !date.isAfter(end); date = date.add(_day)) {
      final value = _days[date];
      if (value == null) {
        if (complete) return null;
      } else {
        total = (total ?? 0) + value;
      }
    }
    return total != null && total.isFinite ? total : null;
  }
}
