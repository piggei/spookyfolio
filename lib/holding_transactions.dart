import 'localized_portfolio_failure.dart';
import 'l10n/generated/app_localizations.dart';
import 'activity_data_changes.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_detail_page.dart';
import 'activity_feed.dart';
import 'activity_models.dart';
import 'portfolio_client.dart';

/// Read-only, server-filtered transactions for one exact holding.
class HoldingTransactions extends StatefulWidget {
  const HoldingTransactions({
    super.key,
    required this.serverUrl,
    required this.jwt,
    required this.dataSource,
    required this.symbol,
    this.baseCurrency = '',
    this.client,
  });

  final String serverUrl;
  final String jwt;
  final String dataSource;
  final String symbol;
  final String baseCurrency;
  final PortfolioClient? client;

  @override
  State<HoldingTransactions> createState() => _HoldingTransactionsState();
}

class _HoldingTransactionsState extends State<HoldingTransactions>
    with ActivityDataObserver<HoldingTransactions> {
  static const _pageSize = 20;
  final _items = <PortfolioActivity>[];
  final _seen = <String>{};
  int _offset = 0;
  int _count = 0;
  int _generation = 0;
  int _contextRevision = 0;
  bool _loading = false;
  bool _loaded = false;
  PortfolioDisplayFailure? _error;
  bool _refreshing = false;
  bool _retryRefresh = false;
  Future<void>? _refreshFuture;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HoldingTransactions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        oldWidget.dataSource != widget.dataSource ||
        oldWidget.symbol != widget.symbol) {
      _contextRevision++;
      _refreshFuture = null;
      _refreshing = false;
      _retryRefresh = false;
      _generation++;
      _items.clear();
      _seen.clear();
      _offset = 0;
      _count = 0;
      _loaded = false;
      _loading = false;
      _error = null;
      _load();
    }
  }

  @override
  void activityDataInvalidated() {
    _refreshFuture = null;
    _refresh();
  }

  Future<void> _openActivity(PortfolioActivity activity) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ActivityDetailPage(
          activityId: activity.id,
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
          baseCurrency: widget.baseCurrency,
          client: widget.client,
        ),
      ),
    );
  }

  Future<void> _refresh() {
    final pending = _refreshFuture;
    if (pending != null) return pending;
    late Future<void> request;
    request = _load(refresh: true).whenComplete(() {
      if (identical(_refreshFuture, request)) _refreshFuture = null;
    });
    _refreshFuture = request;
    return request;
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh) {
      _generation++;
    } else if (_loading) {
      return;
    }
    final generation = _generation;
    final offset = refresh ? 0 : _offset;
    setState(() {
      _loading = true;
      _refreshing = refresh;
      _error = null;
    });
    try {
      final batch = await (widget.client ?? PortfolioClient())
          .getHoldingActivities(
            serverUrl: widget.serverUrl,
            jwt: widget.jwt,
            dataSource: widget.dataSource,
            symbol: widget.symbol,
            skip: offset,
            take: _pageSize,
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        if (refresh) {
          _items.clear();
          _seen.clear();
          _offset = 0;
        }
        _retryRefresh = false;
        _count = batch.count;
        _offset += batch.activities.length;
        for (final item in batch.activities) {
          if (_seen.add(item.id)) _items.add(item);
        }
        _items.sort((a, b) => b.date.compareTo(a.date));
        _loaded = true;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _retryRefresh = refresh;
        _error = PortfolioDisplayFailure.from(error);
      });
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _refreshing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    key: ValueKey('holding-transactions-pull-refresh-$_contextRevision'),
    onRefresh: _refresh,
    child: ListView(
      key: const ValueKey('holding-activity-tab'),
      shrinkWrap: true,
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Text(
          AppLocalizations.of(context)!.financialTransactions,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        if (_loaded)
          Text(
            AppLocalizations.of(context)!.holdingTransactionCount(_count),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (_loaded && _items.isEmpty && _error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(AppLocalizations.of(context)!.holdingTransactionsEmpty),
          ),
        for (final item in _items)
          ActivityCard(activity: item, onTap: () => _openActivity(item)),
        if (_error != null) ...[
          Text(
            _error!.statusCode == null && _error!.kind == null
                ? AppLocalizations.of(context)!.holdingTransactionsFailed
                : _error!.message(AppLocalizations.of(context)!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton(
            onPressed: _loading
                ? null
                : () => _retryRefresh ? _refresh() : _load(),
            child: Text(AppLocalizations.of(context)!.holdingRetryTransactions),
          ),
        ],
        if (_loading && !_refreshing)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_loaded && !_loading && _error == null && _offset < _count)
          OutlinedButton(
            onPressed: _load,
            child: Text(
              AppLocalizations.of(context)!
                  .holdingLoadMore(_items.length, _count),
            ),
          ),
      ],
    ),
  );
}
