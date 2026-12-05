import 'package:material_ui/material_ui.dart';

import 'account_management_service.dart';
import 'account_review_page.dart';
import 'account_write_models.dart';
import 'activity_session_lease.dart';
import 'activity_write_models.dart';
import 'portfolio_client.dart';
import 'cash_service.dart';
import 'cash_models.dart';

class AccountEditorPage extends StatefulWidget {
  const AccountEditorPage({
    super.key,
    required this.serverUrl,
    required this.jwt,
    required this.sessionLease,
    required this.service,
    this.original,
    this.client,
    this.baseCurrency,
    this.isContextValid,
    this.isGhostfolioNg = false,
    this.canConfigureCash = false,
    this.cashService,
  });
  final bool isGhostfolioNg, canConfigureCash;
  final CashService? cashService;
  final String serverUrl, jwt;
  final ActivitySessionLease sessionLease;
  final AccountManagementService service;
  final EditableAccount? original;
  final PortfolioClient? client;
  final String? baseCurrency;
  final bool Function()? isContextValid;
  @override
  State<AccountEditorPage> createState() => _AccountEditorPageState();
}

class _AccountEditorPageState extends State<AccountEditorPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _balance = TextEditingController();
  late final String _server, _jwt;
  late final ActivitySessionLease _lease;
  late final EditableAccount? _original;
  late Future<AccountEditorOptions> _options;
  String? _currency, _platformId, _error;
  bool _writeBalance = false, _openingReview = false;
  bool _cashEnabled = false,
      _cashAutomatic = true,
      _cashInclude = true,
      _cashLoading = false;
  CashSnapshot? _cashSnapshot;
  String? _cashError;
  bool get _editing => _original != null;
  bool get _valid =>
      mounted &&
      _lease.isValid &&
      identical(_lease, widget.sessionLease) &&
      _server == widget.serverUrl &&
      _jwt == widget.jwt &&
      identical(_original, widget.original) &&
      (widget.isContextValid?.call() ?? true);

  @override
  void initState() {
    super.initState();
    _server = widget.serverUrl;
    _jwt = widget.jwt;
    _lease = widget.sessionLease;
    _original = widget.original;
    _name.text = _original?.name ?? '';
    _notes.text = _original?.comment ?? '';
    _currency = _original?.currency;
    _platformId = _original?.platformId;
    _balance.text = _original?.balance == null
        ? ''
        : formatActivityNumber(_original!.balance!);
    _lease.addListener(_sessionChanged);
    _loadOptions();
    _cashEnabled =
        widget.isGhostfolioNg &&
        widget.canConfigureCash &&
        (!_editing || _original!.managedCash);
    if (widget.isGhostfolioNg && widget.canConfigureCash && _editing) {
      _loadCash();
    }
  }

  Future<void> _loadCash() async {
    if (!_valid) return;
    setState(() => _cashLoading = true);
    try {
      final s = await (widget.cashService ?? CashService(reader: widget.client))
          .load(_server, _jwt, _original!.id);
      if (_valid) {
        setState(() {
          _cashSnapshot = s;
          _cashAutomatic = s.defaultUpdateCash;
          _cashInclude = s.includeCashInPortfolio;
          _cashError = s.supportsPortfolioPreference ? null : 'This NG version does not expose all Cash preferences. Account metadata can be saved without changing Cash.';
        });
      }
    } catch (_) {
      if (_valid) {
        setState(
          () => _cashError = 'Cash preferences unavailable. Account metadata can be saved without changing Cash.',
        );
      }
    } finally {
      if (mounted) setState(() => _cashLoading = false);
    }
  }

  void _loadOptions() {
    if (!_valid) {
      _options = Future.value(const AccountEditorOptions([], []));
      return;
    }
    _options = (widget.client ?? PortfolioClient()).getAccountEditorOptions(
      serverUrl: _server,
      jwt: _jwt,
    );
  }

  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lease.removeListener(_sessionChanged);
    _name.dispose();
    _notes.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _review(AccountEditorOptions options) async {
    if (!_valid ||
        _openingReview ||
        !(_form.currentState?.validate() ?? false)) {
      return;
    }
    try {
      final request = AccountWriteRequest(
        cashSetup:
            widget.isGhostfolioNg &&
                widget.canConfigureCash &&
                !_cashLoading &&
                _cashError == null
            ? AccountCashSetup(
                enabled: _cashEnabled,
                defaultUpdateCash: _cashAutomatic,
                includeCashInPortfolio: _cashInclude,
                revision: _cashSnapshot?.revision,
                needsConfiguration:
                    !_editing ||
                    !_original!.managedCash ||
                    _cashSnapshot == null ||
                    _cashAutomatic != _cashSnapshot!.defaultUpdateCash ||
                    _cashInclude != _cashSnapshot!.includeCashInPortfolio,
              )
            : null,
        name: _name.text.trim(),
        currency: _currency!,
        platformId: _platformId,
        comment: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        balance: _editing
            ? (_writeBalance ? _balance.text.trim() : null)
            : _balance.text.trim().isEmpty
            ? null
            : _balance.text.trim(),
      );
      request.toJson(id: _original?.id);
      final selected = options.platforms.where((p) => p.id == _platformId);
      final platformName = _platformId == null
          ? 'None'
          : selected.isNotEmpty
          ? selected.first.name
          : _original?.platformName ?? 'Existing platform';
      setState(() {
        _error = null;
        _openingReview = true;
      });
      final reviewKey = GlobalKey<AccountReviewPageState>();
      final result = await Navigator.of(context).push<AccountMutationResult>(
        AccountReviewRoute(
          result: () => reviewKey.currentState?.navigationResult,
          builder: (_) => AccountReviewPage(
            key: reviewKey,
            cashService:
                widget.cashService ?? CashService(reader: widget.client),
            operation: _editing ? 'update' : 'create',
            serverUrl: _server,
            jwt: _jwt,
            sessionLease: _lease,
            service: widget.service,
            original: _original,
            request: request,
            platformName: platformName,
            isContextValid: () => _valid,
          ),
        ),
      );
      if (mounted && _valid && result != null) {
        Navigator.of(context).pop(result);
      }
    } on FormatException catch (error) {
      if (_valid) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _openingReview = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_editing ? 'Edit account' : 'New account')),
    body: SafeArea(
      child: !_valid
          ? const Center(
              child: Text('Session expired. Return to the connection screen.'),
            )
          : FutureBuilder<AccountEditorOptions>(
              future: _options,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Could not load currencies and platforms.'),
                        TextButton(
                          onPressed: () => setState(_loadOptions),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final options = snapshot.requireData;
                final currencies = {
                  ...options.currencies,
                  if (_original != null) _original.currency,
                }.toList()..sort();
                _currency ??= currencies.contains(widget.baseCurrency)
                    ? widget.baseCurrency
                    : currencies.first;
                final platforms = options.platforms;
                final missing =
                    _platformId != null &&
                    !platforms.any((p) => p.id == _platformId);
                return Form(
                  key: _form,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      TextFormField(
                        key: const ValueKey('account-editor-name'),
                        controller: _name,
                        decoration: const InputDecoration(labelText: 'Name'),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('account-editor-currency'),
                        isExpanded: true,
                        initialValue: _currency,
                        decoration: const InputDecoration(
                          labelText: 'Currency',
                        ),
                        items: [
                          for (final currency in currencies)
                            DropdownMenuItem(
                              value: currency,
                              child: Text(currency),
                            ),
                        ],
                        onChanged: _original?.managedCash == true
                            ? null
                            : (v) => setState(() => _currency = v),
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        key: ValueKey('account-editor-platform-$_platformId'),
                        isExpanded: true,
                        initialValue: _platformId ?? '',
                        decoration: const InputDecoration(
                          labelText: 'Platform',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('None'),
                          ),
                          for (final platform in platforms)
                            DropdownMenuItem(
                              value: platform.id,
                              child: Text(
                                platform.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          if (missing)
                            DropdownMenuItem(
                              value: _platformId,
                              child: Text(
                                _original?.platformName ?? 'Existing platform',
                              ),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _platformId = v == '' ? null : v),
                      ),
                      if (missing)
                        const Text(
                          'The existing platform is not in the current catalog. It is preserved unless you change it.',
                        ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const ValueKey('account-editor-notes'),
                        controller: _notes,
                        maxLength: 2000,
                        maxLines: 3,
                        decoration: const InputDecoration(labelText: 'Notes'),
                      ),
                      if (_editing && !_original!.managedCash)
                        CheckboxListTile(
                          key: const ValueKey('account-editor-update-balance'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Update current cash balance'),
                          value: _writeBalance,
                          onChanged: (v) =>
                              setState(() => _writeBalance = v == true),
                        ),
                      if (_original?.managedCash == true)
                        const Text(
                          'Managed Cash currency is fixed. Use Cash reconciliation to change its balance.',
                        ),
                      if (!_editing || _writeBalance)
                        TextFormField(
                          key: const ValueKey('account-editor-balance'),
                          controller: _balance,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: InputDecoration(
                            labelText: _editing
                                ? 'Cash balance for today'
                                : 'Initial cash balance (optional)',
                          ),
                          validator: (v) =>
                              _editing && (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                      if (!_editing || _writeBalance)
                        const Text(
                          'An entered balance is recorded for today in the account currency.',
                        ),
                      if (widget.isGhostfolioNg && widget.canConfigureCash) ...[
                        if (_cashLoading)
                          const Text('Loading Cash preferences…'),
                        if (_cashError != null) Text(_cashError!),
                        if (!_cashLoading && _cashError == null) ...[
                          SwitchListTile(
                            key: const ValueKey('account-enable-cash'),
                            title: const Text('Enable Cash Management'),
                            value: _cashEnabled,
                            onChanged: _original?.managedCash == true
                                ? null
                                : (v) => setState(() => _cashEnabled = v),
                          ),
                          if (_cashEnabled) ...[
                            SwitchListTile(
                              key: const ValueKey('account-auto-cash'),
                              title: const Text('Always update cash balance'),
                              value: _cashAutomatic,
                              onChanged: (v) =>
                                  setState(() => _cashAutomatic = v),
                            ),
                            SwitchListTile(
                              key: const ValueKey('account-include-cash'),
                              title: const Text('Include cash in portfolio'),
                              value: _cashInclude,
                              onChanged: (v) =>
                                  setState(() => _cashInclude = v),
                            ),
                            const Text(
                              'Cash configuration is separate from saving account details. Existing balance history is preserved.',
                            ),
                          ],
                        ],
                      ],
                      if (_error != null)
                        Text(
                          _error!,
                          key: const ValueKey('account-editor-error'),
                        ),
                      const SizedBox(height: 24),
                      FilledButton(
                        key: const ValueKey('account-editor-review'),
                        onPressed: _openingReview || _cashLoading
                            ? null
                            : () => _review(options),
                        child: const Text('Review account'),
                      ),
                    ],
                  ),
                );
              },
            ),
    ),
  );
}
