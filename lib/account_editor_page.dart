import 'l10n/generated/app_localizations.dart';
import 'account_balance_l10n.dart';
import 'account_balance_failure.dart';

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
  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _balance = TextEditingController();
  late final String _server, _jwt;
  late final ActivitySessionLease _lease;
  late final EditableAccount? _original;
  late Future<AccountEditorOptions> _options;
  String? _currency, _platformId;
  Object? _error;
  bool _writeBalance = false, _openingReview = false;
  bool _validationShown = false;
  Locale? _validationLocale;
  bool _cashEnabled = false,
      _cashAutomatic = true,
      _cashInclude = true,
      _cashLoading = false;
  CashSnapshot? _cashSnapshot;
  AccountBalanceIssue? _cashError;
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    final changed = _validationLocale != null && _validationLocale != locale;
    _validationLocale = locale;
    if (changed && _validationShown) {
      // FormField caches errorText; revalidate only presentation after a locale
      // change. This does not open a review or perform any server request.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _form.currentState?.validate();
      });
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
          _cashError = s.supportsPortfolioPreference
              ? null
              : AccountBalanceIssue.accountCashPreferencesUnsupported;
        });
      }
    } catch (_) {
      if (_valid) {
        setState(
          () => _cashError =
              AccountBalanceIssue.accountCashPreferencesUnavailable,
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
    if (!_valid || _openingReview) return;
    _validationShown = true;
    if (!(_form.currentState?.validate() ?? false)) return;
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
          ? null
          : selected.isNotEmpty
          ? selected.first.name
          : _original?.platformName;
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
      if (_valid) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _openingReview = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_editing ? _l10n.accountEdit : _l10n.accountNew),
    ),
    body: SafeArea(
      child: !_valid
          ? Center(child: Text(_l10n.commonSessionExpiredReturn))
          : FutureBuilder<AccountEditorOptions>(
              future: _options,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_l10n.accountOptionsFailed),
                        TextButton(
                          onPressed: () => setState(_loadOptions),
                          child: Text(_l10n.commonRetry),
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
                        decoration: InputDecoration(
                          labelText: _l10n.commonName,
                        ),
                        validator: (v) => v == null || v.trim().isEmpty
                            ? _l10n.commonRequired
                            : null,
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('account-editor-currency'),
                        isExpanded: true,
                        initialValue: _currency,
                        decoration: InputDecoration(
                          labelText: _l10n.commonCurrency,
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
                        decoration: InputDecoration(
                          labelText: _l10n.commonPlatform,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(_l10n.commonNone),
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
                                _original?.platformName ??
                                    _l10n.accountExistingPlatform,
                              ),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _platformId = v == '' ? null : v),
                      ),
                      if (missing) Text(_l10n.accountPlatformPreserved),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const ValueKey('account-editor-notes'),
                        controller: _notes,
                        maxLength: 2000,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: _l10n.commonNotes,
                        ),
                      ),
                      if (_editing && !_original!.managedCash)
                        CheckboxListTile(
                          key: const ValueKey('account-editor-update-balance'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(_l10n.accountUpdateBalance),
                          value: _writeBalance,
                          onChanged: (v) =>
                              setState(() => _writeBalance = v == true),
                        ),
                      if (_original?.managedCash == true)
                        Text(_l10n.accountManagedCurrencyNotice),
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
                                ? _l10n.accountBalanceToday
                                : _l10n.accountInitialBalance,
                          ),
                          validator: (v) =>
                              _editing && (v == null || v.trim().isEmpty)
                              ? _l10n.commonRequired
                              : null,
                        ),
                      if (!_editing || _writeBalance)
                        Text(_l10n.accountEnteredBalanceNotice),
                      if (widget.isGhostfolioNg && widget.canConfigureCash) ...[
                        if (_cashLoading) Text(_l10n.accountCashLoading),
                        if (_cashError != null)
                          Text(accountBalanceIssueText(_l10n, _cashError!)),
                        if (!_cashLoading && _cashError == null) ...[
                          SwitchListTile(
                            key: const ValueKey('account-enable-cash'),
                            title: Text(_l10n.accountEnableCash),
                            value: _cashEnabled,
                            onChanged: _original?.managedCash == true
                                ? null
                                : (v) => setState(() => _cashEnabled = v),
                          ),
                          if (_cashEnabled) ...[
                            SwitchListTile(
                              key: const ValueKey('account-auto-cash'),
                              title: Text(_l10n.accountAutomaticCash),
                              value: _cashAutomatic,
                              onChanged: (v) =>
                                  setState(() => _cashAutomatic = v),
                            ),
                            SwitchListTile(
                              key: const ValueKey('account-include-cash'),
                              title: Text(_l10n.accountIncludeCash),
                              value: _cashInclude,
                              onChanged: (v) =>
                                  setState(() => _cashInclude = v),
                            ),
                            Text(_l10n.accountCashSeparateNotice),
                          ],
                        ],
                      ],
                      if (_error != null)
                        Text(
                          localizedAccountBalanceFailure(_l10n, _error),
                          key: const ValueKey('account-editor-error'),
                        ),
                      const SizedBox(height: 24),
                      FilledButton(
                        key: const ValueKey('account-editor-review'),
                        onPressed: _openingReview || _cashLoading
                            ? null
                            : () => _review(options),
                        child: Text(_l10n.accountReview),
                      ),
                    ],
                  ),
                );
              },
            ),
    ),
  );
}
