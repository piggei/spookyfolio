import 'chart_style.dart';
import 'l10n/generated/app_localizations.dart';
import 'display_format.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'holding_detail.dart';
import 'portfolio_client.dart';

/// All data here come from the already-loaded portfolio details response.
class HoldingsPage extends StatelessWidget {
  const HoldingsPage({
    super.key,
    required this.holdings,
    required this.baseCurrency,
    required this.serverUrl,
    required this.jwt,
    this.accountFiltered = false,
    this.presentation = false,
    this.financialProfile,
    this.client,
    this.onRefresh,
  });

  final GhostfolioProfile? financialProfile;
  final List<PortfolioHolding> holdings;
  final String baseCurrency;
  final String serverUrl;
  final String jwt;
  final bool accountFiltered;
  final bool presentation;
  final PortfolioClient? client;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final restricted =
        presentation || financialProfile?.isRestrictedView == true;
    final sorted = [...holdings]
      ..sort((a, b) => (b.allocation ?? -1).compareTo(a.allocation ?? -1));
    final list = ListView(
      key: const ValueKey('holdings-page'),
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(
          AppLocalizations.of(context)!.holdingsCount(sorted.length),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        if (accountFiltered)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              AppLocalizations.of(context)!.holdingAccountViewUnavailable,
            ),
          ),
        if (sorted.isEmpty) Text(AppLocalizations.of(context)!.holdingEmpty),
        for (final holding in sorted)
          Card(
            child: ListTile(
              key: ValueKey('holding-${holding.symbol}'),
              isThreeLine: true,
              title: Text(holding.name),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(holding.symbol),
                  Text(
                    AppLocalizations.of(context)!.holdingAllocationValue(
                      _percent(context, holding.allocation),
                    ),
                  ),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        restricted
                            ? '••••••'
                            : _money(context, holding.value, baseCurrency),
                      ),
                      Text(
                        _percent(context, holding.netPerformancePercent),
                        style: TextStyle(
                          color: holdingReturnColor(
                            Theme.of(context).colorScheme,
                            holding.netPerformancePercent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  if (!accountFiltered)
                    const Icon(Icons.chevron_right, size: 20),
                ],
              ),
              onTap: accountFiltered
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => restricted
                            ? _PresentationHoldingDetail(holding: holding)
                            : HoldingDetailPage(
                                holding: holding,
                                financialProfile: financialProfile,
                                baseCurrency: baseCurrency,
                                serverUrl: serverUrl,
                                jwt: jwt,
                                client: client,
                              ),
                      ),
                    ),
            ),
          ),
        if (sorted.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            AppLocalizations.of(context)!.holdingAllocation,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          AllocationDonut(holdings: sorted),
        ],
      ],
    );

    final refresh = onRefresh;
    if (refresh == null) return list;

    return RefreshIndicator(
      key: const ValueKey('holdings-pull-refresh'),
      onRefresh: refresh,
      child: list,
    );
  }
}

class _PresentationHoldingDetail extends StatelessWidget {
  const _PresentationHoldingDetail({required this.holding});

  final PortfolioHolding holding;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(holding.name)),
      body: ListView(
        key: const ValueKey('presentation-holding-detail'),
        padding: const EdgeInsets.all(16),
        children: [
          Text(holding.symbol),
          ListTile(
            title: Text(l10n.holdingAllocation),
            trailing: Text(_percent(context, holding.allocation)),
          ),
          ListTile(
            title: Text(l10n.portfolioReturnFx),
            trailing: Text(_percent(context, holding.netPerformancePercent)),
          ),
          ListTile(
            title: Text(l10n.portfolioValue),
            trailing: const Text('••••••'),
          ),
          ListTile(
            title: Text(l10n.financialQuantity),
            trailing: const Text('••••••'),
          ),
        ],
      ),
    );
  }
}

class AllocationDonut extends StatelessWidget {
  const AllocationDonut({super.key, required this.holdings});
  final List<PortfolioHolding> holdings;

  @override
  Widget build(BuildContext context) {
    final valid = holdings
        .where(
          (h) =>
              h.allocation != null &&
              h.allocation!.isFinite &&
              h.allocation! > 0,
        )
        .toList();
    final sum = valid.fold<double>(0, (total, h) => total + h.allocation!);
    // Ghostfolio returns fractions, not percentage points. Avoid distorting
    // allocations: we deliberately do not normalize to 100%.
    final complete =
        holdings.every((h) => h.allocation != null) &&
        sum >= 0.995 &&
        sum <= 1.005;
    if (valid.isEmpty || sum > 1.005) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(AppLocalizations.of(context)!.holdingAllocationInvalid),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    // Assign colors in the same order used by the painter.
    bool isCash(PortfolioHolding holding) =>
        holding.symbol == holding.name &&
        RegExp(r'^[A-Z]{3}$').hasMatch(holding.symbol);

    final cashColor = scheme.brightness == Brightness.dark
        ? const Color(0xFF8F98A7)
        : const Color(0xFF64748B);

    final remainder = math.max(0.0, 1 - sum);
    final hasRemainder = remainder > 0.000001;

    final allColors = ChartStyle.assignDonutColors(
      [
        for (final holding in valid)
          '${holding.dataSource ?? ''}:${holding.symbol}',
        if (hasRemainder) '',
      ],
      neutralColors: {
        for (var i = 0; i < valid.length; i++)
          if (isCash(valid[i])) i: cashColor,
        if (hasRemainder) valid.length: scheme.surfaceContainerHighest,
      },
    );

    final colors = allColors.take(valid.length).toList();
    final remainderColor = hasRemainder
        ? allColors.last
        : scheme.surfaceContainerHighest;

    return Column(
      children: [
        Semantics(
          label: AppLocalizations.of(context)!.chartPortfolioAllocation,
          child: SizedBox(
            width: ChartStyle.donutSize,
            height: ChartStyle.donutSize,
            child: CustomPaint(
              painter: _DonutPainter(
                values: valid.map((h) => h.allocation!).toList(),
                colors: colors,
                remainder: remainder,
                remainderColor: remainderColor,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < valid.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: colors[i],
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    valid[i].name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(_percent(context, valid[i].allocation)),
              ],
            ),
          ),
        if (!complete) ...[
          const SizedBox(height: 10),
          Text(
            AppLocalizations.of(context)!.holdingAllocationIncomplete,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.values,
    required this.colors,
    required this.remainder,
    required this.remainderColor,
  });

  final List<double> values;
  final List<Color> colors;
  final double remainder;
  final Color remainderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius =
        math.min(size.width, size.height) * ChartStyle.donutRadiusFactor;
    final stroke =
        math.min(size.width, size.height) * ChartStyle.donutStrokeFactor;
    final rect = Rect.fromCircle(center: center, radius: radius);
    double angle = -math.pi / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    for (var i = 0; i < values.length; i++) {
      final sweep = math.max(0, values[i]) * 2 * math.pi;
      if (sweep <= 0) continue;
      // Thin transparent separators improve adjacent-color recognition.
      final gap = ChartStyle.donutGap(sweep);
      paint.color = colors[i];
      canvas.drawArc(
        rect,
        angle + gap / 2,
        math.max(0, sweep - gap),
        false,
        paint,
      );
      angle += sweep;
    }
    if (remainder > 0.000001) {
      paint.color = remainderColor;
      canvas.drawArc(rect, angle, remainder * 2 * math.pi, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      !identical(oldDelegate.values, values) ||
      oldDelegate.colors != colors ||
      oldDelegate.remainder != remainder ||
      oldDelegate.remainderColor != remainderColor;
}

String _money(BuildContext context, double? number, String currency) =>
    DisplayFormat.of(context).money(number, currency);

String _percent(BuildContext context, double? number) =>
    DisplayFormat.of(context).percent(number);

/// Green for gains, red for losses, neutral foreground for zero or missing.
Color holdingReturnColor(ColorScheme scheme, double? percent) {
  if (percent == null || !percent.isFinite || percent == 0) {
    return scheme.onSurface;
  }
  if (percent > 0) {
    return scheme.brightness == Brightness.dark
        ? const Color(0xFF81C784)
        : const Color(0xFF2E7D32);
  }
  return scheme.brightness == Brightness.dark
      ? const Color(0xFFEF9A9A)
      : const Color(0xFFC62828);
}
