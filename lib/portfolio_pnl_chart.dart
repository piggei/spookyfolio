import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:material_ui/material_ui.dart';

import 'chart_style.dart';
import 'display_format.dart';
import 'l10n/generated/app_localizations.dart';
import 'portfolio_pnl_chart_data.dart';

class PortfolioPnlChart extends StatefulWidget {
  const PortfolioPnlChart({
    super.key,
    required this.points,
    required this.currency,
    required this.cumulative,
  });
  final List<PnlChartPoint> points;
  final String currency;
  final bool cumulative;

  @override
  State<PortfolioPnlChart> createState() => _PortfolioPnlChartState();
}

class _PortfolioPnlChartState extends State<PortfolioPnlChart> {
  int? _selected;
  @override
  void didUpdateWidget(covariant PortfolioPnlChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.points, widget.points)) _selected = null;
  }

  double? _value(PnlChartPoint point) =>
      widget.cumulative ? point.cumulative : point.daily;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final format = DisplayFormat.of(context);
    final points = widget.points;
    if (points.isEmpty) return const SizedBox.shrink();
    final index = _selected ?? points.length - 1;
    final point = points[index];
    final value = _value(point);
    final dark = theme.brightness == Brightness.dark;
    final gain = dark ? const Color(0xFF81C995) : const Color(0xFF176B36);
    final loss = theme.colorScheme.error;
    final neutral = theme.colorScheme.onSurfaceVariant;
    final label = widget.cumulative
        ? l10n.pnlChartCumulative
        : l10n.pnlChartDaily;
    final amount =
        '${value != null && value > 0 ? '+' : ''}${format.money(value, widget.currency)}';
    void select(double x, double width) {
      final step =
          math.max(1.0, width - _PnlPainter.left - _PnlPainter.right) /
          points.length;
      final next = ((x - _PnlPainter.left) / step)
          .floor()
          .clamp(0, points.length - 1)
          .toInt();
      if (_selected != next) setState(() => _selected = next);
    }

    void move(int delta) {
      setState(
        () => _selected = (index + delta).clamp(0, points.length - 1).toInt(),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: theme.textTheme.titleMedium),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        amount,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: value == null || value == 0
                              ? neutral
                              : value > 0
                              ? gain
                              : loss,
                        ),
                      ),
                      Text(
                        format.date(point.date),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.pnlPrevious,
                  onPressed: index > 0 ? () => move(-1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: l10n.pnlNext,
                  onPressed: index < points.length - 1 ? () => move(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, constraints) => Semantics(
                label: '$label, ${format.date(point.date)}, $amount',
                image: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) =>
                      select(d.localPosition.dx, constraints.maxWidth),
                  onHorizontalDragUpdate: (d) =>
                      select(d.localPosition.dx, constraints.maxWidth),
                  child: CustomPaint(
                    size: const Size(double.infinity, 214),
                    painter: _PnlPainter(
                      points: points,
                      cumulative: widget.cumulative,
                      selected: _selected,
                      gain: gain,
                      loss: loss,
                      neutral: neutral,
                      grid: theme.colorScheme.outlineVariant,
                      locale: format.name,
                      currency: widget.currency,
                      direction: Directionality.of(context),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PnlPainter extends CustomPainter {
  const _PnlPainter({
    required this.points,
    required this.cumulative,
    required this.selected,
    required this.gain,
    required this.loss,
    required this.neutral,
    required this.grid,
    required this.locale,
    required this.currency,
    required this.direction,
  });
  static const left = 62.0, right = 8.0;
  final List<PnlChartPoint> points;
  final bool cumulative;
  final int? selected;
  final Color gain, loss, neutral, grid;
  final String locale, currency;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= left + right || size.height <= 36 || points.isEmpty) {
      return;
    }
    final rect = Rect.fromLTRB(left, 8, size.width - right, size.height - 30);
    final values = points
        .map((p) => cumulative ? p.cumulative : p.daily)
        .toList();
    var min = 0.0, max = 0.0;
    for (final v in values.whereType<double>()) {
      min = math.min(min, v);
      max = math.max(max, v);
    }
    if (min == max) {
      min = -1;
      max = 1;
    }
    // Normalize before subtraction to avoid an overflowing range.
    final scale = math.max(min.abs(), max.abs());
    final low = min / scale, high = max / scale;
    double y(double value) =>
        rect.bottom - ((value / scale - low) / (high - low)) * rect.height;
    final step = rect.width / values.length;
    double x(int index) => rect.left + (index + .5) * step;
    final zero = y(0);
    final paint = Paint()..strokeWidth = ChartStyle.gridWidth;
    final numbers = NumberFormat.compact(locale: locale);
    void text(
      String label,
      double x,
      double y, {
      bool rightAlign = false,
      double maxWidth = 56,
    }) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: neutral, fontSize: 10),
        ),
        textDirection: direction,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth);
      tp.paint(
        canvas,
        Offset(rightAlign ? x - tp.width : x, y - tp.height / 2),
      );
      tp.dispose();
    }

    for (var i = 0; i <= 4; i++) {
      final v = (low + (high - low) * i / 4) * scale;
      final py = y(v);
      canvas.drawLine(
        Offset(rect.left, py),
        Offset(rect.right, py),
        paint..color = grid,
      );
      text(numbers.format(v), rect.left - 4, py, rightAlign: true);
    }
    canvas.drawLine(
      Offset(rect.left, zero),
      Offset(rect.right, zero),
      paint..color = neutral,
    );
    canvas.save();
    canvas.clipRect(rect.inflate(3));
    if (!cumulative) {
      for (var i = 0; i < values.length; i++) {
        final v = values[i];
        final px = x(i);
        if (v == null) {
          canvas.drawLine(
            Offset(px - 2, zero - 2),
            Offset(px + 2, zero + 2),
            paint..color = neutral,
          );
          canvas.drawLine(
            Offset(px - 2, zero + 2),
            Offset(px + 2, zero - 2),
            paint,
          );
        } else if (v == 0) {
          canvas.drawCircle(
            Offset(px, zero),
            math.min(2.0, step / 2),
            paint..color = neutral,
          );
        } else {
          final py = y(v);
          final half = step * .4;
          canvas.drawRect(
            Rect.fromLTRB(
              px - half,
              math.min(py, zero),
              px + half,
              math.max(py, zero),
            ),
            paint..color = v > 0 ? gain : loss,
          );
        }
      }
    } else {
      void segment(Offset a, Offset b, Color color) {
        final area = Path()
          ..moveTo(a.dx, zero)
          ..lineTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..lineTo(b.dx, zero)
          ..close();
        canvas.drawPath(area, Paint()..color = color.withValues(alpha: .13));
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = color
            ..strokeWidth = ChartStyle.lineWidth,
        );
      }

      for (var i = 0; i < values.length; i++) {
        final v = values[i];
        if (v == null) continue;
        final a = Offset(x(i), y(v));
        final next = i + 1 < values.length ? values[i + 1] : null;
        final previous = i > 0 ? values[i - 1] : null;
        if (previous == null && next == null) {
          canvas.drawCircle(a, 2.5, Paint()..color = v < 0 ? loss : gain);
        }
        if (next == null) continue;
        final b = Offset(x(i + 1), y(next));
        if ((v < 0 && next > 0) || (v > 0 && next < 0)) {
          final crossing = Offset(
            a.dx + (b.dx - a.dx) * ((zero - a.dy) / (b.dy - a.dy)),
            zero,
          );
          segment(a, crossing, v < 0 ? loss : gain);
          segment(crossing, b, next < 0 ? loss : gain);
        } else {
          segment(a, b, v < 0 || next < 0 ? loss : gain);
        }
      }
    }
    if (selected != null) {
      final px = x(selected!);
      canvas.drawLine(
        Offset(px, rect.top),
        Offset(px, rect.bottom),
        paint
          ..color = neutral
          ..strokeWidth = ChartStyle.cursorWidth,
      );
    }
    canvas.restore();
    final count = math.min(
      points.length,
      math.max(1, (rect.width / 70).floor()),
    );
    final dates = points.first.date.year == points.last.date.year
        ? DateFormat.Md(locale)
        : DateFormat.yMd(locale);
    for (var i = 0; i < count; i++) {
      final index = count == 1
          ? points.length - 1
          : (i * (points.length - 1) / (count - 1)).round();
      final px = (x(index) - 30)
          .clamp(rect.left, math.max(rect.left, rect.right - 60))
          .toDouble();
      text(
        dates.format(points[index].date),
        px,
        rect.bottom + 16,
        maxWidth: 60,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PnlPainter old) =>
      !identical(points, old.points) ||
      cumulative != old.cumulative ||
      selected != old.selected ||
      gain != old.gain ||
      loss != old.loss ||
      neutral != old.neutral ||
      grid != old.grid ||
      locale != old.locale ||
      currency != old.currency ||
      direction != old.direction;
}
