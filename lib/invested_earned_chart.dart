import 'chart_style.dart';
import 'l10n/generated/app_localizations.dart';
import 'display_format.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'portfolio_client.dart';
import 'portfolio_evolution.dart';

/// Plots monetary channels or server-normalized presentation channels.
class InteractiveInvestedEarnedChart extends StatefulWidget {
  const InteractiveInvestedEarnedChart({
    super.key,
    required this.history,
    required this.baseCurrency,
    this.contextRevision,
    this.presentation = false,
  });

  final PortfolioHistory history;
  final String? baseCurrency;
  final Object? contextRevision;
  final bool presentation;

  @override
  State<InteractiveInvestedEarnedChart> createState() =>
      _InteractiveInvestedEarnedChartState();
}

class _InteractiveInvestedEarnedChartState
    extends State<InteractiveInvestedEarnedChart> {
  late PortfolioEvolution _evolution;
  late List<PortfolioEvolutionPoint> _points;
  int? _selected;

  void _readHistory() {
    _evolution = PortfolioEvolution.fromHistory(
      widget.history,
      baseCurrency: widget.baseCurrency,
    );
    _points = [..._evolution.points]..sort((a, b) => a.date.compareTo(b.date));
    _selected = null;
  }

  @override
  void initState() {
    super.initState();
    _readHistory();
  }

  @override
  void didUpdateWidget(covariant InteractiveInvestedEarnedChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.history, oldWidget.history) ||
        widget.baseCurrency != oldWidget.baseCurrency ||
        widget.contextRevision != oldWidget.contextRevision) {
      _readHistory();
    }
  }

  void _select(double x, double width) {
    if (_points.isEmpty) return;
    final fraction = ((x - _inset) / math.max(1, width - 2 * _inset)).clamp(
      0.0,
      1.0,
    );
    var closest = 0;
    var distance = double.infinity;
    for (var i = 0; i < _points.length; i++) {
      final candidate = (_position(_points, i) - fraction).abs();
      if (candidate < distance) {
        closest = i;
        distance = candidate;
      }
    }
    setState(() => _selected = closest);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final currency = _evolution.baseCurrency;
    final validCurrency =
        currency != null && RegExp(r'^[A-Z]{3}$').hasMatch(currency);
    final hasMoney = _points.any(
      (p) => p.investedCapital != null || p.portfolioValue != null,
    );
    final normalized = widget.presentation && !hasMoney;
    final hasNormalized = _points.any(
      (p) =>
          p.normalizedInvestedCapital != null ||
          p.normalizedPortfolioValue != null,
    );
    final selected = _points.isEmpty
        ? null
        : _points[_selected ?? _points.length - 1];
    String money(double? value) {
      if (value == null) {
        return AppLocalizations.of(context)!.commonNotAvailable;
      }
      final format = DisplayFormat.of(context);
      if (validCurrency) return format.money(value, currency);
      return '${format.money(value, null)} (${AppLocalizations.of(context)!.chartCurrencyMissing})';
    }

    Widget legend(String label, Color color, IconData icon) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 6),
        Flexible(child: Text(label)),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            legend(
              AppLocalizations.of(context)!.chartInvestedCapital,
              scheme.primary,
              Icons.circle,
            ),
            legend(
              AppLocalizations.of(context)!.portfolioValue,
              scheme.tertiary,
              Icons.square,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!widget.presentation)
          Text(
            validCurrency
                ? '${AppLocalizations.of(context)!.settingsBaseCurrency}: $currency'
                : AppLocalizations.of(context)!.chartBaseCurrencyUnavailable,
          ),
        if (_evolution.hasErrors)
          Text(AppLocalizations.of(context)!.chartIncompleteHistory),
        if (_points.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(AppLocalizations.of(context)!.chartNoMonetaryHistory),
          )
        else ...[
          if (!hasMoney && !(normalized && hasNormalized))
            Text(AppLocalizations.of(context)!.chartMonetaryAccess)
          else if (!normalized && !_evolution.hasCompleteMonetarySeries)
            Text(AppLocalizations.of(context)!.chartMonetaryGaps),
          LayoutBuilder(
            builder: (context, constraints) => Semantics(
              label: AppLocalizations.of(context)!.chartMonetarySemantics,
              child: GestureDetector(
                key: const ValueKey('invested-earned-plot'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    _select(d.localPosition.dx, constraints.maxWidth),
                onHorizontalDragStart: (d) =>
                    _select(d.localPosition.dx, constraints.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _select(d.localPosition.dx, constraints.maxWidth),
                child: SizedBox(
                  height: 220,
                  child: CustomPaint(
                    painter: _MonetaryPainter(
                      points: _points,
                      normalized: normalized,
                      selected: _selected ?? _points.length - 1,
                      investedColor: scheme.primary,
                      valueColor: scheme.tertiary,
                      gridColor: scheme.outlineVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(DisplayFormat.of(context).date(_points.first.date)),
              if (_points.length > 1)
                Text(DisplayFormat.of(context).date(_points.last.date)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(AppLocalizations.of(context)!.chartSelectDate),
              Text(
                DisplayFormat.of(context).date(selected!.date),
                key: const ValueKey('evolution-selected-date'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!widget.presentation)
            Text(
              AppLocalizations.of(context)!
                  .chartSelectedInvested(money(selected.investedCapital)),
              key: const ValueKey('evolution-selected-invested'),
            ),
          if (!widget.presentation)
            Text(
              AppLocalizations.of(context)!
                  .chartSelectedValue(money(selected.portfolioValue)),
              key: const ValueKey('evolution-selected-value'),
            ),
        ],
      ],
    );
  }
}

const _inset = 12.0;

double _position(List<PortfolioEvolutionPoint> points, int index) {
  if (points.length == 1) return 0.5;
  final first = points.first.date.millisecondsSinceEpoch;
  final duration = points.last.date.millisecondsSinceEpoch - first;
  return duration == 0
      ? index / (points.length - 1)
      : (points[index].date.millisecondsSinceEpoch - first) / duration;
}

class _MonetaryPainter extends CustomPainter {
  const _MonetaryPainter({
    required this.points,
    required this.normalized,
    required this.selected,
    required this.investedColor,
    required this.valueColor,
    required this.gridColor,
  });

  final List<PortfolioEvolutionPoint> points;
  final bool normalized;
  final int selected;
  final Color investedColor;
  final Color valueColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 * _inset) return;
    double? invested(PortfolioEvolutionPoint point) =>
        normalized ? point.normalizedInvestedCapital : point.investedCapital;
    double? value(PortfolioEvolutionPoint point) =>
        normalized ? point.normalizedPortfolioValue : point.portfolioValue;

    final values = [
      for (final p in points) ...[?invested(p), ?value(p)],
    ];
    if (values.isEmpty) return;
    // Scale before finding bounds so even extreme finite monetary values cannot
    // overflow the chart geometry. Original amounts are retained for inspection.
    final scale = math.max(1.0, values.map((v) => v.abs()).reduce(math.max));
    final low = math.min(0.0, values.reduce(math.min) / scale);
    final high = math.max(0.0, values.reduce(math.max) / scale);
    final span = high == low ? 1.0 : high - low;
    final plotHeight = size.height - 2 * _inset;
    double x(int i) =>
        _inset + (size.width - 2 * _inset) * _position(points, i);
    double y(double v) =>
        _inset + plotHeight * (0.05 + 0.9 * (high - v / scale) / span);

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = ChartStyle.gridWidth;
    for (var i = 0; i <= 4; i++) {
      final yy = _inset + plotHeight * i / 4;
      canvas.drawLine(
        Offset(_inset, yy),
        Offset(size.width - _inset, yy),
        grid,
      );
    }
    canvas.drawLine(
      Offset(x(selected), _inset),
      Offset(x(selected), size.height - _inset),
      Paint()
        ..color = gridColor
        ..strokeWidth = ChartStyle.cursorWidth,
    );

    void series(
      double? Function(PortfolioEvolutionPoint) amount,
      Color color, {
      required bool square,
    }) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = ChartStyle.lineWidth
        ..strokeCap = StrokeCap.round;
      Offset? previous;
      for (var i = 0; i < points.length; i++) {
        final value = amount(points[i]);
        if (value == null) {
          previous = null;
          continue;
        }
        final current = Offset(x(i), y(value));
        if (previous != null) canvas.drawLine(previous, current, paint);
        // Draw markers only for the selected observation.
        // Long histories must remain readable without thousands of symbols.
        if (i == selected) {
          const radius = 5.0;
          if (square) {
            canvas.drawRect(
              Rect.fromCircle(center: current, radius: radius),
              paint,
            );
          } else {
            canvas.drawCircle(current, radius, paint);
          }
        }
        previous = current;
      }
    }

    series(invested, investedColor, square: false);
    series(value, valueColor, square: true);
  }

  @override
  bool shouldRepaint(covariant _MonetaryPainter oldDelegate) =>
      points != oldDelegate.points ||
      normalized != oldDelegate.normalized ||
      selected != oldDelegate.selected ||
      investedColor != oldDelegate.investedColor ||
      valueColor != oldDelegate.valueColor ||
      gridColor != oldDelegate.gridColor;
}
