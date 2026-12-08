import 'l10n/generated/app_localizations.dart';

import 'display_format.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;

import 'portfolio_allocations.dart';
import 'localized_portfolio_labels.dart';

String allocationValue(
  double? value,
  AllocationUnit unit,
  String? currency, {
  BuildContext? context,
}) {
  final l10n = context == null
      ? lookupAppLocalizations(const Locale('en'))
      : AppLocalizations.of(context)!;
  if (value == null) return l10n.allocationUnavailable;
  final format = context == null
      ? DisplayFormat(WidgetsBinding.instance.platformDispatcher.locale)
      : DisplayFormat.of(context);
  if (unit == AllocationUnit.fraction) return format.percent(value);
  return format.money(
    value,
    currency == null || currency.isEmpty
        ? l10n.allocationCurrencyMissing
        : currency,
  );
}

String allocationLabel(
  AllocationBucket bucket, {
  AppLocalizations? l10n,
  String? category,
  bool subclass = false,
}) {
  final messages = l10n ?? lookupAppLocalizations(const Locale('en'));
  if (bucket.id == unknownAllocation && bucket.label == unknownAllocation) {
    return messages.allocationUnknown;
  }
  return switch (category) {
    'asset-class' =>
      subclass
          ? localizeAssetSubclass(messages, bucket.id, fallback: bucket.label)
          : localizeAssetClass(messages, bucket.id, fallback: bucket.label),
    'sector' => localizeSector(messages, bucket.id, fallback: bucket.label),
    'continent' => localizeContinent(
      messages,
      bucket.id,
      fallback: bucket.label,
    ),
    'market' => localizeMarket(messages, bucket.id, fallback: bucket.label),
    'country' => localizeCountry(messages, bucket.id, fallback: bucket.label),
    _ => bucket.label,
  };
}

class AllocationPanel extends StatelessWidget {
  const AllocationPanel({
    super.key,
    required this.id,
    required this.title,
    required this.child,
  });
  final String id;
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(
    key: ValueKey('allocation-card-$id'),
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );
}

/// Classification completeness is independent of whether a numeric sum exists.
class AllocationStatus extends StatelessWidget {
  const AllocationStatus({
    super.key,
    required this.data,
    required this.currency,
  });
  final AllocationBreakdown data;
  final String? currency;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!data.isAvailable)
        Text(AppLocalizations.of(context)!.allocationBreakdownUnavailable)
      else ...[
        if (data.hasIncompleteClassifications)
          Text(AppLocalizations.of(context)!.allocationIncompleteWeights),
        if (data.hasUnavailableValues)
          Text(AppLocalizations.of(context)!.allocationValuesMissing),
        if (data.buckets.isNotEmpty && data.total != null)
          Text(
            AppLocalizations.of(context)!.allocationTotalExposure(
              allocationValue(
                data.total,
                data.unit,
                currency,
                context: context,
              ),
            ),
          ),
        if (data.hasIncompleteClassifications && data.bucketTotal != null)
          Text(
            AppLocalizations.of(context)!.allocationBucketSum(
              allocationValue(
                data.bucketTotal,
                data.unit,
                currency,
                context: context,
              ),
            ),
          ),
      ],
    ],
  );
}

/// Donut slices show proportions only when a reliable positive total exists.
/// Incomplete or unavailable distributions retain an inspectable legend without
/// manufacturing a 100% allocation.
class AllocationChart extends StatefulWidget {
  const AllocationChart({
    super.key,
    required this.id,
    required this.title,
    required this.data,
    required this.currency,
  });
  final String id;
  final String title;
  final AllocationBreakdown data;
  final String? currency;
  @override
  State<AllocationChart> createState() => _AllocationChartState();
}

class _AllocationChartState extends State<AllocationChart> {
  bool _showAll = false;
  Map<String, Color> _colors = const {};

  Color _colorFor(AllocationBucket bucket) {
    final scheme = Theme.of(context).colorScheme;
    if (bucket.id == unknownAllocation) return scheme.outline;
    if (bucket.value != null && bucket.value! < 0) return scheme.error;
    return _colors[bucket.id] ?? _bucketColor(scheme, bucket);
  }

  Future<void> _inspect(AllocationBucket bucket, {bool nested = false}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  allocationLabel(
                    bucket,
                    l10n: AppLocalizations.of(context)!,
                    category: widget.id,
                    subclass: nested,
                  ),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SelectableText(
                  allocationValue(
                    bucket.value,
                    widget.data.unit,
                    widget.currency,
                    context: context,
                  ),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                Text(
                  AppLocalizations.of(context)!.allocationIdentifier(bucket.id),
                ),
                if (bucket.dataSources.isNotEmpty)
                  Text(
                    AppLocalizations.of(context)!
                        .allocationDataSources(bucket.dataSources.join(', ')),
                  ),
                if (bucket.dataSources.length > 1)
                  Text(AppLocalizations.of(context)!.allocationCombinedSymbol),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(AppLocalizations.of(context)!.allocationClose),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _entry(AllocationBucket bucket, {bool nested = false}) {
    final color = _colorFor(bucket);
    final description =
        '${allocationLabel(bucket, l10n: AppLocalizations.of(context)!, category: widget.id, subclass: nested)}, ${allocationValue(bucket.value, widget.data.unit, widget.currency, context: context)}';
    return Padding(
      padding: EdgeInsets.only(left: nested ? 16 : 0, top: 4, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: description,
            excludeSemantics: true,
            onTap: () => _inspect(bucket, nested: nested),
            child: InkWell(
              key: ValueKey('allocation-row-${widget.id}-${bucket.id}'),
              onTap: () => _inspect(bucket, nested: nested),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 5, right: 8),
                          child: Icon(Icons.circle, size: 10, color: color),
                        ),
                        Expanded(
                          child: Text(
                            allocationLabel(
                              bucket,
                              l10n: AppLocalizations.of(context)!,
                              category: widget.id,
                              subclass: nested,
                            ),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.info_outline, size: 16),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(
                        left: 18,
                        top: 2,
                        bottom: 6,
                      ),
                      child: Text(
                        allocationValue(
                          bucket.value,
                          widget.data.unit,
                          widget.currency,
                          context: context,
                        ),
                        key: ValueKey(
                          'allocation-value-${widget.id}-${bucket.id}',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (bucket.children.isNotEmpty)
            ExpansionTile(
              key: PageStorageKey(
                'allocation-subclasses-${widget.id}-${bucket.id}',
              ),
              title: Text(
                AppLocalizations.of(context)!
                    .allocationSubclasses(bucket.children.length),
              ),
              tilePadding: const EdgeInsets.only(left: 16),
              children: [
                for (final child in bucket.children)
                  _entry(child, nested: true),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    _colors = _allocateBucketColors(data.buckets);
    final shown = _showAll ? data.buckets : data.buckets.take(5);
    return AllocationPanel(
      id: widget.id,
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data.basis != AllocationBasis.portfolio) ...[
            Text(switch (data.basis) {
              AllocationBasis.nonCashHoldings => AppLocalizations.of(
                context,
              )!.allocationExcludesCash,
              AllocationBasis.serverMarkets => AppLocalizations.of(
                context,
              )!.allocationMarketBasis,
              AllocationBasis.fundsWithComposition => AppLocalizations.of(
                context,
              )!.allocationFundsBasis,
              AllocationBasis.portfolio => '',
            }, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 6),
          ],
          // A quantified Unknown slice already explains a complete donut.
          // Retain diagnostics only for genuinely unavailable/inconsistent data.
          if (!((widget.id == 'sector' || widget.id == 'continent') &&
              data.isAvailable &&
              data.total != null &&
              !data.hasIncompleteClassifications &&
              !data.hasUnavailableValues))
            AllocationStatus(data: data, currency: widget.currency),
          if (data.isAvailable && data.buckets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(AppLocalizations.of(context)!.allocationNoData),
            ),
          if (data.isAvailable && data.buckets.isNotEmpty)
            _DonutChart(
              data: data,
              colorFor: _colorFor,
            ),
          for (final bucket in shown) _entry(bucket),
          if (data.buckets.length > 5)
            TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(
                _showAll
                    ? AppLocalizations.of(context)!.allocationFewerCategories
                    : AppLocalizations.of(context)!
                          .allocationAllCategories(data.buckets.length),
              ),
            ),
        ],
      ),
    );
  }
}

const _allocationPalette = <Color>[
  Color(0xFF8B5CF6),
  Color(0xFFF59E0B),
  Color(0xFF0891B2),
  Color(0xFFE87986),
  Color(0xFF65A30D),
  Color(0xFF2563EB),
  Color(0xFFD946EF),
  Color(0xFFB45309),
];

int _bucketColorIndex(String id) {
  var hash = 0;
  for (final code in id.codeUnits) {
    hash = (hash * 31 + code) & 0x7fffffff;
  }
  return hash % _allocationPalette.length;
}

Map<String, Color> _allocateBucketColors(List<AllocationBucket> buckets) {
  final ids = buckets
      .where((bucket) =>
          bucket.id != unknownAllocation &&
          (bucket.value == null || bucket.value! >= 0))
      .map((bucket) => bucket.id)
      .toSet()
      .toList()
    ..sort();
  final occupied = <int>{};
  final assigned = <String, Color>{};
  for (final id in ids) {
    var index = _bucketColorIndex(id);
    while (occupied.contains(index) &&
        occupied.length < _allocationPalette.length) {
      index = (index + 1) % _allocationPalette.length;
    }
    occupied.add(index);
    assigned[id] = _allocationPalette[index];
  }
  return assigned;
}

Color _bucketColor(ColorScheme scheme, AllocationBucket bucket) {
  if (bucket.id == unknownAllocation) return scheme.outline;
  if (bucket.value != null && bucket.value! < 0) return scheme.error;
  return _allocationPalette[_bucketColorIndex(bucket.id)];
}

class _DonutChart extends StatelessWidget {
  const _DonutChart({required this.data, required this.colorFor});
  final AllocationBreakdown data;
  final Color Function(AllocationBucket) colorFor;

  @override
  Widget build(BuildContext context) {
    final total = data.total;
    // A donut is a part-to-whole chart. Null values, incomplete weights,
    // non-positive totals or negative components do not define a reliable whole.
    final canDraw =
        data.isAvailable &&
        !data.hasIncompleteClassifications &&
        !data.hasUnavailableValues &&
        total != null &&
        total.isFinite &&
        total > 0 &&
        (data.unit != AllocationUnit.fraction || (total - 1).abs() < 1e-6) &&
        data.buckets.every((b) => b.value != null && b.value! >= 0);
    if (!canDraw) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(AppLocalizations.of(context)!.allocationChartUnavailable),
      );
    }
    final parts = data.buckets.where((b) => b.value! > 0).toList();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: SizedBox.square(
          dimension: 214,
          child: Semantics(
            label: AppLocalizations.of(context)!.allocationDonutSemantics,
            image: true,
            child: CustomPaint(
              key: const ValueKey('allocation-donut'),
              painter: _DonutPainter(
                parts: parts,
                total: total,
                colors: parts.map(colorFor).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.parts,
    required this.total,
    required this.colors,
  });
  final List<AllocationBucket> parts;
  final double total;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) * .40;
    final stroke = math.min(size.width, size.height) * .15;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    var start = -math.pi / 2;
    for (var i = 0; i < parts.length; i++) {
      final sweep = 2 * math.pi * (parts[i].value! / total);
      if (!sweep.isFinite || sweep <= 0) continue;
      final gap = math.min(0.012, sweep * 0.20);
      canvas.drawArc(
        rect,
        start + gap / 2,
        sweep - gap,
        false,
        paint..color = colors[i],
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.total != total ||
      !listEquals(old.parts, parts) ||
      !listEquals(old.colors, colors);
}
