import 'l10n/generated/app_localizations.dart';
import 'localized_activity.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'asset_lookup_models.dart';
import 'portfolio_client.dart';

class AssetLookupSheet extends StatefulWidget {
  const AssetLookupSheet({
    super.key,
    required this.serverUrl,
    required this.jwt,
    this.client,
    this.portfolioAssets = const [],
    this.resolveIncompletePortfolioAssets = false,
    this.title,
    this.selectingInstrument = false,
  });

  final String serverUrl;
  final String jwt;
  final PortfolioClient? client;
  final List<AssetLookupItem> portfolioAssets;
  final bool resolveIncompletePortfolioAssets;
  final String? title;
  final bool selectingInstrument;

  @override
  State<AssetLookupSheet> createState() => _AssetLookupSheetState();
}

class _AssetLookupSheetState extends State<AssetLookupSheet> {
  AppLocalizations get l10n => AppLocalizations.of(context)!;
  final _controller = TextEditingController();

  Timer? _debounce;
  int _generation = 0;
  bool _loading = false;
  ActivityLookupFailure? _error;
  List<AssetLookupItem> _items = [];
  List<AssetLookupItem>? _resolvedCandidates;

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    final generation = ++_generation;

    if (query.trim().isEmpty) {
      setState(() {
        _resolvedCandidates = null;
        _items = [];
        _error = null;
        _loading = false;
      });
      return;
    }

    setState(() {
      _resolvedCandidates = null;
      _items = [];
      _error = null;
      _loading = true;
    });

    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _search(query, generation),
    );
  }

  Future<void> _search(String query, int generation) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await (widget.client ?? PortfolioClient()).lookupAssets(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        query: query,
      );

      if (!mounted || generation != _generation) return;

      setState(() {
        _items = result.items;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;

      setState(() {
        _items = [];
        _error = ActivityLookupFailure(
          ActivityLookupFailureKind.search,
          ActivityDisplayFailure.from(error),
        );
      });
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  bool _isComplete(AssetLookupItem item) =>
      item.canFilter && RegExp(r'^[A-Za-z]{3}$').hasMatch(item.currency);

  Future<void> _resolvePortfolioAsset(AssetLookupItem item) async {
    _debounce?.cancel();
    final generation = ++_generation;

    setState(() {
      _resolvedCandidates = null;
      _loading = true;
      _error = null;
    });

    try {
      final result = await (widget.client ?? PortfolioClient()).lookupAssets(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        query: item.symbol,
      );

      if (!mounted || generation != _generation) return;

      final unique = <String, AssetLookupItem>{};

      for (final candidate in result.items) {
        if (!_isComplete(candidate) ||
            candidate.symbol != item.symbol ||
            (item.dataSource != null &&
                candidate.dataSource != item.dataSource)) {
          continue;
        }

        final key =
            '${candidate.dataSource}:${candidate.symbol}:${candidate.currency}';
        unique.putIfAbsent(key, () => candidate);
      }

      final candidates = unique.values.toList();

      if (candidates.length == 1) {
        Navigator.of(context).pop(candidates.single);
        return;
      }

      setState(() {
        _resolvedCandidates = candidates.length > 1 ? candidates : null;
        _error = candidates.isEmpty
            ? const ActivityLookupFailure(ActivityLookupFailureKind.metadata)
            : null;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;

      setState(() {
        _error = ActivityLookupFailure(
          ActivityLookupFailureKind.resolve,
          ActivityDisplayFailure.from(error),
        );
      });
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showingPortfolio = _controller.text.trim().isEmpty;
    final visibleItems =
        _resolvedCandidates ??
        (showingPortfolio ? widget.portfolioAssets : _items);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title ??
                    (widget.selectingInstrument
                        ? l10n.activitySelectInstrument
                        : l10n.activityLookupTitle),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _controller,
                autofocus: widget.portfolioAssets.isEmpty,
                onChanged: _onQueryChanged,
                onSubmitted: (query) {
                  _debounce?.cancel();
                  final generation = ++_generation;
                  if (query.trim().isEmpty) {
                    _onQueryChanged('');
                  } else {
                    _search(query, generation);
                  }
                },
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: l10n.activityLookupSearch,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: l10n.activityClearSearch,
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _controller.clear();
                      _onQueryChanged('');
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_resolvedCandidates != null) ...[
                Row(
                  children: [
                    Expanded(child: Text(l10n.activityLookupMultiple)),
                    TextButton(
                      onPressed: () {
                        _debounce?.cancel();
                        ++_generation;
                        setState(() {
                          _resolvedCandidates = null;
                          _error = null;
                          _loading = false;
                        });
                      },
                      child: Text(l10n.activityBackToPortfolio),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(child: Text(_error!.message(l10n)))
                    : visibleItems.isEmpty
                    ? Center(
                        child: Text(
                          showingPortfolio
                              ? l10n.activityLookupPrompt
                              : l10n.activityLookupEmpty,
                        ),
                      )
                    : ListView.builder(
                        itemCount: visibleItems.length,
                        itemBuilder: (context, index) {
                          final item = visibleItems[index];
                          return ListTile(
                            enabled:
                                _isComplete(item) ||
                                (widget.resolveIncompletePortfolioAssets &&
                                    showingPortfolio &&
                                    _resolvedCandidates == null),
                            title: Text(item.name ?? item.symbol),
                            subtitle: Text(
                              item.currency.isEmpty
                                  ? item.symbol
                                  : '${item.symbol} · ${item.currency}',
                            ),
                            trailing: item.canFilter
                                ? Text(item.dataSource!)
                                : Tooltip(
                                    message:
                                        l10n.activityAssetMetadataUnavailable,
                                    child: const Icon(Icons.info_outline),
                                  ),
                            onTap: _isComplete(item)
                                ? () => Navigator.of(context).pop(item)
                                : widget.resolveIncompletePortfolioAssets &&
                                      showingPortfolio &&
                                      _resolvedCandidates == null
                                ? () => _resolvePortfolioAsset(item)
                                : null,
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
