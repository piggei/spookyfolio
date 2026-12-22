import 'l10n/generated/app_localizations.dart';
import 'localized_activity.dart';
import 'activity_data_changes.dart';
import 'display_format.dart';
import 'activity_financial_summary.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';

import 'asset_lookup_models.dart';
import 'activity_detail_page.dart';
import 'activity_editor_page.dart';
import 'activity_create_route.dart';
import 'activity_editor_result.dart';
import 'activity_management_service.dart';
import 'asset_lookup_sheet.dart';
import 'activity_models.dart';
import 'portfolio_client.dart';

/// Lazy, paginated activity list. Remains mounted inside MobileShell's IndexedStack.
class ActivityFeed extends StatefulWidget {
  const ActivityFeed({
    super.key,
    required this.serverUrl,
    required this.jwt,
    required this.active,
    this.enableAssetFilter = false,
    this.presentation = false,
    this.baseCurrency = '',
    this.accountId,
    this.portfolioHoldings = const [],
    this.isGhostfolioNg = false,
    this.sessionLease,
    this.profile,
    this.client,
    this.activityService,
  });

  final String serverUrl;
  final String jwt;
  final bool active;
  final bool enableAssetFilter;
  final bool presentation;
  final String baseCurrency;
  final String? accountId;
  final List<PortfolioHolding> portfolioHoldings;
  final bool isGhostfolioNg;
  final ActivitySessionLease? sessionLease;
  final GhostfolioProfile? profile;
  final PortfolioClient? client;
  final ActivityManagementService? activityService;

  @override
  State<ActivityFeed> createState() => ActivityFeedState();
}

class ActivityFeedState extends State<ActivityFeed>
    with ActivityDataObserver<ActivityFeed> {
  static const _pageSize = 40;
  final _items = <PortfolioActivity>[];
  final _ids = <String>{};
  int _count = 0;
  int _offset = 0;
  bool _started = false;
  bool _openingEditor = false;

  bool get _restricted =>
      widget.presentation || widget.profile?.isRestrictedView == true;
  int _editorGeneration = 0;
  bool _loading = false;
  ActivityDisplayFailure? _error;
  int _generation = 0;
  String? _assetDataSource;
  String? _assetSymbol;
  String? _assetName;

  @override
  void initState() {
    super.initState();
    if (widget.active) _loadAfterFrame();
  }

  @override
  void didUpdateWidget(covariant ActivityFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    final contextChanged =
        widget.jwt != oldWidget.jwt ||
        widget.serverUrl != oldWidget.serverUrl ||
        widget.accountId != oldWidget.accountId ||
        !identical(widget.sessionLease, oldWidget.sessionLease);

    if (contextChanged) {
      _editorGeneration++;
      _openingEditor = false;
      _assetDataSource = null;
      _assetSymbol = null;
      _assetName = null;
      _reset();
    } else if (oldWidget.active &&
        !widget.active &&
        widget.enableAssetFilter &&
        _assetDataSource != null) {
      _clearAssetFilter();
    }

    if (widget.active && !_started) _loadAfterFrame();
  }

  @override
  void activityDataInvalidated() {
    _reset();
    if (widget.active) _loadAfterFrame();
  }

  Future<void> _confirmed(ActivityEditorResult result) async {
    final changes = ActivityDataScope.read(context);
    if (changes == null) {
      await refresh();
    } else if (result == ActivityEditorResult.outcomeUnknown) {
      changes.uncertain();
    } else {
      changes.confirmed(result);
    }
  }

  void _loadAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active && !_started) _load();
    });
  }

  void _reset() {
    _generation++;
    _items.clear();
    _ids.clear();
    _count = 0;
    _offset = 0;
    _started = false;
    _loading = false;
    _error = null;
  }

  void _clearAssetFilter() {
    if (_assetDataSource == null && _assetSymbol == null) return;

    _assetDataSource = null;
    _assetSymbol = null;
    _assetName = null;
    _reset();
  }

  Future<void> _openAssetFilter() async {
    final selected = await showModalBottomSheet<AssetLookupItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AssetLookupSheet(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        client: widget.client,
      ),
    );

    if (!mounted || selected == null || !selected.canFilter) return;

    if (selected.dataSource == _assetDataSource &&
        selected.symbol == _assetSymbol) {
      return;
    }

    setState(() {
      _assetDataSource = selected.dataSource;
      _assetSymbol = selected.symbol;
      _assetName = selected.name ?? selected.symbol;
      _reset();
    });

    _load();
  }

  void _removeAssetFilter() {
    if (_assetDataSource == null) return;

    setState(() {
      _assetDataSource = null;
      _assetSymbol = null;
      _assetName = null;
      _reset();
    });

    _load();
  }

  Future<void> _openActivity(PortfolioActivity activity) async {
    final originalLease = widget.sessionLease;
    final originalServerUrl = widget.serverUrl;
    final originalJwt = widget.jwt;

    final result = await Navigator.of(context).push<ActivityEditorResult>(
      MaterialPageRoute(
        builder: (_) => ActivityDetailPage(
          activityId: activity.id,
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
          baseCurrency: widget.baseCurrency,
          client: widget.client,
          profile: widget.profile,
          sessionLease: widget.sessionLease,
          isGhostfolioNg: widget.isGhostfolioNg,
          activityService: widget.activityService,
        ),
      ),
    );

    if ((result == ActivityEditorResult.updated ||
            result == ActivityEditorResult.deleted ||
            result == ActivityEditorResult.outcomeUnknown) &&
        mounted &&
        originalLease != null &&
        originalLease.isValid &&
        identical(originalLease, widget.sessionLease) &&
        originalServerUrl == widget.serverUrl &&
        originalJwt == widget.jwt) {
      await _confirmed(result!);
    }
  }

  Future<void> _openDraftEditor() async {
    if (_restricted || widget.profile == null || _openingEditor) return;

    final originalLease = widget.sessionLease;
    final server = widget.serverUrl, jwt = widget.jwt;
    final generation = ++_editorGeneration;
    _openingEditor = true;
    bool sessionCurrent() =>
        mounted &&
        (originalLease?.isValid ?? true) &&
        identical(originalLease, widget.sessionLease) &&
        server == widget.serverUrl &&
        jwt == widget.jwt;
    bool current() => generation == _editorGeneration && sessionCurrent();
    GhostfolioProfile profile;
    try {
      profile = await (widget.client ?? PortfolioClient()).getProfile(
        serverUrl: server,
        jwt: jwt,
      );
    } catch (_) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Builder(
              builder: (snackContext) => Text(
                AppLocalizations.of(snackContext)!.activityVerifyContextFailed,
              ),
            ),
          ),
        );
      }
      return;
    } finally {
      if (generation == _editorGeneration) _openingEditor = false;
    }
    if (!mounted ||
        _restricted ||
        profile.isRestrictedView ||
        !current() ||
        originalLease != null && !originalLease.isValid ||
        !identical(originalLease, widget.sessionLease) ||
        server != widget.serverUrl ||
        jwt != widget.jwt) {
      return;
    }
    ActivityEditorResult? editorResult;

    final result = await Navigator.of(context).push<ActivityEditorResult>(
      ActivityCreateRoute(
        result: () => editorResult,
        builder: (editorContext) => ActivityEditorPage(
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
          client: widget.client,
          activityService: widget.activityService,
          initialAccountId: widget.accountId,
          portfolioHoldings: widget.portfolioHoldings,
          isGhostfolioNg: widget.isGhostfolioNg,
          sessionLease: widget.sessionLease,
          baseCurrency: profile.baseCurrency,
          onResultChanged: (value) {
            if (sessionCurrent() &&
                value == ActivityEditorResult.created &&
                originalLease != null &&
                originalLease.isValid &&
                identical(originalLease, widget.sessionLease)) {
              editorResult = value;
            }
          },
        ),
      ),
    );

    if (!mounted ||
        !sessionCurrent() ||
        result != ActivityEditorResult.created ||
        originalLease == null ||
        !originalLease.isValid ||
        !identical(originalLease, widget.sessionLease)) {
      return;
    }

    await _confirmed(result!);
  }

  Future<void> refresh() => _load(refresh: true);

  Future<void> _load({bool refresh = false}) async {
    if (refresh) {
      _reset();
    } else if (_loading) {
      return;
    }
    final generation = _generation;
    final skip = _offset;
    setState(() {
      _started = true;
      _loading = true;
      _error = null;
    });
    try {
      final api = widget.client ?? PortfolioClient();
      final accountId = widget.accountId;

      final result = _assetDataSource != null && _assetSymbol != null
          ? await api.getFilteredActivities(
              serverUrl: widget.serverUrl,
              jwt: widget.jwt,
              accountId: accountId,
              dataSource: _assetDataSource,
              symbol: _assetSymbol,
              skip: skip,
              take: _pageSize,
            )
          : accountId == null
          ? await api.getActivities(
              serverUrl: widget.serverUrl,
              jwt: widget.jwt,
              skip: skip,
              take: _pageSize,
            )
          : await api.getActivitiesForAccount(
              serverUrl: widget.serverUrl,
              jwt: widget.jwt,
              accountId: accountId,
              skip: skip,
              take: _pageSize,
            );
      if (!mounted || generation != _generation) return;
      setState(() {
        _count = result.count;
        _offset += result.activities.length;
        for (final item in result.activities) {
          if (_ids.add(item.id)) _items.add(item);
        }
        _items.sort((a, b) => b.date.compareTo(a.date));
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = ActivityDisplayFailure.from(error));
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final more = _offset < _count;
    return RefreshIndicator(
      key: const ValueKey('activity-pull-refresh'),
      onRefresh: refresh,
      child: ListView(
        key: const ValueKey('activity-page'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.activityCount(_count),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              if (widget.profile != null && !_restricted)
                IconButton(
                  key: const ValueKey('add-activity'),
                  tooltip: l10n.activityAdd,
                  onPressed: _openDraftEditor,
                  icon: const Icon(Icons.add),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (widget.enableAssetFilter) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _openAssetFilter,
                    icon: const Icon(Icons.filter_alt_outlined),
                    label: Text(_assetName ?? l10n.activityFilterByAsset),
                  ),
                ),
                if (_assetDataSource != null)
                  IconButton(
                    tooltip: l10n.activityClearAssetFilter,
                    onPressed: _removeAssetFilter,
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (_assetDataSource != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  '$_assetSymbol · $_assetDataSource',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
          if (_items.isEmpty && !_loading && _error == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  _assetDataSource != null
                      ? l10n.holdingTransactionsEmpty
                      : l10n.activityEmpty,
                ),
              ),
            ),
          for (final activity in _items)
            ActivityCard(
              activity: activity,
              presentation: _restricted,
              onTap: _restricted
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (context) => Scaffold(
                          appBar: AppBar(
                            title: Text(
                              localizeActivityType(
                                AppLocalizations.of(context)!,
                                activity.type,
                              ),
                            ),
                          ),
                          body: ListView(
                            key: const ValueKey('presentation-activity-detail'),
                            padding: const EdgeInsets.all(16),
                            children: [
                              ActivityCard(
                                activity: activity,
                                presentation: true,
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : () => _openActivity(activity),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!.message(l10n, fallback: l10n.activityLoadFailed),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            TextButton(
              onPressed: _loading ? null : _load,
              child: Text(l10n.commonRetry),
            ),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (more && !_loading && _error == null)
            OutlinedButton(
              onPressed: _load,
              child: Text(l10n.holdingLoadMore(_items.length, _count)),
            ),
        ],
      ),
    );
  }
}

class ActivityCard extends StatelessWidget {
  const ActivityCard({
    super.key,
    required this.activity,
    this.onTap,
    this.presentation = false,
  });

  final bool presentation;

  final PortfolioActivity activity;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final a = activity;
    String? identity(String? value) =>
        value == null ||
            value.trim().isEmpty ||
            value == a.id ||
            RegExp(r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$')
                .hasMatch(value)
        ? null
        : value;
    final description = identity(a.name) ?? identity(a.symbol);
    final currency = a.currency ?? a.assetCurrency;
    final financial = ActivityFinancialSummary.fromActivity(a);
    final format = DisplayFormat.of(context);
    final date = format.date(a.date);
    final normal = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.normal);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                key: const ValueKey('activity-card-header'),
                children: [
                  Text(
                    date,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Text('—'),
                  ),
                  Flexible(
                    child: Text(
                      localizeActivityType(l10n, a.type),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              if (description != null) ...[
                const SizedBox(height: 8),
                Text(
                  description,
                  key: const ValueKey('activity-card-instrument'),
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ],
              if (identity(a.symbol) != null && a.symbol != description)
                Text(a.symbol!),
              if ((!presentation && a.quantity != null) ||
                  a.unitPrice != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    if (!presentation && a.quantity != null)
                      Text(
                        l10n.activityQuantityValue(
                          presentation ? '••••••' : format.quantity(a.quantity),
                        ),
                        key: const ValueKey('activity-card-quantity'),
                      ),
                    if (a.unitPrice != null)
                      Text(
                        l10n.activityUnitPriceValue(
                          format.price(a.unitPrice, currency),
                        ),
                      ),
                  ],
                ),
              ],
              if (!presentation && (a.value != null || financial != null))
                Text(
                  l10n.activityGrossValueLabel(
                    presentation
                        ? '••••••'
                        : format.money(
                            a.value ?? financial?.grossValue,
                            currency,
                          ),
                  ),
                  key: const ValueKey('activity-card-gross'),
                  style: normal,
                ),
              if (!presentation &&
                  ((a.fee != null && a.fee != 0) ||
                      (a.tax != null && a.tax != 0))) ...[
                const SizedBox(height: 6),
                Wrap(
                  key: const ValueKey('activity-card-charges'),
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    if (a.fee != null && a.fee != 0)
                      Text(
                        l10n.activityFeeValue(
                          presentation
                              ? '••••••'
                              : format.money(a.fee, currency),
                        ),
                      ),
                    if (a.tax != null && a.tax != 0)
                      Text(
                        l10n.activityTaxValue(
                          presentation
                              ? '••••••'
                              : format.money(a.tax, currency),
                        ),
                      ),
                  ],
                ),
              ],
              if (!presentation && financial != null) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.activityFinancialAmount(
                    localizeActivityFinancialKind(l10n, financial.kind),
                    presentation
                        ? '••••••'
                        : format.money(financial.amount, financial.currency),
                  ),
                  key: const ValueKey('activity-card-economic'),
                  style: normal,
                ),
              ] else if (!presentation && a.value == null)
                Text(
                  l10n.activityFinancialAmount(
                    l10n.financialValue,
                    l10n.commonNotAvailable,
                  ),
                  key: const ValueKey('activity-card-economic'),
                ),
              if (!presentation &&
                  a.comment != null &&
                  a.comment!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.activityNoteValue(a.comment!),
                  key: const ValueKey('activity-card-note'),
                ),
              ],
              if (a.accountName != null &&
                  a.accountName!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.portfolioAccountLabel(a.accountName!),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
