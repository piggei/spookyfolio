import 'l10n/generated/app_localizations.dart';

import 'package:material_ui/material_ui.dart';

import 'portfolio_client.dart';
import 'localized_portfolio_failure.dart';
import 'financial_read_context.dart';
import 'portfolio_allocations.dart';
import 'allocation_chart.dart';
import 'allocation_world_map.dart';

/// The shell owns the request and account/session context; the page only renders
/// Phase 1 aggregates and retains scroll/inspection state during navigation.
class AllocationsPage extends StatelessWidget {
  const AllocationsPage({
    super.key,
    required this.future,
    required this.baseCurrency,
    required this.contextRevision,
    required this.onRetry,
    this.accountName,
    this.onRefresh,
    this.refreshingFromGesture = false,
    this.parentHasError = false,
    this.presentation = false,
  }) : verifiedFuture = null;

  const AllocationsPage.verified({
    super.key,
    required this.verifiedFuture,
    required this.contextRevision,
    required this.onRetry,
    this.accountName,
    this.onRefresh,
    this.refreshingFromGesture = false,
    this.parentHasError = false,
    this.presentation = false,
  }) : future = null,
       baseCurrency = null;

  final Future<PortfolioSnapshot>? future;
  final Future<FinancialRead<PortfolioSnapshot>>? verifiedFuture;
  final String? baseCurrency;
  final String? accountName;
  final Object contextRevision;
  final VoidCallback onRetry;
  final Future<void> Function()? onRefresh;
  final bool refreshingFromGesture;
  final bool parentHasError;
  final bool presentation;

  @override
  Widget build(BuildContext context) => FutureBuilder<Object>(
    key: ValueKey(contextRevision),
    future: verifiedFuture ?? future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done &&
          !(refreshingFromGesture && snapshot.hasData)) {
        return const Center(
          key: ValueKey('allocations-loading'),
          child: CircularProgressIndicator(),
        );
      }
      if (snapshot.hasError) {
        if (parentHasError) {
          return const SizedBox.shrink();
        }
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 40),
                const SizedBox(height: 12),
                Text(AppLocalizations.of(context)!.allocationsLoadFailed),
                const SizedBox(height: 8),
                Text(
                  PortfolioDisplayFailure.from(snapshot.error)
                      .message(AppLocalizations.of(context)!),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: onRetry,
                  child: Text(AppLocalizations.of(context)!.commonRetry),
                ),
              ],
            ),
          ),
        );
      }
      final result = snapshot.requireData;
      final verified = result is FinancialRead<PortfolioSnapshot>
          ? result
          : null;

      return AllocationsContent(
        snapshot: verified?.data ?? result as PortfolioSnapshot,
        presentation:
            presentation || verified?.profile.isRestrictedView == true,
        baseCurrency: verified != null ? verified.baseCurrency : baseCurrency,
        accountName: accountName,
        onRefresh: onRefresh,
      );
    },
  );
}

class AllocationsContent extends StatefulWidget {
  const AllocationsContent({
    super.key,
    required this.snapshot,
    required this.baseCurrency,
    this.accountName,
    this.onRefresh,
    this.presentation = false,
  });
  final PortfolioSnapshot snapshot;
  final bool presentation;
  final String? baseCurrency;
  final String? accountName;
  final Future<void> Function()? onRefresh;

  @override
  State<AllocationsContent> createState() => _AllocationsContentState();
}

class _AllocationsContentState extends State<AllocationsContent> {
  late PortfolioAllocations _data;
  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant AllocationsContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.snapshot, widget.snapshot) ||
        oldWidget.baseCurrency != widget.baseCurrency ||
        oldWidget.presentation != widget.presentation) {
      _prepare();
    }
  }

  void _prepare() {
    // Choose one unit for the entire page. Restricted fractions never stand in
    // for missing monetary values inside an otherwise monetary chart.
    final hasMoney =
        widget.snapshot.holdings.any((holding) => holding.value != null) ||
        (widget.snapshot.accounts?.values.any(
              (account) => account.valueInBaseCurrency != null,
            ) ??
            false) ||
        (widget.snapshot.platforms?.values.any(
              (platform) => platform.valueInBaseCurrency != null,
            ) ??
            false) ||
        (widget.snapshot.markets?.values.any(
              (market) => market.valueInBaseCurrency != null,
            ) ??
            false) ||
        (widget.snapshot.marketsAdvanced?.values.any(
              (market) => market.valueInBaseCurrency != null,
            ) ??
            false) ||
        widget.snapshot.holdings.any(
          (holding) =>
              holding.assetProfile?.holdings?.any(
                (underlying) => underlying.valueInBaseCurrency != null,
              ) ??
              false,
        );
    final hasFractions =
        widget.snapshot.holdings.any(
          (holding) =>
              holding.valueInPercentage != null || holding.allocation != null,
        ) ||
        (widget.snapshot.accounts?.values.any(
              (account) => account.valueInPercentage != null,
            ) ??
            false) ||
        (widget.snapshot.markets?.values.any(
              (market) => market.valueInPercentage != null,
            ) ??
            false) ||
        (widget.snapshot.platforms?.values.any(
              (platform) => platform.valueInPercentage != null,
            ) ??
            false) ||
        (widget.snapshot.marketsAdvanced?.values.any(
              (market) => market.valueInPercentage != null,
            ) ??
            false);
    final unit = widget.presentation || (!hasMoney && hasFractions)
        ? AllocationUnit.fraction
        : AllocationUnit.baseCurrency;
    _data = PortfolioAllocations.fromSnapshot(
      widget.snapshot,
      unit: unit,
      baseCurrency: widget.baseCurrency,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final unit = data.byHolding.unit;
    final snapshot = widget.snapshot;
    final baseCurrency = widget.baseCurrency;
    final accountName = widget.accountName;
    bool hasMeaningfulData(AllocationBreakdown breakdown) =>
        breakdown.isAvailable &&
        breakdown.buckets.any(
          (bucket) =>
              bucket.id != unknownAllocation &&
              bucket.value != null &&
              bucket.value!.isFinite &&
              bucket.value != 0,
        );
    final showMap = hasMeaningfulData(data.worldMap);
    final showRegions = hasMeaningfulData(data.regions);
    Widget chart(String id, String title, AllocationBreakdown breakdown) =>
        !hasMeaningfulData(breakdown)
        ? const SizedBox.shrink()
        : AllocationChart(
            key: ValueKey('allocation-chart-$id'),
            id: id,
            title: title,
            data: breakdown,
            currency: baseCurrency,
          );
    final list = ListView(
      key: const PageStorageKey('allocations-page'),
      physics: widget.onRefresh == null
          ? null
          : const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          AppLocalizations.of(context)!.navigationAllocations,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          accountName == null
              ? AppLocalizations.of(context)!.accountAll
              : AppLocalizations.of(context)!
                    .portfolioAccountLabel(accountName),
        ),
        if (unit == AllocationUnit.fraction)
          Text(AppLocalizations.of(context)!.allocationsPercentOnly),
        if (snapshot.hasError)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(AppLocalizations.of(context)!.portfolioIncomplete),
          ),
        if (snapshot.holdings.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(AppLocalizations.of(context)!.allocationsNoHoldings),
          ),
        const SizedBox(height: 16),
        if (data.proportionOfNetWorth != null &&
            data.proportionOfNetWorth!.isFinite)
          AllocationPanel(
            id: 'net-worth',
            title: AppLocalizations.of(context)!.allocationsNetWorthProportion,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  allocationValue(
                    data.proportionOfNetWorth,
                    AllocationUnit.fraction,
                    null,
                    context: context,
                  ),
                  key: const ValueKey('net-worth-proportion'),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ],
            ),
          ),
        chart(
          'platform',
          AppLocalizations.of(context)!.allocationsByPlatform,
          data.byPlatform,
        ),
        chart(
          'currency',
          AppLocalizations.of(context)!.allocationsByCurrency,
          data.byCurrency,
        ),
        chart(
          'asset-class',
          AppLocalizations.of(context)!.allocationsByAssetClass,
          data.byAssetClass,
        ),
        chart(
          'holding',
          AppLocalizations.of(context)!.allocationsByHolding,
          data.byHolding,
        ),
        chart(
          'sector',
          AppLocalizations.of(context)!.allocationsBySector,
          data.bySector,
        ),
        chart(
          'continent',
          AppLocalizations.of(context)!.allocationsByContinent,
          data.byContinent,
        ),
        chart(
          'market',
          AppLocalizations.of(context)!.allocationsByMarket,
          data.byMarket,
        ),
        if (showMap || showRegions)
          AllocationPanel(
            id: 'regions',
            title: AppLocalizations.of(context)!.allocationsRegionsMap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showMap)
                  AllocationWorldMap(
                    data: data.worldMap,
                    currency: baseCurrency,
                  ),
                if (showMap && showRegions) const SizedBox(height: 12),
                if (showRegions) ...[
                  Text(
                    AppLocalizations.of(context)!
                        .allocationsRegionalClassification,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  if (data.regions.total != null)
                    Text(
                      AppLocalizations.of(context)!.allocationsRegionalTotal(
                        allocationValue(
                          data.regions.total,
                          unit,
                          baseCurrency,
                          context: context,
                        ),
                      ),
                    ),
                  if (data.regions.hasUnavailableValues &&
                      data.regions.isAvailable)
                    Text(
                      AppLocalizations.of(context)!
                          .allocationsRegionalValuesMissing,
                    ),
                  for (final bucket in data.regions.buckets)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${allocationLabel(bucket, l10n: AppLocalizations.of(context)!, category: 'market')}: ${allocationValue(bucket.value, unit, baseCurrency, context: context)}',
                      ),
                    ),
                ],
              ],
            ),
          ),
        chart(
          'country',
          AppLocalizations.of(context)!.allocationsByCountry,
          data.byCountry,
        ),
        chart(
          'account',
          AppLocalizations.of(context)!.allocationsByAccount,
          data.byAccount,
        ),
        chart(
          'etf-provider',
          AppLocalizations.of(context)!.allocationsByEtfProvider,
          data.byEtfProvider,
        ),
        if (data.byEtfHolding.holdings.any(
          (holding) =>
              holding.value != null &&
              holding.value!.isFinite &&
              holding.value != 0,
        ))
          _EtfHoldings(data: data.byEtfHolding, currency: baseCurrency),
      ],
    );

    final refresh = widget.onRefresh;
    if (refresh == null) return list;

    return RefreshIndicator(
      key: const ValueKey('allocations-pull-refresh'),
      onRefresh: refresh,
      child: list,
    );
  }
}

class _EtfHoldings extends StatefulWidget {
  const _EtfHoldings({required this.data, required this.currency});
  final EtfHoldingAnalysis data;
  final String? currency;
  @override
  State<_EtfHoldings> createState() => _EtfHoldingsState();
}

class _EtfHoldingsState extends State<_EtfHoldings> {
  bool _showAll = false;
  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final shown = _showAll ? data.holdings : data.holdings.take(5);
    return AllocationPanel(
      id: 'etf-holding',
      title: AppLocalizations.of(context)!.allocationsByEtfHolding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            AppLocalizations.of(context)!.allocationsExperimental,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.allocationsFundsValue(
              allocationValue(
                data.coveredFundValue,
                data.unit,
                widget.currency,
                context: context,
              ),
            ),
          ),
          if (data.positionsWithoutComposition.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('etf-missing-composition'),
              tilePadding: EdgeInsets.zero,
              title: Text(
                AppLocalizations.of(context)!.allocationsMissingComposition(
                  data.positionsWithoutComposition.length,
                ),
              ),
              children: [
                for (final id in data.positionsWithoutComposition)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(id),
                  ),
              ],
            ),
          if (data.holdings.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                AppLocalizations.of(context)!.allocationsNoEtfHoldings,
              ),
            ),
          for (final holding in shown)
            ExpansionTile(
              key: PageStorageKey('etf-holding-${holding.name}'),
              tilePadding: EdgeInsets.zero,
              title: Text(holding.name),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    allocationValue(
                      holding.value,
                      data.unit,
                      widget.currency,
                      context: context,
                    ),
                  ),
                  Text(
                    data.unit == AllocationUnit.fraction
                        ? AppLocalizations.of(context)!
                              .allocationsPortfolioShare(
                                allocationValue(
                                  holding.allocationInPercentage,
                                  AllocationUnit.fraction,
                                  null,
                                  context: context,
                                ),
                              )
                        : AppLocalizations.of(context)!.allocationsFundsShare(
                            allocationValue(
                              holding.allocationInPercentage,
                              AllocationUnit.fraction,
                              null,
                              context: context,
                            ),
                          ),
                  ),
                ],
              ),
              children: [
                for (final parent in holding.parents)
                  Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${parent.name} · ${parent.symbol}'),
                        Text(
                          allocationValue(
                            parent.value,
                            data.unit,
                            widget.currency,
                            context: context,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          if (data.holdings.length > 5)
            TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(
                _showAll
                    ? AppLocalizations.of(context)!.allocationsFewerHoldings
                    : AppLocalizations.of(context)!
                          .allocationsAllHoldings(data.holdings.length),
              ),
            ),
          const SizedBox(height: 8),
          Text(AppLocalizations.of(context)!.allocationsEtfLimit),
        ],
      ),
    );
  }
}
