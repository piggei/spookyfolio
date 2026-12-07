import 'localized_portfolio_failure.dart';
import 'display_format.dart';
import 'l10n/generated/app_localizations.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'portfolio_client.dart';

/// Read-only dashboard. Every financial figure comes from Ghostfolio APIs.
class PortfolioDashboard extends StatefulWidget {
  const PortfolioDashboard({
    super.key,
    required this.serverUrl,
    required this.jwt,
    this.client,
  });
  final String serverUrl;
  final String jwt;
  final PortfolioClient? client;

  @override
  State<PortfolioDashboard> createState() => _PortfolioDashboardState();
}

class _PortfolioDashboardState extends State<PortfolioDashboard> {
  late Future<_DashboardData> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant PortfolioDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt) {
      _reload();
    }
  }

  void _reload() {
    _future = _load();
  }

  Future<_DashboardData> _load() async {
    final client = widget.client ?? PortfolioClient();
    final profile = await client.getProfile(
      serverUrl: widget.serverUrl,
      jwt: widget.jwt,
    );
    final details = await client.getDetails(
      serverUrl: widget.serverUrl,
      jwt: widget.jwt,
    );
    PortfolioHistory? history;
    PortfolioDisplayFailure? historyIssue;
    try {
      history = await client.getHistory(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
      );
    } catch (error) {
      historyIssue = PortfolioDisplayFailure.from(error);
    }
    return _DashboardData(profile, details, history, historyIssue);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_DashboardData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: CircularProgressIndicator(),
            ),
          );
        }
        if (snapshot.hasError) {
          final message = PortfolioDisplayFailure.from(snapshot.error)
              .message(AppLocalizations.of(context)!);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => setState(_reload),
                icon: const Icon(Icons.refresh),
                label: Text(AppLocalizations.of(context)!.commonRetry),
              ),
            ],
          );
        }
        final data = snapshot.requireData;
        final currency = data.profile.baseCurrency ?? '';
        final summary = data.details;
        final holdings = [...summary.holdings]
          ..sort((a, b) => (b.allocation ?? -1).compareTo(a.allocation ?? -1));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context)!.portfolioOverview,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              '${AppLocalizations.of(context)!.settingsBaseCurrency}: ${currency.isEmpty ? AppLocalizations.of(context)!.commonNotSpecified : currency}',
            ),
            if (summary.hasError) ...[
              const SizedBox(height: 8),
              Text(AppLocalizations.of(context)!.portfolioIncomplete),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Metric(
                  label: AppLocalizations.of(context)!.portfolioValue,
                  value: _money(
                    context,
                    data.history?.portfolioValue,
                    currency,
                  ),
                ),
                if (summary.netWorth != null)
                  _Metric(
                    label: AppLocalizations.of(context)!.portfolioNetWorth,
                    value: _money(context, summary.netWorth, currency),
                  ),
                _Metric(
                  label: AppLocalizations.of(context)!.portfolioInvested,
                  value: _money(context, summary.investedValue, currency),
                ),
                _Metric(
                  label: AppLocalizations.of(context)!.portfolioChangeFx,
                  value: _money(
                    context,
                    data.history?.changeWithCurrencyEffect,
                    currency,
                  ),
                ),
                if (summary.netPerformance != null)
                  _Metric(
                    label: AppLocalizations.of(context)!
                        .portfolioNetPerformance,
                    value: _money(context, summary.netPerformance, currency),
                  ),
                _Metric(
                  label: AppLocalizations.of(context)!.portfolioReturn,
                  value: _percentage(context, summary.netPerformancePercentage),
                ),
                _Metric(
                  label: AppLocalizations.of(context)!.portfolioCash,
                  value: _money(context, summary.cash, currency),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              AppLocalizations.of(context)!.portfolioHistory,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (data.historyIssue != null)
              Text(
                data.historyIssue!.message(
                  AppLocalizations.of(context)!,
                  history: true,
                ),
              )
            else if (data.history == null ||
                data.history!.points
                        .where((p) => p.returnWithCurrencyEffect != null)
                        .length <
                    2)
              Text(AppLocalizations.of(context)!.chartNoReturnHistory)
            else ...[
              Text(AppLocalizations.of(context)!.portfolioReturnFx),
              const SizedBox(height: 8),
              SizedBox(
                height: 170,
                width: double.infinity,
                child: CustomPaint(
                  painter: _HistoryPainter(data.history!.points),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              AppLocalizations.of(context)!.holdingsCount(holdings.length),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (holdings.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(AppLocalizations.of(context)!.portfolioNoHoldings),
              ),
            for (final holding in holdings.take(15))
              Card(
                child: ListTile(
                  title: Text(holding.name),
                  subtitle: Text(
                    '${holding.symbol} · ${AppLocalizations.of(context)!.holdingAllocation}: ${_percentage(context, holding.allocation)}',
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_money(context, holding.value, currency)),
                      Text(_percentage(context, holding.netPerformancePercent)),
                    ],
                  ),
                ),
              ),
            if (holdings.length > 15)
              Text(
                AppLocalizations.of(context)!
                    .portfolioMoreHoldings(holdings.length - 15),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => setState(_reload),
              icon: const Icon(Icons.refresh),
              label: Text(AppLocalizations.of(context)!.portfolioRefresh),
            ),
          ],
        );
      },
    );
  }
}

class _DashboardData {
  const _DashboardData(
    this.profile,
    this.details,
    this.history,
    this.historyIssue,
  );
  final GhostfolioProfile profile;
  final PortfolioSnapshot details;
  final PortfolioHistory? history;
  final PortfolioDisplayFailure? historyIssue;
}

String _money(BuildContext context, double? value, String currency) =>
    DisplayFormat.of(context).money(value, currency);

// Ghostfolio percentage fields are ratios (e.g. 0.125 => 12.5%).
String _percentage(BuildContext context, double? ratio) =>
    DisplayFormat.of(context).percent(ratio);

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 154,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 7),
            Text(value, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    ),
  );
}

class _HistoryPainter extends CustomPainter {
  const _HistoryPainter(this.points);
  final List<PortfolioPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    final values =
        points.where((p) => p.returnWithCurrencyEffect != null).toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    if (values.length < 2) return;
    final minValue = values
        .map((p) => p.returnWithCurrencyEffect!)
        .reduce(math.min);
    final maxValue = values
        .map((p) => p.returnWithCurrencyEffect!)
        .reduce(math.max);
    final span = maxValue - minValue;
    final first = values.first.date.millisecondsSinceEpoch;
    final last = values.last.date.millisecondsSinceEpoch;
    final timeSpan = last - first;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final point = values[i];
      final x = timeSpan == 0
          ? size.width * i / (values.length - 1)
          : size.width * (point.date.millisecondsSinceEpoch - first) / timeSpan;
      final y = span == 0
          ? size.height / 2
          : size.height *
                (1 - (point.returnWithCurrencyEffect! - minValue) / span);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFB68AF7)
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_HistoryPainter oldDelegate) =>
      oldDelegate.points != points;
}
