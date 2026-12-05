import 'activity_data_changes.dart';
import 'aligned_price_rows.dart';
import 'display_format.dart';

import 'package:material_ui/material_ui.dart';

import 'holding_detail_data.dart';
import 'holding_price_chart.dart';
import 'holding_transactions.dart';
import 'portfolio_client.dart';

/// Independent detail route; the Holdings tab remains mounted underneath.
class HoldingDetailPage extends StatefulWidget {
  const HoldingDetailPage({
    super.key,
    required this.holding,
    required this.baseCurrency,
    required this.serverUrl,
    required this.jwt,
    this.client,
    this.loadDetail,
  });

  final PortfolioHolding holding;
  final String baseCurrency;
  final String serverUrl;
  final String jwt;
  final PortfolioClient? client;
  final Future<HoldingDetailData> Function()? loadDetail;

  @override
  State<HoldingDetailPage> createState() => _HoldingDetailPageState();
}

class _HoldingDetailPageState extends State<HoldingDetailPage>
    with
        SingleTickerProviderStateMixin,
        ActivityDataObserver<HoldingDetailPage> {
  late final TabController _tabs;
  Future<HoldingDetailData>? _detail;
  HoldingDetailData? _refreshedDetail;
  bool _transactionsOpened = false;
  late PortfolioHolding _holding;
  int _contextRevision = 0;
  Future<void>? _refreshRequest;
  bool _refreshing = false;
  bool _gestureRefresh = false;
  bool _positionMissing = false;
  String? _refreshError;

  bool get _isCash =>
      widget.holding.symbol == widget.holding.name &&
      RegExp(r'^[A-Z]{3}$').hasMatch(widget.holding.symbol);

  @override
  void initState() {
    super.initState();
    _holding = widget.holding;
    _tabs = TabController(length: 3, vsync: this);
    _tabs.addListener(_onTabChanged);
    _load();
  }

  @override
  void didUpdateWidget(covariant HoldingDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        oldWidget.holding.symbol != widget.holding.symbol ||
        oldWidget.holding.dataSource != widget.holding.dataSource) {
      _contextRevision++;
      _holding = widget.holding;
      _refreshRequest = null;
      _refreshing = false;
      _gestureRefresh = false;
      _refreshError = null;
      _positionMissing = false;
      _transactionsOpened = _tabs.index == 2;
      _load();
    }
  }

  @override
  void activityDataInvalidated() {
    _contextRevision++;
    _refreshRequest = null;
    _refresh(gesture: false);
  }

  Future<void> _refresh({bool gesture = true}) {
    if (!mounted) return Future.value();
    final pending = _refreshRequest;
    if (pending != null) return pending;
    final revision = _contextRevision;
    setState(() {
      _refreshing = true;
      _gestureRefresh = gesture;
      _refreshError = null;
    });
    late Future<void> request;
    request = _refreshData(revision).whenComplete(() {
      if (mounted &&
          revision == _contextRevision &&
          identical(_refreshRequest, request)) {
        setState(() {
          _refreshRequest = null;
          _refreshing = false;
        });
      }
    });
    _refreshRequest = request;
    return request;
  }

  Future<void> _refreshData(int revision) async {
    final api = widget.client ?? PortfolioClient();
    final server = widget.serverUrl;
    final jwt = widget.jwt;
    final symbol = widget.holding.symbol;
    final source = widget.holding.dataSource;
    final cash = _isCash;
    final detailed =
        !cash &&
        (widget.loadDetail != null || (source != null && source.isNotEmpty));
    try {
      final values = await Future.wait<Object>([
        api.getDetails(serverUrl: server, jwt: jwt),
        if (detailed)
          (widget.loadDetail?.call() ??
                  api.getHoldingDetail(
                    serverUrl: server,
                    jwt: jwt,
                    dataSource: source!,
                    symbol: symbol,
                  ))
              .then<Object>((value) => value, onError: (Object error) => error),
      ]);
      if (!mounted || revision != _contextRevision) return;
      final snapshot = values.first as PortfolioSnapshot;
      if (snapshot.hasError) {
        throw const PortfolioApiException('Portfolio data unavailable');
      }
      final positions = snapshot.holdings
          .where(
            (item) =>
                item.symbol == symbol &&
                (cash || source == null || item.dataSource == source),
          )
          .toList();
      if (positions.length > 1) {
        throw const FormatException('Ambiguous holding identity');
      }
      if (positions.isNotEmpty && detailed && values[1] is! HoldingDetailData) {
        throw values[1];
      }
      setState(() {
        _positionMissing = positions.isEmpty;
        if (positions.isNotEmpty) _holding = positions.single;
        if (detailed && positions.isNotEmpty) {
          _refreshedDetail = values[1] as HoldingDetailData;
        }
      });
    } catch (error) {
      if (mounted && revision == _contextRevision) {
        setState(() => _refreshError = 'Could not refresh holding. Try again.');
      }
    }
  }

  Widget _refreshable(Widget list) => RefreshIndicator(
    key: ValueKey('holding-refresh-$_contextRevision-${list.key}'),
    onRefresh: _refresh,
    child: list,
  );

  void _onTabChanged() {
    if (_tabs.index == 2 && !_transactionsOpened && mounted) {
      setState(() => _transactionsOpened = true);
    }
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _load() {
    _refreshedDetail = null;
    if (widget.loadDetail != null) {
      _detail = widget.loadDetail!();
    } else if (_isCash ||
        widget.holding.dataSource == null ||
        widget.holding.dataSource!.isEmpty) {
      _detail = null;
    } else {
      _detail = (widget.client ?? PortfolioClient()).getHoldingDetail(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        dataSource: widget.holding.dataSource!,
        symbol: widget.holding.symbol,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.holding.symbol)),
      body: _positionMissing
          ? _refreshable(
              ListView(
                key: const ValueKey('holding-missing-page'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(18),
                children: [
                  const Text('This position is no longer in the portfolio.'),
                  if (_refreshError != null) Text(_refreshError!),
                  TextButton(
                    onPressed: () => _refresh(gesture: false),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_refreshing && !_gestureRefresh)
                  const LinearProgressIndicator(),
                if (_refreshError != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(child: Text(_refreshError!)),
                        TextButton(
                          onPressed: () => _refresh(gesture: false),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                if (_detail == null)
                  Expanded(
                    child: _refreshable(
                      ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        key: const ValueKey('holding-cash-page'),
                        padding: const EdgeInsets.all(18),
                        children: [
                          _Metric(
                            'Current value',
                            _money(
                              context,
                              _holding.value,
                              widget.baseCurrency,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _Metric(
                            'Allocation',
                            _percent(context, _holding.allocation),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            _isCash ? 'Cash balance' : 'Position details',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _isCash
                                ? 'Cash holdings do not have a market price or an average purchase price.'
                                : 'Detailed data are not available for this position.',
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: FutureBuilder<HoldingDetailData>(
                      key: ValueKey(_contextRevision),
                      future: _detail,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done &&
                            !snapshot.hasData &&
                            _refreshedDetail == null) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError && _refreshedDetail == null) {
                          final error = snapshot.error;
                          if (error is PortfolioApiException &&
                              error.statusCode == 404) {
                            return const Padding(
                              padding: EdgeInsets.all(18),
                              child: Text(
                                'Additional details are not available for this holding.',
                              ),
                            );
                          }
                          return ListView(
                            padding: const EdgeInsets.all(18),
                            children: [
                              Text(
                                error is PortfolioApiException
                                    ? error.message
                                    : error is FormatException
                                    ? error.message
                                    : 'Could not load position details.',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () => _refresh(gesture: false),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry'),
                                ),
                              ),
                            ],
                          );
                        }
                        final item = _refreshedDetail ?? snapshot.requireData;
                        return Column(
                          children: [
                            Expanded(
                              child: TabBarView(
                                controller: _tabs,
                                children: [
                                  _analysisTab(item),
                                  _assetTab(item),
                                  _ActivityTab(
                                    baseCurrency: widget.baseCurrency,
                                    enabled: _transactionsOpened,
                                    serverUrl: widget.serverUrl,
                                    jwt: widget.jwt,
                                    dataSource: widget.holding.dataSource,
                                    symbol: widget.holding.symbol,
                                    client: widget.client,
                                  ),
                                ],
                              ),
                            ),
                            SafeArea(
                              top: false,
                              child: TabBar(
                                controller: _tabs,
                                tabs: const [
                                  Tab(
                                    text: 'Analysis',
                                    icon: Icon(Icons.show_chart),
                                  ),
                                  Tab(
                                    text: 'Asset',
                                    icon: Icon(Icons.info_outline),
                                  ),
                                  Tab(
                                    text: 'Activity',
                                    icon: Icon(Icons.swap_horiz),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _analysisTab(HoldingDetailData item) {
    final assetCurrency = item.assetCurrency ?? widget.baseCurrency;
    return _refreshable(
      ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        key: const ValueKey('holding-analysis-tab'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 30),
        children: [
          Text(_holding.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          _SummaryStrip(
            value: _money(context, _holding.value, widget.baseCurrency),
            allocation: _percent(context, _holding.allocation),
            performance: _percent(context, _holding.netPerformancePercent),
          ),
          const SizedBox(height: 18),
          if (item.history.isNotEmpty) ...[
            Text(
              'Market price and average cost',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            HoldingPriceChart(points: item.history, currency: assetCurrency),
            const SizedBox(height: 22),
          ],
          Text('Prices', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          AlignedPriceRows(
            prices: {
              'Market price': item.marketPrice,
              'Average purchase price': item.averagePrice,
              'Minimum price': item.marketPriceMin,
              'Maximum price': item.marketPriceMax,
            },
            currency: assetCurrency,
          ),
          const Divider(height: 30),
          Text(
            'Investment and returns',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          _Line('Quantity', _quantity(context, item.quantity)),
          _Line(
            'Invested incl. FX',
            _money(
              context,
              item.investmentInBaseCurrencyWithCurrencyEffect,
              widget.baseCurrency,
            ),
          ),
          _Line(
            'Net performance',
            _money(context, item.netPerformance, widget.baseCurrency),
          ),
          _Line(
            'Net performance incl. FX',
            _money(
              context,
              item.netPerformanceWithCurrencyEffect,
              widget.baseCurrency,
            ),
          ),
          _Line(
            'Return incl. FX',
            _percent(context, item.netPerformancePercentWithCurrencyEffect),
          ),
          _Line(
            'Fees',
            _money(context, item.feeInBaseCurrency, widget.baseCurrency),
          ),
          _Line(
            'Dividends',
            _money(context, item.dividendInBaseCurrency, widget.baseCurrency),
          ),
          _Line(
            'Dividend yield incl. FX',
            _percent(context, item.dividendYieldPercentWithCurrencyEffect),
          ),
        ],
      ),
    );
  }

  Widget _assetTab(HoldingDetailData item) {
    return _refreshable(
      ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        key: const ValueKey('holding-asset-tab'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 30),
        children: [
          Text(
            'Asset information',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text('Name', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(
            _holding.name,
            textAlign: TextAlign.start,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const Divider(height: 24),
          _Line('Symbol', widget.holding.symbol),
          _Line('ISIN', item.isin ?? 'Not available'),
          _Line('Asset currency', item.assetCurrency ?? 'Not available'),
          _Line('Asset class', item.assetClass ?? 'Not available'),
          _Line('Asset subclass', item.assetSubClass ?? 'Not available'),
          _Line(
            'Data source',
            item.dataSource ?? widget.holding.dataSource ?? 'Not available',
          ),
          const Divider(height: 30),
          Text(
            'Activity summary',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          _Line(
            'First activity',
            item.dateOfFirstActivity == null
                ? 'Not available'
                : _date(context, item.dateOfFirstActivity!),
          ),
          _Line(
            'Transactions',
            item.activitiesCount?.toString() ?? 'Not available',
          ),
        ],
      ),
    );
  }
}

/// Retains downloaded transactions when moving between detail tabs.
class _ActivityTab extends StatefulWidget {
  const _ActivityTab({
    required this.baseCurrency,
    required this.enabled,
    required this.serverUrl,
    required this.jwt,
    required this.dataSource,
    required this.symbol,
    required this.client,
  });

  final String baseCurrency;
  final bool enabled;
  final String serverUrl;
  final String jwt;
  final String? dataSource;
  final String symbol;
  final PortfolioClient? client;

  @override
  State<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<_ActivityTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!widget.enabled) {
      return const Center(child: Text('Open Activity to load transactions.'));
    }
    if (widget.dataSource == null || widget.dataSource!.isEmpty) {
      return const Center(
        child: Text('Transactions are unavailable for this asset.'),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
      child: HoldingTransactions(
        baseCurrency: widget.baseCurrency,
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        dataSource: widget.dataSource!,
        symbol: widget.symbol,
        client: widget.client,
      ),
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.value,
    required this.allocation,
    required this.performance,
  });

  final String value;
  final String allocation;
  final String performance;

  @override
  Widget build(BuildContext context) {
    final metrics = [
      ('Value', value),
      ('Allocation', allocation),
      ('Return', performance),
    ];

    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 330 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.25;

        Widget metric(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              if (stacked)
                Text(
                  value,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleSmall,
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
            ],
          ),
        );

        return Card(
          key: const ValueKey('holding-summary-strip'),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: stacked
                ? Column(
                    children: [
                      for (var i = 0; i < metrics.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        metric(metrics[i].$1, metrics[i].$2),
                      ],
                    ],
                  )
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < metrics.length; i++) ...[
                          if (i > 0)
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: scheme.outlineVariant,
                            ),
                          Expanded(child: metric(metrics[i].$1, metrics[i].$2)),
                        ],
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 158,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(13),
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

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ],
    ),
  );
}

String _date(BuildContext context, DateTime date) =>
    DisplayFormat.of(context).date(date);

String _money(BuildContext context, double? number, String currency) =>
    DisplayFormat.of(context).money(number, currency);

String _percent(BuildContext context, double? number) =>
    DisplayFormat.of(context).percent(number);

String _quantity(BuildContext context, double? number) =>
    DisplayFormat.of(context).quantity(number);
