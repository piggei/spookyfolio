import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'display_format.dart';
import 'financial_read_context.dart';
import 'l10n/generated/app_localizations.dart';
import 'localized_portfolio_failure.dart';
import 'portfolio_client.dart';
import 'portfolio_pnl_calculator.dart';
import 'portfolio_pnl_chart.dart';
import 'portfolio_pnl_chart_data.dart';
import 'portfolio_pnl_models.dart';

typedef PnlHistoryRead = Future<FinancialRead<PortfolioHistory?>> Function();
typedef PnlDailyRead = Future<FinancialRead<Map<DateTime, double?>?>> Function(
  PnlPeriod period,
);
typedef PnlPercentageRead =
    Future<FinancialRead<Map<PnlPeriod, double?>?>> Function(
      List<PnlPeriod> periods,
    );

class PortfolioPnlPage extends StatefulWidget {
  const PortfolioPnlPage({
    super.key,
    required this.revision,
    required this.active,
    required this.loadHistory,
    required this.loadDaily,
    required this.loadPercentages,
    this.presentation = false,
  });

  final int revision;
  final bool active;
  final bool presentation;
  final PnlHistoryRead loadHistory;
  final PnlDailyRead loadDaily;
  final PnlPercentageRead loadPercentages;

  @override
  State<PortfolioPnlPage> createState() => _PortfolioPnlPageState();
}

class _PortfolioPnlPageState extends State<PortfolioPnlPage> {
  late DateTime _today = pnlToday();
  late DateTime _reference = _today;
  PnlView _view = PnlView.daily;
  bool _percent = false;
  bool _loading = false;
  bool _loadingPercent = false;
  bool _percentUnavailable = false;
  FinancialRead<PortfolioHistory?>? _read;
  PnlSeries? _series;
  PnlSeries? _dailySeries;
  bool _legacyDaily = false;
  bool _loadingDaily = false;
  PortfolioDisplayFailure? _dailyFailure;
  int _dailyRequest = 0;
  bool get _loadingValues => _loadingPercent || _loadingDaily;
  Map<PnlPeriod, double?>? _percentages;
  PortfolioDisplayFailure? _failure;
  PortfolioDisplayFailure? _percentFailure;
  PnlPeriod? _selected;
  int _historyRequest = 0;
  int _percentRequest = 0;

  PnlChartRange _chartRange = PnlChartRange.calendar;
  DateTime? _customStart;
  DateTime? _customEnd;
  PnlPeriod? _calendarDailyPeriod;
  Map<DateTime, double?>? _calendarDailyAmounts;
  PnlChartInterval? _chartInterval;
  List<PnlChartPoint>? _chartPoints;
  bool _chartLoading = false;
  bool _chartUnsupported = false;
  PortfolioDisplayFailure? _chartFailure;
  int _chartRequest = 0;

  PnlChartInterval? get _wantedChartInterval => resolvePnlChartRange(
    range: _chartRange,
    calendar: _calendar,
    inception: _series?.firstHistoricalDate,
    customStart: _customStart,
    customEnd: _customEnd,
  );

  void _clearChartResult() {
    _chartRequest++;
    _chartInterval = null;
    _chartPoints = null;
    _chartLoading = false;
    _chartUnsupported = false;
    _chartFailure = null;
  }

  PnlCalendar get _calendar =>
      PnlCalendar(_view, _reference, _today, fullWeeks: !_legacyDaily);

  @override
  void initState() {
    super.initState();
    _percent = widget.presentation;
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant PortfolioPnlPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.presentation != widget.presentation) {
      _percent = widget.presentation;
      _reset();
    }
    if (oldWidget.revision != widget.revision) {
      // Clear immediately, even when retained offstage.
      _reset();
    }
    if (widget.active) {
      final today = pnlToday();
      if (today != _today) {
        _today = today;
        _reset();
      }
      _scheduleLoad();
      if (!oldWidget.active && _read != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.active) _loadCharts();
        });
      }
    } else if (oldWidget.active && _chartLoading) {
      _clearChartResult();
    }
  }

  void _reset() {
    _clearChartResult();
    _calendarDailyPeriod = null;
    _calendarDailyAmounts = null;
    _historyRequest++;
    _percentRequest++;
    _dailyRequest++;
    _dailySeries = null;
    _legacyDaily = false;
    _loadingDaily = false;
    _dailyFailure = null;
    _read = null;
    _series = null;
    _percentages = null;
    _failure = null;
    _percentFailure = null;
    _percentUnavailable = false;
    _selected = null;
    _loading = false;
    _loadingPercent = false;
  }

  void _scheduleLoad() {
    if (!widget.active || _read != null || _failure != null || _loading) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.active &&
          _read == null &&
          _failure == null &&
          !_loading) {
        _reload();
      }
    });
  }

  Future<void> _reload() async {
    if (!mounted || !widget.active || _loading) return;
    setState(() {
      _reset();
      _today = pnlToday();
      _loading = true;
    });
    final request = _historyRequest;
    final revision = widget.revision;
    try {
      final read = await widget.loadHistory();
      if (!mounted ||
          request != _historyRequest ||
          revision != widget.revision) {
        return;
      }
      final history = read.data;
      setState(() {
        _read = read;
        _series = history == null ? null : PnlSeries(history);
        _loading = false;
      });
      if (history != null && history.points.isNotEmpty) {
        await _loadVisibleValues();
      }
    } catch (error) {
      if (!mounted ||
          request != _historyRequest ||
          revision != widget.revision) {
        return;
      }
      setState(() {
        _loading = false;
        _failure = PortfolioDisplayFailure.from(error);
      });
    }
  }

  Future<void> _loadVisibleValues() async {
    final history = _read;
    final revision = widget.revision;
    if (_percent) {
      await _loadPercentages();
    } else {
      await _loadDaily();
    }
    if (mounted && identical(history, _read) && revision == widget.revision) {
      await _loadCharts();
    }
  }

  Future<void> _loadDaily() async {
    final history = _read;
    if (_percent ||
        history == null ||
        history.data == null ||
        history.data!.points.isEmpty ||
        _legacyDaily) {
      return;
    }
    final period = _calendar.dailyRange(_series?.firstHistoricalDate);
    if (period == null) {
      setState(() {
        _dailySeries = null;
        _dailyFailure = null;
        _loadingDaily = false;
        _calendarDailyPeriod = null;
        _calendarDailyAmounts = null;
      });
      return;
    }
    final request = ++_dailyRequest;
    final revision = widget.revision;
    bool current() =>
        mounted &&
        request == _dailyRequest &&
        revision == widget.revision &&
        identical(history, _read);
    setState(() {
      _loadingDaily = true;
      _dailySeries = null;
      _dailyFailure = null;
      _calendarDailyPeriod = null;
      _calendarDailyAmounts = null;
      if (_chartRange == PnlChartRange.calendar) _clearChartResult();
    });
    try {
      final read = await widget.loadDaily(period);
      if (!current()) return;
      if (!sameFinancialContext(history.profile, read.profile) ||
          read.data == null) {
        setState(() {
          _reset();
          _failure = const PortfolioDisplayFailure(
            kind: PortfolioFailureKind.contextChanged,
          );
        });
        return;
      }
      setState(() {
        _calendarDailyPeriod = period;
        _calendarDailyAmounts = read.data!;
        _dailySeries = PnlSeries.daily(
          read.data!,
          _series?.firstHistoricalDate,
        );
        _loadingDaily = false;
      });
    } catch (error) {
      if (!current()) return;
      final failure = PortfolioDisplayFailure.from(error);
      setState(() {
        if (failure.statusCode == 401 || failure.statusCode == 403) {
          _reset();
          _failure = failure;
        } else {
          _loadingDaily = false;
          // Compatibility only for unsupported routes, never for a failed
          // valuation, malformed response or a missing individual day.
          _legacyDaily =
              failure.statusCode == 404 ||
              failure.statusCode == 405 ||
              failure.statusCode == 501;
          if (!_legacyDaily) _dailyFailure = failure;
        }
      });
    }
  }

  Future<void> _loadPercentages() async {
    final history = _read;
    if (!_percent ||
        history == null ||
        history.data == null ||
        history.data!.points.isEmpty) {
      return;
    }
    final request = ++_percentRequest;
    final revision = widget.revision;
    final periods = _calendar.percentagePeriods;
    setState(() {
      _loadingPercent = true;
      _percentages = null;
      _percentFailure = null;
      _percentUnavailable = false;
    });
    try {
      final read = await widget.loadPercentages(periods);
      if (!mounted ||
          request != _percentRequest ||
          revision != widget.revision ||
          !identical(history, _read)) {
        return;
      }
      if (!sameFinancialContext(history.profile, read.profile) ||
          read.data == null) {
        setState(() {
          _reset();
          _failure = const PortfolioDisplayFailure(
            kind: PortfolioFailureKind.contextChanged,
          );
        });
        return;
      }
      setState(() {
        _percentages = read.data;
        _loadingPercent = false;
      });
    } catch (error) {
      if (!mounted ||
          request != _percentRequest ||
          revision != widget.revision ||
          !identical(history, _read)) {
        return;
      }
      final failure = PortfolioDisplayFailure.from(error);
      setState(() {
        if (failure.statusCode == 401 || failure.statusCode == 403) {
          _reset();
          _failure = failure;
        } else {
          _loadingPercent = false;
          _percentUnavailable =
              failure.statusCode == 404 ||
              failure.statusCode == 405 ||
              failure.statusCode == 501;
          _percentFailure = failure;
        }
      });
    }
  }

  void _changeView(PnlView value) {
    if (_view == value) return;
    setState(() {
      _view = value;
      if (_chartRange == PnlChartRange.calendar) _clearChartResult();
      if (value == PnlView.last30) _reference = _today;
      _selected = null;
      _percentages = null;
      _percentFailure = null;
      _percentUnavailable = false;
    });
    _loadVisibleValues();
  }

  void _navigate(int direction) {
    setState(() {
      if (_chartRange == PnlChartRange.calendar) _clearChartResult();
      _reference = DateTime.utc(
        _reference.year,
        _reference.month + direction * (_view == PnlView.monthly ? 12 : 1),
      );
      _selected = null;
      _percentages = null;
      _percentFailure = null;
      _percentUnavailable = false;
    });
    _loadVisibleValues();
  }

  void _changeUnit(bool value) {
    if (widget.presentation || _percent == value) return;
    setState(() {
      _percent = value;
      _selected = null;
      _percentRequest++;
      _dailyRequest++;
      _loadingDaily = false;
      _dailySeries = null;
      _dailyFailure = null;
      _loadingPercent = false;
      _percentages = null;
      _percentFailure = null;
      _percentUnavailable = false;
    });
    _loadVisibleValues();
  }

  /// Both charts consume the same authoritative monetary observations.
  /// A calendar percentage request never becomes a source of chart amounts.
  Future<void> _loadCharts({bool retry = false}) async {
    if (widget.presentation) return;
    final history = _read;
    if (!mounted || !widget.active || history == null || history.data == null) {
      return;
    }
    final interval = _wantedChartInterval;
    if (interval == null) {
      setState(_clearChartResult);
      return;
    }
    final calendarPeriod = _calendarDailyPeriod;
    final calendarAmounts = _calendarDailyAmounts;
    if (calendarPeriod != null &&
        calendarAmounts != null &&
        calendarPeriod.start == interval.start &&
        calendarPeriod.end == interval.end) {
      setState(() {
        _clearChartResult();
        _chartInterval = interval;
        _chartPoints = buildPnlChartPoints(interval, calendarAmounts);
      });
      return;
    }
    if (_legacyDaily) {
      setState(() {
        _clearChartResult();
        _chartInterval = interval;
        _chartUnsupported = true;
      });
      return;
    }
    // The calendar already owns this request and its retry UI.
    if (_chartRange == PnlChartRange.calendar && !_percent) {
      if (_loadingDaily) return;
      setState(() {
        _clearChartResult();
        _chartInterval = interval;
        _chartFailure = _dailyFailure;
      });
      return;
    }
    // Do not reload independent charts just because the calendar changed.
    if (!retry &&
        _chartInterval == interval &&
        (_chartLoading ||
            _chartPoints != null ||
            _chartUnsupported ||
            _chartFailure != null)) {
      return;
    }
    setState(() {
      _clearChartResult();
      _chartInterval = interval;
      _chartLoading = true;
    });
    final request = _chartRequest;
    final revision = widget.revision;
    bool current() =>
        mounted &&
        widget.active &&
        request == _chartRequest &&
        revision == widget.revision &&
        identical(history, _read) &&
        interval == _wantedChartInterval;
    try {
      final amounts = <DateTime, double?>{};
      // Sequential, bounded REST requests; each callback verifies context.
      // Never publish a partial result if a chunk fails or is superseded.
      for (final period in interval.requests) {
        if (!current()) return;
        final read = await widget.loadDaily(period);
        if (!current()) return;
        if (read.data == null ||
            !sameFinancialContext(history.profile, read.profile)) {
          setState(() {
            _reset();
            _failure = const PortfolioDisplayFailure(
              kind: PortfolioFailureKind.contextChanged,
            );
          });
          return;
        }
        amounts.addAll(read.data!);
      }
      if (!current()) return;
      setState(() {
        _chartPoints = buildPnlChartPoints(interval, amounts);
        _chartLoading = false;
      });
    } catch (error) {
      if (!current()) return;
      final failure = PortfolioDisplayFailure.from(error);
      setState(() {
        if (failure.statusCode == 401 ||
            failure.statusCode == 403 ||
            failure.kind == PortfolioFailureKind.identityChanged ||
            failure.kind == PortfolioFailureKind.contextChanged ||
            failure.kind == PortfolioFailureKind.readSuperseded) {
          _reset();
          _failure = failure;
        } else {
          _chartLoading = false;
          _chartUnsupported =
              failure.statusCode == 404 ||
              failure.statusCode == 405 ||
              failure.statusCode == 501;
          if (!_chartUnsupported) _chartFailure = failure;
        }
      });
    }
  }

  String _chartRangeLabel(AppLocalizations l10n, PnlChartRange range) =>
      switch (range) {
        PnlChartRange.calendar => l10n.pnlChartCalendar,
        PnlChartRange.oneMonth => l10n.pnlChartOneMonth,
        PnlChartRange.threeMonths => l10n.pnlChartThreeMonths,
        PnlChartRange.sixMonths => l10n.pnlChartSixMonths,
        PnlChartRange.ytd => l10n.rangeYearToDate,
        PnlChartRange.oneYear => l10n.rangeOneYear,
        PnlChartRange.max => l10n.rangeMaximum,
        PnlChartRange.custom => l10n.pnlChartCustom,
      };

  void _changeChartRange(PnlChartRange range) {
    if (_chartRange == range) return;
    final previous = _wantedChartInterval;
    setState(() {
      _chartRange = range;
      _clearChartResult();
      if (range == PnlChartRange.custom && _customStart == null) {
        _customStart = previous?.start ?? _series?.firstHistoricalDate;
        _customEnd = previous?.end ?? _today;
      }
    });
    _loadCharts();
  }

  Future<void> _pickChartDate({required bool start}) async {
    final inception = _series?.firstHistoricalDate;
    if (inception == null || inception.isAfter(_today)) return;
    final revision = widget.revision;
    final history = _read;
    final first = !start && _customStart != null ? _customStart! : inception;
    final last = start && _customEnd != null ? _customEnd! : _today;
    if (first.isAfter(last) ||
        first.isBefore(inception) ||
        last.isAfter(_today)) {
      // A context change may have made saved custom bounds invalid.
      setState(() {
        _clearChartResult();
        _customStart = inception;
        _customEnd = _today;
      });
      await _loadCharts();
      return;
    }
    var initial = (start ? _customStart : _customEnd) ?? (start ? first : last);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null ||
        !mounted ||
        revision != widget.revision ||
        !identical(history, _read) ||
        _chartRange != PnlChartRange.custom) {
      return;
    }
    final date = DateTime.utc(picked.year, picked.month, picked.day);
    setState(() {
      _clearChartResult();
      if (start) {
        _customStart = date;
      } else {
        _customEnd = date;
      }
    });
    await _loadCharts();
  }

  Widget _buildCharts(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = DisplayFormat.of(context);
    final interval = _wantedChartInterval;
    final matching = interval != null && interval == _chartInterval;
    final points = matching ? _chartPoints : null;
    final calendarOwnsError =
        _chartRange == PnlChartRange.calendar && !_percent;
    final busy =
        (_chartLoading && matching) ||
        (calendarOwnsError && _loadingDaily) ||
        (!matching && _loadingValues);
    return Column(
      key: const ValueKey('pnl-charts'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.pnlChartTitle, style: theme.textTheme.titleLarge),
        Text(l10n.pnlWholePortfolio, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        InputDecorator(
          decoration: InputDecoration(
            labelText: l10n.pnlChartPeriod,
            border: const OutlineInputBorder(),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<PnlChartRange>(
              key: const ValueKey('pnl-chart-range'),
              isExpanded: true,
              isDense: true,
              value: _chartRange,
              items: [
                for (final range in PnlChartRange.values)
                  DropdownMenuItem(
                    value: range,
                    child: Text(_chartRangeLabel(l10n, range)),
                  ),
              ],
              onChanged: (range) {
                if (range != null) _changeChartRange(range);
              },
            ),
          ),
        ),
        if (_chartRange == PnlChartRange.custom)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              OutlinedButton(
                key: const ValueKey('pnl-chart-from'),
                onPressed: () => _pickChartDate(start: true),
                child: Text(
                  '${l10n.pnlChartFrom}: ${format.date(_customStart)}',
                ),
              ),
              OutlinedButton(
                key: const ValueKey('pnl-chart-to'),
                onPressed: () => _pickChartDate(start: false),
                child: Text('${l10n.pnlChartTo}: ${format.date(_customEnd)}'),
              ),
            ],
          ),
        if (interval != null) ...[
          const SizedBox(height: 4),
          Text(
            '${format.date(interval.start)} – ${format.date(interval.end)}',
            key: const ValueKey('pnl-chart-interval'),
            style: theme.textTheme.bodySmall,
          ),
          if (_chartRange == PnlChartRange.calendar && _view == PnlView.weekly)
            Text(l10n.pnlChartFullWeeks, style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: 8),
        if (interval == null)
          Text(
            _chartRange == PnlChartRange.custom
                ? l10n.pnlChartInvalid
                : l10n.pnlChartUnavailable,
          )
        else if (busy)
          const Center(child: CircularProgressIndicator())
        else if (matching && _chartUnsupported)
          Text(l10n.pnlChartUnsupported)
        else if (matching && _chartFailure != null) ...[
          Text(_chartFailure!.message(l10n, history: true)),
          if (!calendarOwnsError)
            OutlinedButton(
              onPressed: () => _loadCharts(retry: true),
              child: Text(l10n.commonRetry),
            ),
        ] else if (points == null || points.isEmpty)
          Text(l10n.pnlChartUnavailable)
        else ...[
          PortfolioPnlChart(
            key: const ValueKey('pnl-chart-daily'),
            points: points,
            currency: _read!.baseCurrency!,
            cumulative: false,
          ),
          PortfolioPnlChart(
            key: const ValueKey('pnl-chart-cumulative'),
            points: points,
            currency: _read!.baseCurrency!,
            cumulative: true,
          ),
          if (points.any((point) => point.daily == null))
            Text(l10n.pnlChartGap, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }

  double? _value(PnlPeriod period) {
    final elapsed = _calendar.elapsed(period);
    if (elapsed == null) return null;
    if (_percent) return _percentages?[elapsed];
    if (_legacyDaily) {
      return _read?.data?.hasErrors == true
          ? null
          : _series?.amount(period, _today);
    }
    return _dailySeries?.amount(period, _today);
  }

  String _format(BuildContext context, double? value, {bool compact = false}) {
    if (value == null) return '—';
    final format = DisplayFormat.of(context);
    final sign = value > 0 ? '+' : '';
    if (compact && !_percent && value.abs() >= 10000) {
      return '$sign${NumberFormat.compact(locale: format.name).format(value)}';
    }
    if (_percent) return '$sign${format.percent(value / 100)}';
    final currency = _read?.baseCurrency;
    var money = format.money(value, currency);
    // Keep the correct currency-specific precision even in compact cells.
    if (compact && currency != null && money.endsWith(' $currency')) {
      money = money.substring(0, money.length - currency.length - 1);
    }
    return '$sign$money';
  }

  // Use the entire cell width. Fit the formatted value, never truncate
  // its sign or digits. Large currency amounts can use compact notation.
  Widget _cellValue(
    BuildContext context,
    double? value,
    Color color, {
    required bool daily,
  }) {
    final theme = Theme.of(context);
    return SizedBox(
      width: double.infinity,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _format(context, value, compact: true),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.visible,
          style: theme.textTheme.labelSmall?.copyWith(
            color: color,
            fontSize: daily ? 12 : 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  String _dateRange(BuildContext context, PnlPeriod period) {
    final format = DisplayFormat.of(context);
    final start = format.date(period.start);
    return period.start == period.end
        ? start
        : '$start – ${format.date(period.end)}';
  }

  String _label(BuildContext context, PnlView view) {
    final l10n = AppLocalizations.of(context)!;
    return switch (view) {
      PnlView.daily => l10n.pnlDaily,
      PnlView.weekly => l10n.pnlWeekly,
      PnlView.monthly => l10n.pnlMonthly,
      PnlView.last30 => l10n.pnlLast30,
    };
  }

  Widget _cell(BuildContext context, PnlCell cell) {
    final theme = Theme.of(context);
    final format = DisplayFormat.of(context);
    final value = cell.outside ? null : _value(cell.period);
    final daily = _view == PnlView.daily || _view == PnlView.last30;
    final label = daily
        ? NumberFormat.decimalPattern(format.name).format(cell.period.start.day)
        : _view == PnlView.monthly
        ? DateFormat.MMM(format.name).format(cell.period.start)
        : _dateRange(context, cell.period);
    final positive = theme.brightness == Brightness.dark
        ? const Color(0xFF81C995)
        : const Color(0xFF176B36);
    final negative = theme.colorScheme.error;
    final color = value == null || value == 0
        ? theme.colorScheme.onSurfaceVariant
        : value > 0
        ? positive
        : negative;
    final background = value == null || value == 0
        ? theme.colorScheme.surfaceContainerHighest
        : color.withValues(alpha: .13);
    final selected = _selected == cell.period;
    final disabled = cell.outside || cell.period.start.isAfter(_today);
    return Semantics(
      label: '${_dateRange(context, cell.period)}: ${_format(context, value)}',
      button: !disabled,
      selected: selected,
      onTap: disabled ? null : () => setState(() => _selected = cell.period),
      child: ExcludeSemantics(
        child: InkWell(
          key: ValueKey('pnl-cell-${pnlKey(cell.period.start)}'),
          borderRadius: BorderRadius.circular(8),
          onTap: disabled
              ? null
              : () => setState(() => _selected = cell.period),
          child: Container(
            constraints: const BoxConstraints(minHeight: 55),
            padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 6),
            decoration: BoxDecoration(
              color: cell.outside ? theme.colorScheme.surface : background,
              borderRadius: BorderRadius.circular(8),
              border: selected
                  ? Border.all(color: theme.colorScheme.primary)
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: daily ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall,
                ),
                const SizedBox(height: 4),
                _cellValue(context, value, color, daily: daily),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, PnlCalendar calendar) {
    final daily = _view == PnlView.daily || _view == PnlView.last30;
    final columns = daily
        ? 7
        : _view == PnlView.monthly
        ? 3
        : 1;
    final cells = calendar.cells;
    final format = DisplayFormat.of(context);
    return Column(
      children: [
        if (daily)
          Row(
            children: [
              for (var index = 0; index < 7; index++)
                Expanded(
                  child: Text(
                    DateFormat.E(format.name)
                        .format(DateTime.utc(2024, 1, 1 + index)),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
            ],
          ),
        for (var index = 0; index < cells.length; index += columns)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var column = 0; column < columns; column++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: daily ? 1 : 2),
                      child: index + column < cells.length
                          ? _cell(context, cells[index + column])
                          : const SizedBox.shrink(),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = DisplayFormat.of(context);
    final history = _read?.data;
    final calendar = _calendar;
    final title = _view == PnlView.last30
        ? _dateRange(context, calendar.period)
        : _view == PnlView.monthly
        ? DateFormat.y(format.name).format(calendar.reference)
        : DateFormat.yMMMM(format.name).format(calendar.reference);
    final next = _view == PnlView.monthly
        ? DateTime.utc(_reference.year + 1)
        : DateTime.utc(_reference.year, _reference.month + 1);
    final inception = _series?.firstHistoricalDate;
    final canGoBack =
        inception == null || calendar.period.start.isAfter(inception);
    final showCalendar = history != null && history.points.isNotEmpty;
    return RefreshIndicator(
      key: const ValueKey('pnl-pull-refresh'),
      onRefresh: _reload,
      child: ListView(
        key: const ValueKey('pnl-page'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
        children: [
          Text(l10n.pnlTitle, style: theme.textTheme.titleLarge),
          Text(l10n.pnlWholePortfolio, style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          if (_failure != null) ...[
            Text(_failure!.message(l10n, history: true)),
            OutlinedButton(onPressed: _reload, child: Text(l10n.commonRetry)),
          ] else if (_loading || _read == null)
            const Center(child: CircularProgressIndicator())
          else if (history == null)
            Text(l10n.pnlRestricted)
          else if (history.points.isEmpty)
            Text(l10n.pnlNoHistory),
          if (showCalendar) ...[
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final view in PnlView.values)
                  ChoiceChip(
                    key: ValueKey('pnl-view-${view.name}'),
                    label: Text(_label(context, view)),
                    selected: _view == view,
                    onSelected: _loadingValues
                        ? null
                        : (_) => _changeView(view),
                  ),
              ],
            ),
            if (!widget.presentation)
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    key: const ValueKey('pnl-unit-money'),
                    label: Text(_read!.baseCurrency!),
                    selected: !_percent,
                    onSelected: _loadingValues
                        ? null
                        : (_) => _changeUnit(false),
                  ),
                  ChoiceChip(
                    key: const ValueKey('pnl-unit-percent'),
                    label: const Text('%'),
                    selected: _percent,
                    onSelected: _loadingValues
                        ? null
                        : (_) => _changeUnit(true),
                  ),
                ],
              ),
            if (_view == PnlView.last30)
              Center(child: Text(title, style: theme.textTheme.titleMedium))
            else
              Row(
                children: [
                  IconButton(
                    key: const ValueKey('pnl-previous'),
                    tooltip: l10n.pnlPrevious,
                    onPressed: _loadingValues || !canGoBack
                        ? null
                        : () => _navigate(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('pnl-next'),
                    tooltip: l10n.pnlNext,
                    onPressed: _loadingValues || next.isAfter(_today)
                        ? null
                        : () => _navigate(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            if (_loadingValues)
              const Center(child: CircularProgressIndicator())
            else if (!_percent && _dailyFailure != null) ...[
              Text(_dailyFailure!.message(l10n, history: true)),
              OutlinedButton(
                onPressed: _loadVisibleValues,
                child: Text(l10n.commonRetry),
              ),
            ] else if (!_percent &&
                _legacyDaily &&
                _read?.data?.hasErrors == true)
              Text(l10n.pnlIncomplete)
            else if (_percentFailure != null) ...[
              Text(
                _percentUnavailable
                    ? l10n.pnlPercentUnsupported
                    : _percentFailure!.message(l10n, history: true),
              ),
              if (!_percentUnavailable)
                OutlinedButton(
                  onPressed: _loadVisibleValues,
                  child: Text(l10n.commonRetry),
                ),
            ] else ...[
              _grid(context, calendar),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.pnlPeriodTotal),
                trailing: Text(
                  _format(context, _value(calendar.period)),
                  key: const ValueKey('pnl-total'),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (_selected != null)
                Card(
                  key: const ValueKey('pnl-cell-detail'),
                  child: ListTile(
                    title: Text(_dateRange(context, _selected!)),
                    subtitle: Text(_format(context, _value(_selected!))),
                    trailing: IconButton(
                      tooltip: l10n.commonCancel,
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _selected = null),
                    ),
                  ),
                ),
              if (!_percent &&
                  (_legacyDaily ? _series : _dailySeries)?.isEmpty == true)
                Text(l10n.chartNoMonetaryHistory),
            ],
            if (_percent)
              Text(l10n.pnlPercentNote, style: theme.textTheme.bodySmall),
            Text(l10n.pnlMissingNote, style: theme.textTheme.bodySmall),
            if (!widget.presentation) ...[
              const SizedBox(height: 32),
              _buildCharts(context),
            ],
          ],
        ],
      ),
    );
  }
}
