/// Calendar dates are civil UTC keys, never local instants.
DateTime? pnlDate(String? value) {
  if (value == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return null;
  }
  final date = DateTime.tryParse('${value}T00:00:00Z');
  return date != null && pnlKey(date) == value ? date : null;
}

String pnlKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime pnlToday([DateTime? now]) {
  final local = now ?? DateTime.now();
  return DateTime.utc(local.year, local.month, local.day);
}

class PnlPeriod {
  PnlPeriod(this.start, this.end) {
    if (!start.isUtc ||
        !end.isUtc ||
        start != DateTime.utc(start.year, start.month, start.day) ||
        end != DateTime.utc(end.year, end.month, end.day) ||
        start.isAfter(end) ||
        end.difference(start).inDays > 366) {
      throw const FormatException('Invalid calendar period');
    }
  }

  final DateTime start;
  final DateTime end;

  Map<String, String> toJson() => {
    'startDate': pnlKey(start),
    'endDate': pnlKey(end),
  };

  @override
  bool operator ==(Object other) =>
      other is PnlPeriod && start == other.start && end == other.end;

  @override
  int get hashCode => Object.hash(start, end);
}

void validatePnlPeriods(List<PnlPeriod> periods) {
  if (periods.isEmpty ||
      periods.length > 55 ||
      periods.toSet().length != periods.length) {
    throw const FormatException('Invalid calendar periods');
  }
  final starts = periods.map((p) => p.start).toList()..sort();
  final ends = periods.map((p) => p.end).toList()..sort();
  if (ends.last.difference(starts.first).inDays > 366 ||
      ends.last.isAfter(pnlToday().add(const Duration(days: 1)))) {
    throw const FormatException('Calendar request outside supported range');
  }
}

Map<PnlPeriod, double?> parsePnlPercentages(
  Object? json,
  List<PnlPeriod> requested,
) {
  if (json is! List || json.length != requested.length) {
    throw const FormatException('Invalid calendar response');
  }
  final result = <PnlPeriod, double?>{};
  final expected = requested.toSet();
  for (final item in json) {
    if (item is! Map<String, dynamic> ||
        item['startDate'] is! String ||
        item['endDate'] is! String) {
      throw const FormatException('Invalid calendar result');
    }
    final start = pnlDate(item['startDate'] as String);
    final end = pnlDate(item['endDate'] as String);
    if (start == null || end == null) {
      throw const FormatException('Invalid calendar result date');
    }
    final period = PnlPeriod(start, end);
    final value = item['percentage'];
    if (!expected.contains(period) ||
        result.containsKey(period) ||
        (value != null && (value is! num || !value.isFinite))) {
      throw const FormatException('Invalid calendar result value');
    }
    result[period] = (value as num?)?.toDouble();
  }
  return Map.unmodifiable(result);
}

/// Daily NAV amounts are authoritative monetary deltas, not cumulative data.
Map<DateTime, double?>? parseDailyPnl(
  Object? json,
  PnlPeriod requested, {
  required String userId,
  required String currency,
}) {
  if (json == null) return null;
  if (json is! Map<String, dynamic> ||
      json['userId'] != userId ||
      json['baseCurrency'] != currency ||
      json['startDate'] != pnlKey(requested.start) ||
      json['endDate'] != pnlKey(requested.end) ||
      json['days'] is! List) {
    throw const FormatException('Invalid daily PnL response context');
  }
  final result = <DateTime, double?>{};
  for (final item in json['days'] as List) {
    if (item is! Map<String, dynamic> ||
        item['date'] is! String ||
        item['pnl'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid daily PnL observation');
    }
    final date = pnlDate(item['date'] as String);
    if (date == null ||
        date.isBefore(requested.start) ||
        date.isAfter(requested.end) ||
        result.containsKey(date)) {
      throw const FormatException('Invalid daily PnL date');
    }
    final pnl = item['pnl'] as Map<String, dynamic>;
    final raw = pnl['dailyPnl'];
    if (pnl['status'] == 'unavailable' && raw == null) {
      result[date] = null;
    } else if (pnl['status'] == 'available' &&
        raw is String &&
        RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(raw)) {
      final amount = double.tryParse(raw);
      if (amount == null || !amount.isFinite) {
        throw const FormatException('Invalid daily PnL amount');
      }
      result[date] = amount;
    } else {
      throw const FormatException('Invalid daily PnL status');
    }
  }
  return Map.unmodifiable(result);
}
