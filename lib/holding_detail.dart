import 'localized_portfolio_labels.dart';
import 'localized_portfolio_failure.dart';
import 'l10n/generated/app_localizations.dart';
import 'activity_data_changes.dart';
import 'aligned_price_rows.dart';
import 'display_format.dart';
import 'financial_read_context.dart';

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
    this.financialProfile,
  });

  final GhostfolioProfile? financialProfile;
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
  late String _baseCurrency;
  int _contextRevision = 0;
  Future<void>? _refreshRequest;
  bool _refreshing = false;
  bool _gestureRefresh = false;
  bool _positionMissing = false;
  bool _refreshError = false;

  bool get _isCash =>
      widget.holding.symbol == widget.holding.name &&
      RegExp(r'^[A-Z]{3}$').hasMatch(widget.holding.symbol);

  @override
  void initState() {
    super.initState();
    _holding = widget.holding;
    _baseCurrency = widget.baseCurrency;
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
        oldWidget.holding.dataSource != widget.holding.dataSource ||
        oldWidget.baseCurrency != widget.baseCurrency ||
        oldWidget.financialProfile != null &&
            widget.financialProfile != null &&
            !sameFinancialContext(
              oldWidget.financialProfile!,
              widget.financialProfile!,
            )) {
      _contextRevision++;
      _holding = widget.holding;
      _baseCurrency = widget.baseCurrency;
      _refreshRequest = null;
      _refreshing = false;
      _gestureRefresh = false;
      _refreshError = false;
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
      _refreshError = false;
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
    final loadDetail = widget.loadDetail;
    try {
      final read = await readFinancialContext(
        readProfile: () {
          if (!mounted || revision != _contextRevision) {
            throw const PortfolioApiException('Holding read superseded');
          }
          return api.getProfile(serverUrl: server, jwt: jwt);
        },
        readData: (_) => Future.wait<Object>([
          api.getDetails(serverUrl: server, jwt: jwt),
          if (detailed)
            (loadDetail?.call() ??
                    api.getHoldingDetail(
                      serverUrl: server,
                      jwt: jwt,
                      dataSource: source!,
                      symbol: symbol,
                    ))
                .then<Object>(
                  (value) => value,
                  onError: (Object error) => error,
                ),
        ]),
      );
      if (!mounted || revision != _contextRevision) return;
      final values = read.data;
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
        if (positions.isNotEmpty) {
          _holding = positions.single;
          _baseCurrency = read.baseCurrency!;
        }
        if (detailed && positions.isNotEmpty) {
          _refreshedDetail = values[1] as HoldingDetailData;
        }
      });
    } catch (error) {
      if (mounted && revision == _contextRevision) {
        setState(() => _refreshError = true);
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
    // Gate the initial summary too: the caller's position and detail must use
    // the same financial context. Original instrument currency remains intact.
    final revision = _contextRevision;
    final api = widget.client ?? PortfolioClient();
    final server = widget.serverUrl, jwt = widget.jwt;
    final holding = widget.holding;
    final callerProfile = widget.financialProfile;
    final cash = _isCash;
    final custom = widget.loadDetail;
    final detailed =
        !cash &&
        (custom != null ||
            holding.dataSource != null && holding.dataSource!.isNotEmpty);
    final request =
        readFinancialContext(
          readProfile: () {
            if (!mounted || revision != _contextRevision) {
              throw const PortfolioApiException('Holding read superseded');
            }
            return api.getProfile(serverUrl: server, jwt: jwt);
          },
          readData: (profile) async {
            // Without the caller's full context compatibility is unknown.
            final compatible =
                callerProfile != null &&
                sameFinancialContext(callerProfile, profile);
            final values = await Future.wait<Object?>([
              compatible
                  ? Future.value(null)
                  : api.getDetails(serverUrl: server, jwt: jwt),
              if (detailed)
                (custom?.call() ??
                        api.getHoldingDetail(
                          serverUrl: server,
                          jwt: jwt,
                          dataSource: holding.dataSource!,
                          symbol: holding.symbol,
                        ))
                    .then<Object>(
                      (value) => value,
                      onError: (Object error) => error,
                    ),
            ]);
            var position = holding;
            var missing = false;
            if (values.first case final PortfolioSnapshot snapshot) {
              if (snapshot.hasError) {
                throw const PortfolioApiException('Portfolio data unavailable');
              }
              final matches = snapshot.holdings
                  .where(
                    (item) =>
                        item.symbol == holding.symbol &&
                        (cash ||
                            holding.dataSource == null ||
                            item.dataSource == holding.dataSource),
                  )
                  .toList();
              if (matches.length > 1) {
                throw const FormatException('Ambiguous holding identity');
              }
              missing = matches.isEmpty;
              if (!missing) position = matches.single;
            }
            if (detailed && !missing && values[1] is! HoldingDetailData) {
              throw values[1]!;
            }
            return (
              position: position,
              missing: missing,
              detail: detailed && !missing
                  ? values[1] as HoldingDetailData
                  : const HoldingDetailData(),
            );
          },
        ).then((read) {
          if (mounted && revision == _contextRevision) {
            _holding = read.data.position;
            _positionMissing = read.data.missing;
            _baseCurrency = read.baseCurrency!;
          }
          return read.data.detail;
        });
    _detail = request;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.holding.symbol)),
      body: FutureBuilder<HoldingDetailData>(
        future: _detail,
        builder: (context, initial) {
          if (initial.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (initial.hasError) {
            final error = initial.error;
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is PortfolioApiException && error.statusCode == 404
                        ? AppLocalizations.of(context)!
                              .holdingDetailsUnavailable
                        : AppLocalizations.of(context)!.holdingDetailsFailed,
                  ),
                  TextButton(
                    onPressed: () => setState(_load),
                    child: Text(AppLocalizations.of(context)!.commonRetry),
                  ),
                ],
              ),
            );
          }
          return _positionMissing
              ? _refreshable(
                  ListView(
                    key: const ValueKey('holding-missing-page'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(18),
                    children: [
                      Text(AppLocalizations.of(context)!.holdingMissing),
                      if (_refreshError)
                        Text(
                          AppLocalizations.of(context)!.holdingRefreshFailed,
                        ),
                      TextButton(
                        onPressed: () => _refresh(gesture: false),
                        child: Text(AppLocalizations.of(context)!.commonRetry),
                      ),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_refreshing && !_gestureRefresh)
                      const LinearProgressIndicator(),
                    if (_refreshError)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                AppLocalizations.of(context)!
                                    .holdingRefreshFailed,
                              ),
                            ),
                            TextButton(
                              onPressed: () => _refresh(gesture: false),
                              child: Text(
                                AppLocalizations.of(context)!.commonRetry,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_isCash ||
                        (widget.loadDetail == null &&
                            (widget.holding.dataSource == null ||
                                widget.holding.dataSource!.isEmpty)))
                      Expanded(
                        child: _refreshable(
                          ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            key: const ValueKey('holding-cash-page'),
                            padding: const EdgeInsets.all(18),
                            children: [
                              _Metric(
                                AppLocalizations.of(context)!
                                    .holdingCurrentValue,
                                _money(context, _holding.value, _baseCurrency),
                              ),
                              const SizedBox(height: 8),
                              _Metric(
                                AppLocalizations.of(context)!.holdingAllocation,
                                _percent(context, _holding.allocation),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                _isCash
                                    ? AppLocalizations.of(context)!
                                          .accountCashBalance
                                    : AppLocalizations.of(context)!
                                          .holdingPositionDetails,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _isCash
                                    ? AppLocalizations.of(context)!
                                          .holdingCashNoPrices
                                    : AppLocalizations.of(context)!
                                          .holdingPositionUnavailable,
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
                            if (snapshot.connectionState !=
                                    ConnectionState.done &&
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
                                return Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: Text(
                                    AppLocalizations.of(context)!
                                        .holdingDetailsUnavailable,
                                  ),
                                );
                              }
                              return ListView(
                                padding: const EdgeInsets.all(18),
                                children: [
                                  Text(
                                    PortfolioDisplayFailure.from(error)
                                        .message(AppLocalizations.of(context)!),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () => _refresh(gesture: false),
                                      icon: const Icon(Icons.refresh),
                                      label: Text(
                                        AppLocalizations.of(context)!
                                            .commonRetry,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }
                            final item =
                                _refreshedDetail ?? snapshot.requireData;
                            return Column(
                              children: [
                                Expanded(
                                  child: TabBarView(
                                    controller: _tabs,
                                    children: [
                                      _analysisTab(item),
                                      _assetTab(item),
                                      _ActivityTab(
                                        baseCurrency: _baseCurrency,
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
                                    tabs: [
                                      Tab(
                                        text: AppLocalizations.of(context)!
                                            .holdingAnalysis,
                                        icon: const Icon(Icons.show_chart),
                                      ),
                                      Tab(
                                        text: AppLocalizations.of(context)!
                                            .holdingAsset,
                                        icon: const Icon(Icons.info_outline),
                                      ),
                                      Tab(
                                        text: AppLocalizations.of(context)!
                                            .navigationActivity,
                                        icon: const Icon(Icons.swap_horiz),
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
                );
        },
      ),
    );
  }

  Widget _analysisTab(HoldingDetailData item) {
    final assetCurrency = item.assetCurrency ?? '';
    return _refreshable(
      ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        key: const ValueKey('holding-analysis-tab'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 30),
        children: [
          Text(_holding.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          _SummaryStrip(
            value: _money(context, _holding.value, _baseCurrency),
            allocation: _percent(context, _holding.allocation),
            performance: _percent(context, _holding.netPerformancePercent),
          ),
          const SizedBox(height: 18),
          if (item.history.isNotEmpty) ...[
            Text(
              AppLocalizations.of(context)!.holdingPriceTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            HoldingPriceChart(points: item.history, currency: assetCurrency),
            const SizedBox(height: 22),
          ],
          Text(
            AppLocalizations.of(context)!.holdingPrices,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          AlignedPriceRows(
            prices: {
              AppLocalizations.of(context)!.holdingMarketPrice:
                  item.marketPrice,
              AppLocalizations.of(context)!.holdingAveragePurchasePrice:
                  item.averagePrice,
              AppLocalizations.of(context)!.holdingMinimumPrice:
                  item.marketPriceMin,
              AppLocalizations.of(context)!.holdingMaximumPrice:
                  item.marketPriceMax,
            },
            currency: assetCurrency,
          ),
          const Divider(height: 30),
          Text(
            AppLocalizations.of(context)!.holdingInvestmentReturns,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          _Line(
            AppLocalizations.of(context)!.financialQuantity,
            _quantity(context, item.quantity),
          ),
          _Line(
            AppLocalizations.of(context)!.holdingInvestedFx,
            _money(
              context,
              item.investmentInBaseCurrencyWithCurrencyEffect,
              _baseCurrency,
            ),
          ),
          _Line(
            AppLocalizations.of(context)!.portfolioNetPerformance,
            _money(context, item.netPerformance, _baseCurrency),
          ),
          _Line(
            AppLocalizations.of(context)!.holdingNetPerformanceFx,
            _money(
              context,
              item.netPerformanceWithCurrencyEffect,
              _baseCurrency,
            ),
          ),
          _Line(
            AppLocalizations.of(context)!.portfolioReturnFx,
            _percent(context, item.netPerformancePercentWithCurrencyEffect),
          ),
          _Line(
            AppLocalizations.of(context)!.financialFees,
            _money(context, item.feeInBaseCurrency, _baseCurrency),
          ),
          _Line(
            AppLocalizations.of(context)!.financialDividends,
            _money(context, item.dividendInBaseCurrency, _baseCurrency),
          ),
          _Line(
            AppLocalizations.of(context)!.holdingDividendYieldFx,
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
            AppLocalizations.of(context)!.holdingAssetInformation,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            AppLocalizations.of(context)!.commonName,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 4),
          Text(
            _holding.name,
            textAlign: TextAlign.start,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const Divider(height: 24),
          _Line(
            AppLocalizations.of(context)!.holdingSymbol,
            widget.holding.symbol,
          ),
          _Line(
            'ISIN',
            item.isin ?? AppLocalizations.of(context)!.commonNotAvailable,
          ),
          _Line(
            AppLocalizations.of(context)!.holdingAssetCurrency,
            item.assetCurrency ??
                AppLocalizations.of(context)!.commonNotAvailable,
          ),
          _Line(
            AppLocalizations.of(context)!.holdingAssetClass,
            item.assetClass == null
                ? AppLocalizations.of(context)!.commonNotAvailable
                : localizeAssetClass(
                    AppLocalizations.of(context)!,
                    item.assetClass!,
                  ),
          ),
          _Line(
            AppLocalizations.of(context)!.holdingAssetSubclass,
            item.assetSubClass == null
                ? AppLocalizations.of(context)!.commonNotAvailable
                : localizeAssetSubclass(
                    AppLocalizations.of(context)!,
                    item.assetSubClass!,
                  ),
          ),
          _Line(
            AppLocalizations.of(context)!.holdingDataSource,
            item.dataSource ??
                widget.holding.dataSource ??
                AppLocalizations.of(context)!.commonNotAvailable,
          ),
          const Divider(height: 30),
          Text(
            AppLocalizations.of(context)!.holdingActivitySummary,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          _Line(
            AppLocalizations.of(context)!.holdingFirstActivity,
            item.dateOfFirstActivity == null
                ? AppLocalizations.of(context)!.commonNotAvailable
                : _date(context, item.dateOfFirstActivity!),
          ),
          _Line(
            AppLocalizations.of(context)!.financialTransactions,
            item.activitiesCount?.toString() ??
                AppLocalizations.of(context)!.commonNotAvailable,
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
      return Center(
        child: Text(AppLocalizations.of(context)!.holdingOpenActivity),
      );
    }
    if (widget.dataSource == null || widget.dataSource!.isEmpty) {
      return Center(
        child: Text(
          AppLocalizations.of(context)!.holdingTransactionsUnavailable,
        ),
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
      (AppLocalizations.of(context)!.financialValue, value),
      (AppLocalizations.of(context)!.holdingAllocation, allocation),
      (AppLocalizations.of(context)!.portfolioReturn, performance),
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
