import 'l10n/generated/app_localizations.dart';
import 'localized_activity.dart';
import 'display_format.dart';
import 'financial_read_context.dart';
import 'activity_financial_summary.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_models.dart';
import 'activity_editor_page.dart';
import 'activity_delete_flow.dart';
import 'activity_mutation_route.dart';
import 'activity_editor_result.dart';
import 'activity_backend_capabilities.dart';
import 'activity_management_service.dart';
import 'activity_session_lease.dart';
import 'activity_write_models.dart';
import 'portfolio_client.dart';

class ActivityDetailPage extends StatefulWidget {
  const ActivityDetailPage({
    super.key,
    required this.activityId,
    required this.serverUrl,
    required this.jwt,
    required this.baseCurrency,
    this.client,
    this.profile,
    this.sessionLease,
    this.isGhostfolioNg = false,
    this.activityService,
  });

  final String activityId;
  final String serverUrl;
  final String jwt;
  final String baseCurrency;
  final PortfolioClient? client;
  final GhostfolioProfile? profile;
  final ActivitySessionLease? sessionLease;
  final bool isGhostfolioNg;
  final ActivityManagementService? activityService;

  ActivityBackendCapabilities get capabilities => isGhostfolioNg
      ? ActivityBackendCapabilities.ghostfolioNg
      : ActivityBackendCapabilities.standard;

  @override
  State<ActivityDetailPage> createState() => _ActivityDetailPageState();
}

class _ActivityDetailPageState extends State<ActivityDetailPage> {
  AppLocalizations get l10n => AppLocalizations.of(context)!;
  late Future<FinancialRead<PortfolioActivity>> _activity;
  bool _editLoading = false;
  bool _detailReady = false;
  PortfolioActivity? _loadedActivity;
  ActivityDetailNotice? _editError;
  int _editGeneration = 0;

  PortfolioClient get _api => widget.client ?? PortfolioClient();

  ActivityManagementService get _management =>
      widget.activityService ??
      ActivityManagementService(reader: widget.client);

  bool get _hasWriteContext =>
      widget.profile != null &&
      widget.sessionLease != null &&
      widget.sessionLease!.isValid;

  bool get _canEdit =>
      _detailReady &&
      _hasWriteContext &&
      widget.profile!.canWriteActivity('update') &&
      isActivityEditorTypeSupported(_loadedActivity?.type);

  bool get _canDelete =>
      _detailReady &&
      _hasWriteContext &&
      widget.profile!.canWriteActivity('delete');

  Future<void> _deleteActivity() async {
    if (!_canDelete || _editLoading) return;

    final original = _loadedActivity;
    if (original == null || original.id != widget.activityId) return;

    final lease = widget.sessionLease!;
    final generation = ++_editGeneration;
    final activityId = widget.activityId;
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;

    setState(() {
      _editLoading = true;
      _editError = null;
    });

    try {
      final flowKey = GlobalKey<ActivityDeleteFlowState>();
      final result = await Navigator.of(context).push<String>(
        ActivityMutationRoute(
          result: () {
            if (!lease.isValid) return null;
            return switch (flowKey.currentState?.status) {
              ActivityDeleteStatus.completed => 'deleted',
              ActivityDeleteStatus.outcomeUnknown => 'outcomeUnknown',
              _ => null,
            };
          },
          builder: (_) => ActivityDeleteFlow(
            key: flowKey,
            activityId: activityId,
            serverUrl: serverUrl,
            jwt: jwt,
            sessionLease: lease,
            service: _management,
            activity: original,
            capabilities: widget.capabilities,
          ),
        ),
      );

      if ((result == 'deleted' || result == 'outcomeUnknown') &&
          mounted &&
          generation == _editGeneration &&
          lease.isValid &&
          identical(lease, widget.sessionLease) &&
          activityId == widget.activityId &&
          serverUrl == widget.serverUrl &&
          jwt == widget.jwt) {
        Navigator.of(context).pop(
          result == 'deleted'
              ? ActivityEditorResult.deleted
              : ActivityEditorResult.outcomeUnknown,
        );
      }
    } catch (_) {
      if (mounted &&
          generation == _editGeneration &&
          lease.isValid &&
          identical(lease, widget.sessionLease)) {
        setState(() {
          _editError = ActivityDetailNotice.deleteFailed;
        });
      }
    } finally {
      if (mounted && generation == _editGeneration) {
        setState(() => _editLoading = false);
      }
    }
  }

  Future<void> _editActivity() async {
    if (!_canEdit || _editLoading) return;

    final lease = widget.sessionLease!;
    final generation = ++_editGeneration;
    final activityId = widget.activityId;
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;

    setState(() {
      _editLoading = true;
      _editError = null;
    });

    try {
      final profile = await _api.getProfile(serverUrl: serverUrl, jwt: jwt);
      if (!mounted ||
          generation != _editGeneration ||
          !lease.isValid ||
          !identical(lease, widget.sessionLease) ||
          activityId != widget.activityId ||
          serverUrl != widget.serverUrl ||
          jwt != widget.jwt) {
        return;
      }
      final original = await loadEditableActivity();

      if (!mounted ||
          generation != _editGeneration ||
          !lease.isValid ||
          !identical(lease, widget.sessionLease) ||
          activityId != widget.activityId ||
          serverUrl != widget.serverUrl ||
          jwt != widget.jwt ||
          !_canEdit) {
        return;
      }

      if (original.id != activityId) {
        throw const FormatException('Activity identity mismatch');
      }

      if (!isActivityEditorTypeSupported(original.type)) {
        setState(() {
          _editError = ActivityDetailNotice.unsupported;
        });
        return;
      }

      setState(() => _editLoading = false);

      final result = await Navigator.of(context).push<ActivityEditorResult>(
        MaterialPageRoute(
          builder: (_) => ActivityEditorPage(
            serverUrl: serverUrl,
            jwt: jwt,
            client: widget.client,
            activityService: widget.activityService,
            initialActivity: original,
            isGhostfolioNg: widget.isGhostfolioNg,
            sessionLease: lease,
            baseCurrency: profile.baseCurrency,
          ),
        ),
      );

      if ((result == ActivityEditorResult.updated ||
              result == ActivityEditorResult.outcomeUnknown) &&
          mounted &&
          generation == _editGeneration &&
          lease.isValid &&
          identical(lease, widget.sessionLease) &&
          activityId == widget.activityId &&
          serverUrl == widget.serverUrl &&
          jwt == widget.jwt) {
        Navigator.of(context).pop(result);
      }
    } catch (_) {
      if (mounted &&
          generation == _editGeneration &&
          lease.isValid &&
          identical(lease, widget.sessionLease)) {
        setState(() {
          _editError = ActivityDetailNotice.openFailed;
        });
      }
    } finally {
      if (mounted && generation == _editGeneration) {
        setState(() => _editLoading = false);
      }
    }
  }

  Future<EditableActivity> loadEditableActivity() {
    if (!_hasWriteContext) {
      throw StateError('Activity write context is unavailable');
    }

    return _management.load(
      serverUrl: widget.serverUrl,
      jwt: widget.jwt,
      activityId: widget.activityId,
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ActivityDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.activityId != widget.activityId ||
        oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        oldWidget.client != widget.client ||
        !identical(oldWidget.sessionLease, widget.sessionLease)) {
      _editGeneration++;
      _editLoading = false;
      _editError = null;
      _detailReady = false;
      _load();
    }
  }

  void _load() {
    _detailReady = false;
    _loadedActivity = null;

    final activityId = widget.activityId;
    final api = _api;
    final server = widget.serverUrl;
    final jwt = widget.jwt;

    final future = readFinancialContext(
      readProfile: () => api.getProfile(serverUrl: server, jwt: jwt),
      readData: (_) => api.getActivityById(
        serverUrl: server,
        jwt: jwt,
        activityId: activityId,
      ),
    );

    _activity = future;

    future.then(
      (read) {
        final activity = read.data;
        if (!mounted ||
            !identical(_activity, future) ||
            activity.id != activityId) {
          return;
        }

        setState(() {
          _loadedActivity = activity;
          _detailReady = true;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        // FutureBuilder remains responsible for displaying read errors.
      },
    );
  }

  void _refresh() => setState(_load);

  String _number(BuildContext context, double? value) =>
      DisplayFormat.of(context).quantity(value);

  String _money(BuildContext context, double? value, String? currency) =>
      DisplayFormat.of(context).money(value, currency, detailed: true);

  String _date(BuildContext context, DateTime date) =>
      DisplayFormat.of(context).date(date);

  Widget _metric(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  Widget _error(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 40),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: _refresh, child: Text(l10n.commonRetry)),
        ],
      ),
    ),
  );

  Widget _details(PortfolioActivity activity, String baseCurrency) {
    // A null transaction currency inherits the asset unit in Ghostfolio.
    final currency = activity.currency ?? activity.assetCurrency;
    final assetCurrency = activity.assetCurrency;
    final financial = ActivityFinancialSummary.fromActivity(activity);

    return ListView(
      key: const ValueKey('activity-detail-content'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(
          activity.name ??
              activity.symbol ??
              localizeActivityType(l10n, activity.type),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          localizeActivityType(l10n, activity.type),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        Text(
          _money(context, activity.value, currency),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 20),
        Text(
          l10n.activityTransaction,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        _metric(l10n.commonDate, _date(context, activity.date)),
        _metric(l10n.activityType, localizeActivityType(l10n, activity.type)),
        if (activity.symbol != null)
          _metric(l10n.holdingSymbol, activity.symbol!),
        if (activity.dataSource != null)
          _metric(l10n.holdingDataSource, activity.dataSource!),
        if (activity.isin != null) _metric('ISIN', activity.isin!),
        _metric(l10n.financialQuantity, _number(context, activity.quantity)),
        _metric(
          l10n.activityUnitPrice,
          _money(context, activity.unitPrice, currency),
        ),
        if (activity.fee != null)
          _metric(l10n.activityFee, _money(context, activity.fee, currency)),
        if (activity.tax != null)
          _metric(l10n.activityTax, _money(context, activity.tax, currency)),
        _metric(l10n.financialValue, _money(context, activity.value, currency)),
        if (financial != null)
          _metric(
            localizeActivityFinancialKind(l10n, financial.kind),
            DisplayFormat.of(context)
                .money(financial.amount, financial.currency, detailed: true),
          ),
        if (activity.accountName != null)
          _metric(l10n.activityAccount, activity.accountName!),
        if (activity.comment != null) ...[
          const SizedBox(height: 16),
          Text(
            l10n.activityComment,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(activity.comment!),
        ],
        if (activity.valueInBaseCurrency != null ||
            activity.feeInBaseCurrency != null ||
            activity.taxInBaseCurrency != null) ...[
          const SizedBox(height: 20),
          Text(
            l10n.activityPortfolioCurrency,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (activity.valueInBaseCurrency != null)
            _metric(
              l10n.financialValue,
              _money(context, activity.valueInBaseCurrency, baseCurrency),
            ),
          if (activity.feeInBaseCurrency != null)
            _metric(
              l10n.activityFee,
              _money(context, activity.feeInBaseCurrency, baseCurrency),
            ),
          if (activity.taxInBaseCurrency != null)
            _metric(
              l10n.activityTax,
              _money(context, activity.taxInBaseCurrency, baseCurrency),
            ),
        ],
        if (activity.unitPriceInAssetProfileCurrency != null ||
            activity.feeInAssetProfileCurrency != null) ...[
          const SizedBox(height: 20),
          Text(
            l10n.holdingAssetCurrency,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (activity.unitPriceInAssetProfileCurrency != null)
            _metric(
              l10n.activityUnitPrice,
              _money(
                context,
                activity.unitPriceInAssetProfileCurrency,
                assetCurrency,
              ),
            ),
          if (activity.feeInAssetProfileCurrency != null)
            _metric(
              l10n.activityFee,
              _money(
                context,
                activity.feeInAssetProfileCurrency,
                assetCurrency,
              ),
            ),
        ],
        if (activity.createdAt != null || activity.updatedAt != null) ...[
          const SizedBox(height: 20),
          Text(
            l10n.activityMetadata,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (activity.createdAt != null)
            _metric(l10n.activityCreated, _date(context, activity.createdAt!)),
          if (activity.updatedAt != null)
            _metric(l10n.activityUpdated, _date(context, activity.updatedAt!)),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.activityDetails),
        actions: [
          if (_canDelete)
            IconButton(
              key: const ValueKey('activity-detail-delete'),
              tooltip: l10n.activityDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: _editLoading ? null : _deleteActivity,
            ),
          if (_canEdit)
            IconButton(
              key: const ValueKey('activity-detail-edit'),
              tooltip: l10n.activityEdit,
              icon: const Icon(Icons.edit_outlined),
              onPressed: _editLoading ? null : _editActivity,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_editLoading) const LinearProgressIndicator(),
            if (_editError != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  localizeActivityDetailNotice(l10n, _editError!),
                  key: const ValueKey('activity-detail-edit-error'),
                ),
              ),
            Expanded(
              child: FutureBuilder<FinancialRead<PortfolioActivity>>(
                future: _activity,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    final message =
                        error is PortfolioApiException &&
                            error.statusCode == 404
                        ? l10n.activityNotFound
                        : l10n.activityDetailsFailed;
                    return _error(message);
                  }

                  final read = snapshot.requireData;
                  final activity = read.data;

                  if (activity.id != widget.activityId) {
                    return _error(l10n.activityDetailsMismatch);
                  }

                  return _details(activity, read.baseCurrency!);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
