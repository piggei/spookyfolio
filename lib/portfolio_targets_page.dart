import 'l10n/generated/app_localizations.dart';

import 'package:material_ui/material_ui.dart';

import 'allocation_chart.dart';
import 'localized_portfolio_labels.dart';
import 'localized_portfolio_failure.dart';
import 'financial_read_context.dart';
import 'portfolio_allocations.dart';
import 'portfolio_targets_calculator.dart';
import 'portfolio_targets_service.dart';

class PortfolioTargetsPage extends StatelessWidget {
  const PortfolioTargetsPage({
    super.key,
    required this.future,
    required this.contextRevision,
    required this.onRetry,
    required this.onAccountChanged,
    this.onRefresh,
    this.refreshingFromGesture = false,
    this.presentation = false,
  });

  final Future<FinancialRead<PortfolioTargetsData>> future;
  final Object contextRevision;
  final VoidCallback onRetry;
  final ValueChanged<String?> onAccountChanged;
  final Future<void> Function()? onRefresh;
  final bool refreshingFromGesture;
  final bool presentation;

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<FinancialRead<PortfolioTargetsData>>(
        key: ValueKey(contextRevision),
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done &&
              !(refreshingFromGesture && snapshot.hasData)) {
            return const Center(
              key: ValueKey('goals-loading'),
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            final failure = PortfolioDisplayFailure.from(snapshot.error);
            return Center(
              key: const ValueKey('goals-error'),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 40),
                    const SizedBox(height: 12),
                    Text(AppLocalizations.of(context)!.goalsLoadFailed),
                    const SizedBox(height: 8),
                    Text(
                      failure.statusCode == null && failure.kind == null
                          ? AppLocalizations.of(context)!.goalsConnectionHint
                          : failure.message(AppLocalizations.of(context)!),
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

          final read = snapshot.requireData;

          return PortfolioTargetsContent(
            data: read.data,
            presentation: presentation || read.profile.isRestrictedView,
            baseCurrency: read.baseCurrency,
            onAccountChanged: onAccountChanged,
            onRefresh: onRefresh,
            onRetry: onRetry,
            busy:
                refreshingFromGesture ||
                snapshot.connectionState != ConnectionState.done,
          );
        },
      );
}

class PortfolioTargetsContent extends StatelessWidget {
  const PortfolioTargetsContent({
    super.key,
    required this.data,
    required this.baseCurrency,
    required this.onAccountChanged,
    required this.onRetry,
    this.onRefresh,
    this.busy = false,
    this.presentation = false,
  });

  final PortfolioTargetsData data;
  final String? baseCurrency;
  final ValueChanged<String?> onAccountChanged;
  final VoidCallback onRetry;
  final Future<void> Function()? onRefresh;
  final bool busy;
  final bool presentation;

  String _percent(BuildContext context, double value) =>
      allocationValue(value, AllocationUnit.fraction, null, context: context);

  String _money(BuildContext context, double value) => presentation
      ? '••••••'
      : allocationValue(
          value,
          AllocationUnit.baseCurrency,
          baseCurrency,
          context: context,
        );

  String? _readMessage(AppLocalizations l10n) => switch (data.status) {
    PortfolioTargetsReadStatus.ready => null,
    PortfolioTargetsReadStatus.restricted => l10n.goalsRestricted,
    PortfolioTargetsReadStatus.notConfigured => l10n.goalsNotConfigured,
    PortfolioTargetsReadStatus.invalidConfiguration => l10n.goalsInvalid,
    PortfolioTargetsReadStatus.unsupportedVersion => l10n.goalsUnsupported,
    PortfolioTargetsReadStatus.valuationError => l10n.goalsIncompleteValuations,
  };

  String? _calculationMessage(
    AppLocalizations l10n,
    TargetAllocationResult? result,
  ) => switch (result?.status) {
    TargetAllocationStatus.ready => null,
    TargetAllocationStatus.empty => l10n.goalsEmpty,
    TargetAllocationStatus.unavailable => l10n.goalsValuesUnavailable,
    TargetAllocationStatus.inconsistent => l10n.goalsInconsistent,
    TargetAllocationStatus.unsupported => l10n.goalsUnsupportedExposures,
    null => l10n.goalsComparisonUnavailable,
  };

  Widget _message(BuildContext context, String message, {bool retry = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            Icon(
              Icons.info_outline,
              size: 32,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (retry) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: busy ? null : onRetry,
                child: Text(AppLocalizations.of(context)!.commonRetry),
              ),
            ],
          ],
        ),
      );

  Widget _accountSelector(BuildContext context) {
    if (data.accounts.length < 2 && data.accountId == null) {
      final selected = data.accounts.where(
        (account) => account.id == data.accountId,
      );

      return Text(
        selected.isEmpty
            ? AppLocalizations.of(context)!.accountAll
            : AppLocalizations.of(context)!
                  .portfolioAccountLabel(selected.first.name),
      );
    }

    return InputDecorator(
      decoration: InputDecoration(
        labelText: AppLocalizations.of(context)!.accountSelect,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: const ValueKey('goals-account-selector'),
          isExpanded: true,
          value: data.accountId ?? '',
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(AppLocalizations.of(context)!.accountAll),
            ),
            for (final account in data.accounts)
              DropdownMenuItem(
                value: account.id,
                child: Text(
                  '${account.name} (${account.currency})',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) => onAccountChanged(
                  value == null || value.isEmpty ? null : value,
                ),
        ),
      ),
    );
  }

  Widget _metric(BuildContext context, String label, String value, String id) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 2),
            Text(
              value,
              key: ValueKey(id),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final target = data.target;
    final result = data.result;
    final readMessage = _readMessage(AppLocalizations.of(context)!);
    final calculationMessage = _calculationMessage(
      AppLocalizations.of(context)!,
      result,
    );

    final list = ListView(
      key: const PageStorageKey('goals-page'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(
          AppLocalizations.of(context)!.navigationGoals,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        if (target != null) ...[
          AllocationPanel(
            id: 'goals-target',
            title: AppLocalizations.of(context)!.goalsTarget,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  target.name,
                  key: const ValueKey('goals-target-name'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  AppLocalizations.of(
                    context,
                  )!.goalsAllowedDeviation(_percent(context, target.tolerance)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _accountSelector(context),
          const SizedBox(height: 16),
        ],
        if (readMessage != null)
          _message(
            context,
            readMessage,
            retry: data.status == PortfolioTargetsReadStatus.valuationError,
          )
        else if (calculationMessage != null)
          _message(
            context,
            calculationMessage,
            retry:
                result?.status == TargetAllocationStatus.inconsistent ||
                result?.status == TargetAllocationStatus.unavailable,
          )
        else if (result != null) ...[
          AllocationPanel(
            id: 'goals-summary',
            title: AppLocalizations.of(context)!.goalsComparison,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _metric(
                  context,
                  AppLocalizations.of(context)!.portfolioValue,
                  _money(context, result.totalValue),
                  'goals-total-value',
                ),
                const Divider(),
                _metric(
                  context,
                  AppLocalizations.of(context)!.goalsTotalDrift,
                  _percent(context, result.totalDrift),
                  'goals-total-drift',
                ),
                _metric(
                  context,
                  AppLocalizations.of(context)!.goalsMaximumDeviation,
                  _percent(context, result.maxDrift),
                  'goals-max-drift',
                ),
                _metric(
                  context,
                  AppLocalizations.of(context)!.goalsOutsideCount,
                  '${result.outOfToleranceCount}',
                  'goals-outside-tolerance',
                ),
              ],
            ),
          ),
          AllocationPanel(
            id: 'goals-comparison',
            title: AppLocalizations.of(context)!.goalsActualTarget,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _GoalsLegend(),
                const SizedBox(height: 16),
                for (final row in result.rows)
                  if (row.actual != 0 || row.target != 0)
                    _GoalsAllocationRow(row: row),
              ],
            ),
          ),
          if (result.unclassifiedValue > 0)
            AllocationPanel(
              id: 'goals-unclassified',
              title: AppLocalizations.of(context)!.goalsUnclassifiedAssets,
              child: Text(
                AppLocalizations.of(context)!.goalsUnclassifiedValue(
                  _money(context, result.unclassifiedValue),
                ),
              ),
            ),
        ],
      ],
    );

    final refresh = onRefresh;

    if (refresh == null) return list;

    return RefreshIndicator(
      key: const ValueKey('goals-pull-refresh'),
      onRefresh: refresh,
      child: list,
    );
  }
}

class _GoalsLegend extends StatelessWidget {
  const _GoalsLegend();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    Widget item(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(label),
      ],
    );

    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        item(colors.primary, AppLocalizations.of(context)!.goalsActual),
        item(
          colors.outline,
          AppLocalizations.of(context)!.goalsTargetAllocation,
        ),
      ],
    );
  }
}

class _GoalsAllocationRow extends StatelessWidget {
  const _GoalsAllocationRow({required this.row});

  final TargetAllocationRow row;

  String _percent(BuildContext context, double value) =>
      allocationValue(value, AllocationUnit.fraction, null, context: context);

  String _drift(BuildContext context) {
    final value = _percent(context, row.drift.abs()).replaceAll('%', '').trim();

    final sign = row.drift > 0
        ? '+'
        : row.drift < 0
        ? '\u2212'
        : '';

    return AppLocalizations.of(context)!.goalsPercentagePoints('$sign$value');
  }

  Widget _bar(BuildContext context, double value, Color color, String label) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(_percent(context, value)),
            ],
          ),
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: value.clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
              color: color,
              backgroundColor: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      key: ValueKey('goals-row-${row.assetClass}'),
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            localizeAssetClass(AppLocalizations.of(context)!, row.assetClass),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          _bar(
            context,
            row.actual,
            colors.primary,
            AppLocalizations.of(context)!.goalsActual,
          ),
          const SizedBox(height: 8),
          _bar(
            context,
            row.target,
            colors.outline,
            AppLocalizations.of(context)!.goalsTargetAllocation,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                _drift(context),
                key: ValueKey('goals-drift-${row.assetClass}'),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: row.outOfTolerance ? colors.error : colors.onSurface,
                ),
              ),
              Text(
                row.outOfTolerance
                    ? AppLocalizations.of(context)!.goalsOutsideTolerance
                    : AppLocalizations.of(context)!.goalsWithinTolerance,
                style: TextStyle(
                  color: row.outOfTolerance
                      ? colors.error
                      : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
