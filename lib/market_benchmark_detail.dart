import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';
import 'display_format.dart';
import 'holding_detail_data.dart';
import 'holding_price_chart.dart';
import 'l10n/generated/app_localizations.dart';
import 'markets_models.dart';
import 'portfolio_client.dart';

enum MarketBenchmarkPeriod {
  oneMonth(1),
  threeMonths(3),
  sixMonths(6),
  oneYear(12),
  maximum(null);

  const MarketBenchmarkPeriod(this.months);

  final int? months;

  /// Use the latest available quotation as the range endpoint.
  /// Calendar-month subtraction clamps to the last valid civil day.
  List<MarketBenchmarkQuote> filter(List<MarketBenchmarkQuote> quotes) {
    final count = months;

    if (count == null || quotes.isEmpty) return quotes;

    final end = quotes.last.date;

    final month = DateTime.utc(end.year, end.month - count, 1);

    final lastDay = DateTime.utc(month.year, month.month + 1, 0).day;

    final start = DateTime.utc(
      month.year,
      month.month,
      end.day > lastDay ? lastDay : end.day,
    );

    return List.unmodifiable(
      quotes.where((quote) => !quote.date.isBefore(start)),
    );
  }
}

/// Authenticated, read-only market detail, unrelated to portfolio holdings.
class MarketBenchmarkDetailPage extends StatefulWidget {
  const MarketBenchmarkDetailPage({
    super.key,
    required this.benchmark,
    required this.serverUrl,
    required this.jwt,
    this.client,
    this.sessionLease,
  });

  final MarketBenchmark benchmark;
  final String serverUrl;
  final String jwt;
  final PortfolioClient? client;
  final ActivitySessionLease? sessionLease;

  @override
  State<MarketBenchmarkDetailPage> createState() =>
      _MarketBenchmarkDetailPageState();
}

class _MarketBenchmarkDetailPageState extends State<MarketBenchmarkDetailPage> {
  MarketBenchmarkDetail? _detail;

  MarketBenchmarkPeriod _period = MarketBenchmarkPeriod.oneYear;

  List<MarketBenchmarkQuote> _visible = const [];
  List<HoldingPricePoint> _points = const [];

  bool _loading = true;
  bool _failed = false;
  int? _errorStatus;
  int _revision = 0;

  bool get _valid => widget.sessionLease?.isValid ?? true;

  @override
  void initState() {
    super.initState();

    widget.sessionLease?.addListener(_sessionChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _valid) _load();
    });
  }

  @override
  void didUpdateWidget(covariant MarketBenchmarkDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.sessionLease, widget.sessionLease)) {
      oldWidget.sessionLease?.removeListener(_sessionChanged);
      widget.sessionLease?.addListener(_sessionChanged);
    }

    if (oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        oldWidget.benchmark.symbol != widget.benchmark.symbol ||
        oldWidget.benchmark.dataSource != widget.benchmark.dataSource ||
        !identical(oldWidget.sessionLease, widget.sessionLease) ||
        !identical(oldWidget.client, widget.client)) {
      _revision++;
      _clear();
      _loading = true;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _valid) _load();
      });
    }
  }

  @override
  void dispose() {
    _revision++;
    widget.sessionLease?.removeListener(_sessionChanged);
    super.dispose();
  }

  void _clear() {
    _detail = null;
    _visible = const [];
    _points = const [];
    _failed = false;
    _errorStatus = null;
  }

  void _sessionChanged() {
    if (!mounted || _valid) return;

    _revision++;

    setState(() {
      _clear();
      _loading = false;
    });
  }

  Future<void> _load() async {
    if (!_valid || !mounted) return;

    final revision = ++_revision;

    final client = widget.client ?? PortfolioClient();

    bool current() => mounted && _valid && revision == _revision;

    setState(() {
      _clear();
      _loading = true;
    });

    try {
      final result = await client.getMarketBenchmarkDetail(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        dataSource: widget.benchmark.dataSource,
        symbol: widget.benchmark.symbol,
      );

      if (!current()) return;

      setState(() {
        _detail = result;
        _loading = false;
        _updatePeriod();
      });
    } catch (error) {
      if (!current()) return;

      setState(() {
        _loading = false;
        _errorStatus = error is PortfolioApiException ? error.statusCode : null;
        _failed = true;
      });
    }
  }

  void _updatePeriod() {
    _visible = _period.filter(_detail?.quotes ?? const []);

    _points = List.unmodifiable([
      for (final quote in _visible)
        HoldingPricePoint(date: quote.date, marketPrice: quote.price),
    ]);
  }

  void _changePeriod(MarketBenchmarkPeriod period) {
    if (period == _period || !_valid) return;

    setState(() {
      _period = period;
      _updatePeriod();
    });
  }

  double? _extreme(bool Function(double, double) compare) {
    double? result;

    for (final quote in _visible) {
      if (result == null || compare(quote.price, result)) {
        result = quote.price;
      }
    }

    return result;
  }

  String _periodLabel(MarketBenchmarkPeriod period, AppLocalizations l10n) =>
      switch (period) {
        MarketBenchmarkPeriod.oneMonth => l10n.marketsRangeOneMonth,
        MarketBenchmarkPeriod.threeMonths => l10n.marketsRangeThreeMonths,
        MarketBenchmarkPeriod.sixMonths => l10n.marketsRangeSixMonths,
        MarketBenchmarkPeriod.oneYear => l10n.rangeOneYear,
        MarketBenchmarkPeriod.maximum => l10n.rangeMaximum,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = DisplayFormat.of(context);
    final benchmark = widget.benchmark;
    final detail = _detail;
    final latest = detail?.latest;

    if (!_valid) {
      return const Scaffold(body: SizedBox.shrink());
    }

    final condition = switch (benchmark.condition) {
      'ALL_TIME_HIGH' => l10n.marketsAllTimeHigh,
      'BEAR_MARKET' => l10n.marketsBearMarket,
      _ => null,
    };

    return Scaffold(
      key: const ValueKey('market-benchmark-detail'),
      appBar: AppBar(title: Text(l10n.marketsIndices)),
      body: ListView(
        key: const ValueKey('market-benchmark-detail-list'),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            detail?.name ?? benchmark.name,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            '${benchmark.symbol} · ${benchmark.dataSource}',
            style: theme.textTheme.bodySmall,
          ),
          if (condition != null) ...[
            const SizedBox(height: 8),
            Text(condition),
          ],
          if (latest != null) ...[
            const SizedBox(height: 20),
            Text(l10n.holdingMarketPrice, style: theme.textTheme.bodySmall),
            Text(
              format.price(latest.price, detail?.currency),
              key: const ValueKey('market-benchmark-latest'),
              style: theme.textTheme.headlineMedium,
            ),
            Text(format.date(latest.date), style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  children: [
                    Text(
                      l10n.marketsFromHigh,
                      style: theme.textTheme.labelSmall,
                    ),
                    Text(
                      format.percent(benchmark.distanceFromHigh),
                      key: const ValueKey('market-benchmark-ath'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _MarketDetailTrend(
                  label: l10n.marketsTrend50,
                  trend: benchmark.trend50d,
                ),
              ),
              Expanded(
                child: _MarketDetailTrend(
                  label: l10n.marketsTrend200,
                  trend: benchmark.trend200d,
                ),
              ),
            ],
          ),
          if (benchmark.highDate != null) ...[
            const SizedBox(height: 12),
            Text(
              '${l10n.marketsAllTimeHigh}: '
              '${format.date(benchmark.highDate)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 12),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_failed)
            Column(
              children: [
                Text(switch (_errorStatus) {
                  401 => l10n.commonSessionExpired,
                  403 => l10n.marketsQuotesAccessDenied,
                  404 => l10n.holdingPriceHistoryUnavailable,
                  _ => l10n.marketsQuotesLoadFailed,
                }, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: _load, child: Text(l10n.commonRetry)),
              ],
            )
          else if (detail != null && detail.quotes.isNotEmpty) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final period in MarketBenchmarkPeriod.values)
                  ChoiceChip(
                    key: ValueKey('market-benchmark-period-${period.name}'),
                    label: Text(_periodLabel(period, l10n)),
                    selected: _period == period,
                    onSelected: (_) => _changePeriod(period),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            HoldingPriceChart(
              key: const ValueKey('market-benchmark-chart'),
              points: _points,
              currency: detail.currency,
              marketOnly: true,
            ),
            const SizedBox(height: 16),
            _MarketDetailValue(
              label: l10n.holdingMinimumPrice,
              value: format.price(_extreme((a, b) => a < b), detail.currency),
              valueKey: const ValueKey('market-benchmark-minimum'),
            ),
            _MarketDetailValue(
              label: l10n.holdingMaximumPrice,
              value: format.price(_extreme((a, b) => a > b), detail.currency),
              valueKey: const ValueKey('market-benchmark-maximum'),
            ),
          ] else
            Text(
              l10n.holdingPriceHistoryUnavailable,
              textAlign: TextAlign.center,
            ),
          const SizedBox(height: 16),
          Text(
            l10n.marketsDelayed,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _MarketDetailValue extends StatelessWidget {
  const _MarketDetailValue({
    required this.label,
    required this.value,
    required this.valueKey,
  });

  final String label;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          Text(
            value,
            key: valueKey,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ],
      ),
    );
  }
}

class _MarketDetailTrend extends StatelessWidget {
  const _MarketDetailTrend({required this.label, required this.trend});

  final String label;
  final MarketTrend trend;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;

    final (icon, color, description) = switch (trend) {
      MarketTrend.up => (
        Icons.trending_up,
        const Color(0xff3fa269),
        l10n.marketsUp,
      ),
      MarketTrend.down => (Icons.trending_down, colors.error, l10n.marketsDown),
      MarketTrend.neutral => (
        Icons.trending_flat,
        colors.onSurfaceVariant,
        l10n.marketsNeutral,
      ),
      MarketTrend.unknown => (Icons.remove, colors.onSurfaceVariant, '—'),
    };

    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        Tooltip(
          message: description,
          child: Icon(icon, color: color, semanticLabel: description),
        ),
      ],
    );
  }
}
