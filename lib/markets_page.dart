import 'dart:math' as math;

import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';
import 'display_format.dart';
import 'l10n/generated/app_localizations.dart';
import 'market_benchmark_detail.dart';
import 'markets_models.dart';
import 'markets_service.dart';
import 'portfolio_client.dart';

/// Retained read-only market information, independent of portfolio filters.
class MarketsPage extends StatefulWidget {
  const MarketsPage({
    super.key,
    required this.serverUrl,
    required this.jwt,
    required this.isGhostfolioNg,
    required this.active,
    required this.hideSentiment,
    required this.sessionRevision,
    this.client,
    this.sessionLease,
    this.sentimentContext,
  });

  final String serverUrl;
  final String jwt;
  final bool isGhostfolioNg;
  final bool active;
  final bool hideSentiment;
  final int sessionRevision;
  final PortfolioClient? client;
  final ActivitySessionLease? sessionLease;
  final Object? sentimentContext;

  @override
  State<MarketsPage> createState() => _MarketsPageState();
}

class _MarketsPageState extends State<MarketsPage> {
  List<MarketBenchmark>? _benchmarks;
  MarketSentimentRead? _sentiment;
  bool _benchmarkFailed = false;
  bool _sentimentFailed = false;
  bool _benchmarkRequested = false;
  bool _sentimentRequested = false;
  int _benchmarkRevision = 0;
  int _sentimentRevision = 0;
  Future<void>? _benchmarkTask;
  Future<void>? _sentimentTask;

  bool get _valid => widget.sessionLease?.isValid ?? true;

  @override
  void initState() {
    super.initState();
    widget.sessionLease?.addListener(_sessionChanged);
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant MarketsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.sessionLease, widget.sessionLease)) {
      oldWidget.sessionLease?.removeListener(_sessionChanged);
      widget.sessionLease?.addListener(_sessionChanged);
    }
    if (oldWidget.sessionRevision != widget.sessionRevision ||
        oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        oldWidget.isGhostfolioNg != widget.isGhostfolioNg ||
        !identical(oldWidget.sessionLease, widget.sessionLease)) {
      _resetBenchmarks();
      _resetSentiment();
    } else if (oldWidget.hideSentiment != widget.hideSentiment ||
        oldWidget.sentimentContext != widget.sentimentContext) {
      _resetSentiment();
    }
    _scheduleLoad();
  }

  @override
  void dispose() {
    widget.sessionLease?.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (!mounted || _valid) return;
    setState(() {
      _resetBenchmarks();
      _resetSentiment();
    });
  }

  void _resetBenchmarks() {
    _benchmarkRevision++;
    _benchmarkTask = null;
    _benchmarkRequested = false;
    _benchmarkFailed = false;
    _benchmarks = null;
  }

  void _resetSentiment() {
    _sentimentRevision++;
    _sentimentTask = null;
    _sentimentRequested = false;
    _sentimentFailed = false;
    _sentiment = null;
  }

  void _scheduleLoad() {
    if (!widget.active || !_valid) return;
    if (_benchmarkRequested && (widget.hideSentiment || _sentimentRequested)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active || !_valid) return;
      if (!_benchmarkRequested) _loadBenchmarks();
      if (!widget.hideSentiment && !_sentimentRequested) _loadSentiment();
    });
  }

  void _ensureCurrent(bool Function() current) {
    if (!current()) {
      throw const PortfolioApiException(
        'Market read superseded',
        kind: PortfolioFailureKind.readSuperseded,
      );
    }
  }

  Future<void> _loadBenchmarks() {
    if (!_valid || !widget.active) return Future<void>.value();
    if (_benchmarkTask != null) return _benchmarkTask!;
    final revision = ++_benchmarkRevision;
    final service = MarketsService(widget.client ?? PortfolioClient());
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;
    bool current() => mounted && _valid && revision == _benchmarkRevision;

    setState(() {
      _benchmarkRequested = true;
      _benchmarkFailed = false;
      _benchmarks = null;
    });
    return _benchmarkTask = _readBenchmarks(service, serverUrl, jwt, current);
  }

  Future<void> _readBenchmarks(
    MarketsService service,
    String serverUrl,
    String jwt,
    bool Function() current,
  ) async {
    try {
      final rows = await service.loadBenchmarks(
        serverUrl: serverUrl,
        jwt: jwt,
        ensureCurrent: () => _ensureCurrent(current),
      );
      if (!current()) return;
      final sorted = rows.toList()
        ..sort((a, b) {
          final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          if (name != 0) return name;
          final source = a.dataSource.compareTo(b.dataSource);
          return source != 0 ? source : a.symbol.compareTo(b.symbol);
        });
      setState(() => _benchmarks = sorted);
    } catch (_) {
      if (current()) setState(() => _benchmarkFailed = true);
    } finally {
      if (current()) _benchmarkTask = null;
    }
  }

  Future<void> _loadSentiment() {
    if (!_valid || !widget.active || widget.hideSentiment) {
      return Future<void>.value();
    }
    if (_sentimentTask != null) return _sentimentTask!;
    final revision = ++_sentimentRevision;
    final service = MarketsService(widget.client ?? PortfolioClient());
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;
    final isGhostfolioNg = widget.isGhostfolioNg;
    bool current() =>
        mounted &&
        _valid &&
        !widget.hideSentiment &&
        revision == _sentimentRevision;

    setState(() {
      _sentimentRequested = true;
      _sentimentFailed = false;
      _sentiment = null;
    });
    return _sentimentTask = _readSentiment(
      service,
      serverUrl,
      jwt,
      isGhostfolioNg,
      current,
    );
  }

  Future<void> _readSentiment(
    MarketsService service,
    String serverUrl,
    String jwt,
    bool isGhostfolioNg,
    bool Function() current,
  ) async {
    try {
      final result = await service.loadSentiment(
        serverUrl: serverUrl,
        jwt: jwt,
        zen: false,
        isGhostfolioNg: isGhostfolioNg,
        ensureCurrent: () => _ensureCurrent(current),
      );
      if (current()) setState(() => _sentiment = result);
    } catch (_) {
      if (current()) setState(() => _sentimentFailed = true);
    } finally {
      if (current()) _sentimentTask = null;
    }
  }

  Future<void> _refresh() async {
    if (!_valid || !widget.active) return;
    await Future.wait<void>([_loadBenchmarks(), _loadSentiment()]);
  }

  void _openBenchmark(MarketBenchmark benchmark) {
    if (!mounted || !_valid || !widget.active) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MarketBenchmarkDetailPage(
          benchmark: benchmark,
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
          client: widget.client,
          sessionLease: widget.sessionLease,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (!_valid) return const SizedBox.shrink();
    final sentiment = _sentiment;
    final benchmarks = _benchmarks;
    final theme = Theme.of(context);
    return RefreshIndicator(
      key: const ValueKey('markets-pull-refresh'),
      onRefresh: _refresh,
      child: ListView(
        key: const ValueKey('markets-page'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (!widget.hideSentiment) ...[
            if (_sentimentFailed)
              _MarketMessage(
                message: l10n.marketsSentimentUnavailable,
                retry: _loadSentiment,
              )
            else if (sentiment == null)
              const _MarketLoading()
            else if (sentiment.visible)
              if (sentiment.data != null)
                _SentimentPanel(
                  data: sentiment.data!,
                  historyRestricted: sentiment.historyRestricted,
                )
              else
                _MarketMessage(
                  message: l10n.marketsSentimentUnavailable,
                  retry: _loadSentiment,
                ),
            if (_sentimentFailed || sentiment == null || sentiment.visible)
              const SizedBox(height: 20),
          ],
          Text(l10n.marketsIndices, style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          if (_benchmarkFailed)
            _MarketMessage(
              message: l10n.marketsLoadFailed,
              retry: _loadBenchmarks,
            )
          else if (benchmarks == null)
            const _MarketLoading()
          else if (benchmarks.isEmpty)
            _MarketMessage(message: l10n.marketsNoData)
          else ...[
            const _BenchmarkHeader(),
            const Divider(height: 12),
            for (final benchmark in benchmarks) ...[
              _BenchmarkRow(
                benchmark: benchmark,
                onTap: () => _openBenchmark(benchmark),
              ),
              const Divider(height: 12),
            ],
            const SizedBox(height: 8),
            Text(
              l10n.marketsDelayed,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MarketLoading extends StatelessWidget {
  const _MarketLoading();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: CircularProgressIndicator(),
    ),
  );
}

class _MarketMessage extends StatelessWidget {
  const _MarketMessage({required this.message, this.retry});
  final String message;
  final Future<void> Function()? retry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        if (retry != null)
          TextButton(
            onPressed: retry,
            child: Text(AppLocalizations.of(context)!.commonRetry),
          ),
      ],
    ),
  );
}

const _sentimentColors = [
  Color(0xffd94e48),
  Color(0xffed943e),
  Color(0xffdfbf42),
  Color(0xffa1bd50),
  Color(0xff3fa269),
];
const _sentimentLimits = [0.0, 25.0, 45.0, 55.0, 75.0, 100.0];

String _bandLabel(AppLocalizations l10n, MarketSentimentBand band) =>
    switch (band) {
      MarketSentimentBand.extremeFear => l10n.marketsExtremeFear,
      MarketSentimentBand.fear => l10n.marketsFear,
      MarketSentimentBand.neutral => l10n.marketsNeutral,
      MarketSentimentBand.greed => l10n.marketsGreed,
      MarketSentimentBand.extremeGreed => l10n.marketsExtremeGreed,
    };

class _SentimentPanel extends StatelessWidget {
  const _SentimentPanel({required this.data, required this.historyRestricted});

  final bool historyRestricted;
  final MarketSentiment data;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = DisplayFormat.of(context);
    final number = NumberFormat('0.#', format.name).format(data.score);
    final source = switch (data.source) {
      'CNN' => 'CNN',
      'FEAR_GREED_FLOW' => 'FearGreedFlow',
      _ => null,
    };
    final date = data.updatedAt?.toLocal();
    final details = [
      if (date != null)
        '${l10n.marketsUpdated}: ${format.date(date)} ${format.time(date)}',
      if (source != null) '${l10n.marketsSource}: $source',
      if (data.stale) l10n.marketsStale,
    ];
    final now = DateTime.now().toUtc();

    final historyEnd = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));

    final historyStart = historyEnd.subtract(const Duration(days: 365));

    final history = data.history
        .where(
          (point) =>
              !point.date.isBefore(historyStart) &&
              point.date.isBefore(historyEnd),
        )
        .toList();

    final gauge = Column(
      children: [
        SizedBox(
          height: 76,
          child: CustomPaint(
            key: const ValueKey('markets-gauge'),
            painter: _SentimentGaugePainter(
              data.score,
              theme.colorScheme.onSurface,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        Text(
          number,
          key: const ValueKey('markets-score'),
          style: theme.textTheme.headlineSmall,
        ),
        Text(
          _bandLabel(l10n, data.band),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );

    return Column(
      key: const ValueKey('markets-sentiment'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.marketsSentiment, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Center(child: SizedBox(width: 180, child: gauge)),
        if (!historyRestricted) ...[
          const SizedBox(height: 12),
          if (history.isNotEmpty) ...[
            _InteractiveSentimentHistory(
              points: history,
              start: historyStart,
              end: historyEnd,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.marketsHistory,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ] else
            Text(
              l10n.marketsHistoryUnavailable,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
        ],
        if (details.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            details.join('\n'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _SentimentGaugePainter extends CustomPainter {
  const _SentimentGaugePainter(this.score, this.foreground);
  final double score;
  final Color foreground;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.min(10.0, size.width * 0.09);
    final radius = math.min((size.width - stroke) / 2, size.height - stroke);
    if (radius <= 0) return;
    final center = Offset(size.width / 2, size.height - stroke / 2);
    final arc = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const gap = 0.025;
    for (var i = 0; i < _sentimentColors.length; i++) {
      final start = math.pi + _sentimentLimits[i] * math.pi / 100;
      final end = math.pi + _sentimentLimits[i + 1] * math.pi / 100;
      paint.color = _sentimentColors[i];
      canvas.drawArc(arc, start + gap, end - start - 2 * gap, false, paint);
    }
    final angle = math.pi + score * math.pi / 100;
    final tip =
        center + Offset(math.cos(angle), math.sin(angle)) * (radius - stroke);
    canvas.drawLine(
      center,
      tip,
      Paint()
        ..color = foreground
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(center, 3.5, Paint()..color = foreground);
  }

  @override
  bool shouldRepaint(covariant _SentimentGaugePainter oldDelegate) =>
      oldDelegate.score != score || oldDelegate.foreground != foreground;
}

class _InteractiveSentimentHistory extends StatefulWidget {
  const _InteractiveSentimentHistory({
    required this.points,
    required this.start,
    required this.end,
  });

  final List<MarketSentimentPoint> points;
  final DateTime start;
  final DateTime end;

  @override
  State<_InteractiveSentimentHistory> createState() =>
      _InteractiveSentimentHistoryState();
}

class _InteractiveSentimentHistoryState
    extends State<_InteractiveSentimentHistory> {
  DateTime? _selectedDate;

  MarketSentimentPoint? get _selected {
    for (final point in widget.points) {
      if (point.date == _selectedDate) return point;
    }
    return null;
  }

  void _select(double dx, double width) {
    final plotWidth = width - 29;
    if (plotWidth <= 0 || widget.points.isEmpty) return;

    final fraction = ((dx - 26) / plotWidth).clamp(0.0, 1.0).toDouble();

    final duration = widget.end.difference(widget.start).inMilliseconds;

    final target = widget.start.add(
      Duration(milliseconds: (duration * fraction).round()),
    );

    MarketSentimentPoint? nearest;
    int? distance;

    for (final point in widget.points) {
      final difference = point.date.difference(target).inMilliseconds.abs();

      if (distance == null || difference < distance) {
        nearest = point;
        distance = difference;
      }
    }

    if (nearest != null && nearest.date != _selectedDate) {
      setState(() => _selectedDate = nearest!.date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final format = DisplayFormat.of(context);
    final selected = _selected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selected != null)
          Text(
            '${format.date(selected.date.toUtc())} · '
            '${NumberFormat('0.##', format.name).format(selected.score)}',
            key: const ValueKey('markets-history-selection'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        SizedBox(
          height: 120,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) => _select(details.localPosition.dx, width),
                onHorizontalDragStart: (details) =>
                    _select(details.localPosition.dx, width),
                onHorizontalDragUpdate: (details) =>
                    _select(details.localPosition.dx, width),
                child: Semantics(
                  label: l10n.marketsHistory,
                  child: CustomPaint(
                    key: const ValueKey('markets-history'),
                    painter: _SentimentHistoryPainter(
                      widget.points,
                      theme.colorScheme.primary,
                      theme.colorScheme.onSurfaceVariant,
                      start: widget.start,
                      end: widget.end,
                      selected: selected,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SentimentHistoryPainter extends CustomPainter {
  const _SentimentHistoryPainter(
    this.points,
    this.line,
    this.foreground, {
    required this.start,
    required this.end,
    this.selected,
  });

  final DateTime start;
  final DateTime end;
  final MarketSentimentPoint? selected;
  final List<MarketSentimentPoint> points;
  final Color line;
  final Color foreground;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 30 || size.height <= 12) return;
    final plot = Rect.fromLTRB(26, 4, size.width - 3, size.height - 4);
    final duration = end.difference(start).inMilliseconds;
    double y(double value) => plot.bottom - plot.height * value / 100;
    for (var i = 0; i < _sentimentColors.length; i++) {
      canvas.drawRect(
        Rect.fromLTRB(
          plot.left,
          y(_sentimentLimits[i + 1]),
          plot.right,
          y(_sentimentLimits[i]),
        ),
        Paint()..color = _sentimentColors[i].withValues(alpha: 0.12),
      );
    }
    for (final value in [0.0, 50.0, 100.0]) {
      final position = y(value);
      canvas.drawLine(
        Offset(plot.left, position),
        Offset(plot.right, position),
        Paint()..color = foreground.withValues(alpha: 0.25),
      );
      final label = TextPainter(
        text: TextSpan(
          text: value.toInt().toString(),
          style: TextStyle(color: foreground, fontSize: 9),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(
          plot.left - label.width - 3,
          (position - label.height / 2)
              .clamp(0.0, size.height - label.height)
              .toDouble(),
        ),
      );
      label.dispose();
    }
    canvas.save();
    canvas.clipRect(plot);
    final path = Path();
    Offset? last;
    for (final point in points) {
      final position = point.date.difference(start).inMilliseconds;
      if (position < 0 || position > duration) continue;
      final offset = Offset(
        plot.left + plot.width * position / duration,
        y(point.score),
      );
      if (last == null) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
      last = offset;
    }
    final paint = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);
    if (last != null) canvas.drawCircle(last, 2, Paint()..color = line);
    final selection = selected;

    if (selection != null) {
      final position = selection.date.difference(start).inMilliseconds;

      if (position >= 0 && position <= duration) {
        final x = plot.left + plot.width * position / duration;
        final point = Offset(x, y(selection.score));

        canvas.drawLine(
          Offset(x, plot.top),
          Offset(x, plot.bottom),
          Paint()
            ..color = foreground.withValues(alpha: 0.8)
            ..strokeWidth = 1,
        );

        canvas.drawCircle(point, 4, Paint()..color = foreground);

        canvas.drawCircle(point, 2.5, Paint()..color = line);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SentimentHistoryPainter oldDelegate) =>
      !identical(oldDelegate.points, points) ||
      oldDelegate.line != line ||
      oldDelegate.foreground != foreground ||
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.selected?.date != selected?.date ||
      oldDelegate.selected?.score != selected?.score;
}

const _distanceWidth = 75.0;
const _trendWidth = 40.0;

class _BenchmarkHeader extends StatelessWidget {
  const _BenchmarkHeader();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final style = Theme.of(context).textTheme.labelSmall;
    return Row(
      children: [
        const Expanded(child: SizedBox.shrink()),
        SizedBox(
          width: _distanceWidth,
          child: Text(
            l10n.marketsFromHigh,
            textAlign: TextAlign.end,
            style: style,
          ),
        ),
        SizedBox(
          width: _trendWidth,
          child: Text(
            l10n.marketsTrend50,
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
        SizedBox(
          width: _trendWidth,
          child: Text(
            l10n.marketsTrend200,
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
      ],
    );
  }
}

class _BenchmarkRow extends StatelessWidget {
  const _BenchmarkRow({required this.benchmark, required this.onTap});

  final MarketBenchmark benchmark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final format = DisplayFormat.of(context);
    final distance = benchmark.distanceFromHigh;
    final highDate = benchmark.highDate;
    final condition = switch (benchmark.condition) {
      'ALL_TIME_HIGH' => ('🎉', l10n.marketsAllTimeHigh),
      'BEAR_MARKET' => ('🐻', l10n.marketsBearMarket),
      _ => null,
    };
    return InkWell(
      key: ValueKey(
        'market-benchmark-${benchmark.dataSource}-${benchmark.symbol}',
      ),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Tooltip(
                message: '${benchmark.name} · ${benchmark.dataSource}',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      benchmark.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            benchmark.symbol,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        if (condition != null) ...[
                          const SizedBox(width: 4),
                          Tooltip(
                            message: condition.$2,
                            child: Text(condition.$1),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: _distanceWidth,
              child: Tooltip(
                message: highDate == null
                    ? l10n.marketsFromHigh
                    : '${l10n.marketsAllTimeHigh}: ${format.date(highDate)}',
                child: Text(
                  format.percent(distance),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: distance == null
                        ? theme.colorScheme.onSurfaceVariant
                        : distance < 0
                        ? theme.colorScheme.error
                        : distance == 0
                        ? const Color(0xff3fa269)
                        : null,
                  ),
                ),
              ),
            ),
            _TrendCell(trend: benchmark.trend50d),
            _TrendCell(trend: benchmark.trend200d),
          ],
        ),
      ),
    );
  }
}

class _TrendCell extends StatelessWidget {
  const _TrendCell({required this.trend});
  final MarketTrend trend;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final (icon, color, label) = switch (trend) {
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
      MarketTrend.unknown => (
        Icons.remove,
        colors.onSurfaceVariant,
        l10n.allocationUnavailable,
      ),
    };
    return SizedBox(
      width: _trendWidth,
      child: Tooltip(
        message: label,
        child: Icon(icon, size: 19, color: color, semanticLabel: label),
      ),
    );
  }
}
