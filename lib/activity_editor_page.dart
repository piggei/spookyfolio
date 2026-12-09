import 'l10n/generated/app_localizations.dart';
import 'localized_activity.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';

import 'activity_create_flow.dart';
import 'activity_update_flow.dart';
import 'activity_create_route.dart';
import 'activity_mutation_route.dart';
import 'activity_editor_result.dart';
import 'activity_management_service.dart';
import 'activity_backend_capabilities.dart';
import 'activity_write_models.dart';
import 'asset_lookup_models.dart';
import 'asset_lookup_sheet.dart';
import 'portfolio_client.dart';

/// Draft-only creation editor. It never submits HTTP mutations.
/// The caller may inspect the validated request before wiring a save action.
class ActivityEditorPage extends StatefulWidget {
  const ActivityEditorPage({
    super.key,
    required this.serverUrl,
    required this.jwt,
    this.client,
    this.accounts,
    this.initialAccountId,
    this.portfolioHoldings = const [],
    this.isGhostfolioNg = false,
    this.sessionLease,
    this.baseCurrency,
    this.onDraftReady,
    this.onResultChanged,
    this.activityService,
    this.initialActivity,
  });

  final String serverUrl;
  final String jwt;
  final PortfolioClient? client;
  final List<PortfolioAccount>? accounts;
  final String? initialAccountId;
  final List<PortfolioHolding> portfolioHoldings;
  final bool isGhostfolioNg;
  final ActivitySessionLease? sessionLease;
  final String? baseCurrency;
  final ValueChanged<ActivityWriteRequest>? onDraftReady;
  final ValueChanged<ActivityEditorResult?>? onResultChanged;
  final ActivityManagementService? activityService;
  final EditableActivity? initialActivity;

  @override
  State<ActivityEditorPage> createState() => _ActivityEditorPageState();
}

class _ActivityEditorPageState extends State<ActivityEditorPage> {
  AppLocalizations get l10n => AppLocalizations.of(context)!;
  static const _types = activityEditorSupportedTypes;
  final _form = GlobalKey<FormState>();
  final _date = TextEditingController();
  final _name = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _unitPrice = TextEditingController(text: '0');
  final _fee = TextEditingController(text: '0');
  final _tax = TextEditingController();
  final _notes = TextEditingController();
  late final Future<PortfolioAccountsCatalog> _accounts;
  String _type = 'BUY';
  String? _accountId;
  List<PortfolioAccount> _loadedAccounts = const [];
  AssetLookupItem? _asset;
  ActivityValidationException? _error;
  ActivityEditorResult? _navigationResult;
  bool _updateAccountBalance = false;
  bool _cashTouched = false;
  bool _validationShown = false;
  Locale? _validationLocale;

  bool get _editing => widget.initialActivity != null;

  bool get _unsupportedActivityType =>
      _editing && !isActivityEditorTypeSupported(widget.initialActivity!.type);

  bool get _manual => _type == 'FEE' || _type == 'INTEREST';

  bool get _isCurrentDate {
    final value = _date.text.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return false;
    }

    final date = DateTime.tryParse(value);
    final today = DateTime.now();

    return date != null &&
        date.year == today.year &&
        date.month == today.month &&
        date.day == today.day;
  }

  PortfolioAccount? get _cashAccount {
    for (final a in _loadedAccounts) {
      if (a.id == _accountId) return a;
    }
    return null;
  }

  bool get _cashEligible {
    if (!widget.isGhostfolioNg) {
      return !_editing &&
          _cashAccount != null &&
          // Exact civil date: DateTime.tryParse also accepts rollover dates.
          _date.text.trim() ==
              DateTime.now().toIso8601String().substring(0, 10) &&
          isActivityEditorTypeSupported(_type) &&
          !(_type == 'BUY' && _asset?.dataSource == 'MANUAL');
    }
    final settings = _cashAccount?.cashManagement;
    if (settings == null) {
      return !_editing && _isCurrentDate && (!_manual || _accountId != null);
    }
    if (settings.openingDate == null) return false;
    final date = DateTime.tryParse(_date.text.trim());
    return _accountId != null &&
        date != null &&
        _date.text.trim().compareTo(settings.openingDate!) >= 0 &&
        !date.isAfter(DateTime.now());
  }

  bool get _cashSelected => _cashTouched
      ? _updateAccountBalance
      : _editing
      ? widget.initialActivity!.updateAccountBalance ?? false
      : widget.isGhostfolioNg
      ? _cashAccount?.cashManagement?.defaultUpdateCash ?? false
      : _updateAccountBalance;
  bool get _canUpdateAccountBalance =>
      _cashEligible ||
      widget.isGhostfolioNg &&
          _editing &&
          widget.initialActivity!.updateAccountBalance == true;
  bool? get _cashPayload {
    if (widget.isGhostfolioNg) {
      final unchangedLinkedContext =
          _editing &&
          !_cashTouched &&
          widget.initialActivity!.updateAccountBalance == true &&
          _accountId == widget.initialActivity!.accountId &&
          _date.text.trim() == widget.initialActivity!.date.substring(0, 10) &&
          (DateTime.tryParse(_date.text.trim())?.isAfter(DateTime.now()) ==
              false);
      if (_cashSelected &&
          !_cashEligible &&
          !unchangedLinkedContext &&
          (_cashTouched ||
              _editing &&
                  widget.initialActivity!.updateAccountBalance == true)) {
        throw const ActivityValidationException(
          ActivityValidationKind.cashLink,
          'This Cash link is not valid for the selected account or date. Activate Cash on the destination, or explicitly disable the link.',
        );
      }
      if (_editing) return _cashTouched ? _cashSelected : null;
      if (!_cashTouched) return null;
      return _cashEligible ? _cashSelected : false;
    }
    // Standard supports this flag for POST, not its PUT DTO.
    return _editing
        ? null
        : _cashEligible
        ? _updateAccountBalance
        : false;
  }

  ActivityCashDescription? get _cashDescription {
    if (!widget.isGhostfolioNg) return null;
    if (_editing && !_cashTouched) return ActivityCashDescription.keepExisting;
    if (!_editing && !_cashTouched) {
      final settings = _cashAccount?.cashManagement;
      if (_accountId == null ||
          settings != null &&
              (settings.openingDate == null ||
                  settings.defaultUpdateCash == null)) {
        return ActivityCashDescription.defaultUnverified;
      }
      return _cashEligible && _cashSelected
          ? ActivityCashDescription.defaultYes
          : ActivityCashDescription.defaultNo;
    }
    return null;
  }

  void _updateBalanceAvailability(VoidCallback update) {
    setState(() {
      update();
      if (!widget.isGhostfolioNg && !_canUpdateAccountBalance) {
        _updateAccountBalance = false;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final original = widget.initialActivity;
    _accountId = original?.accountId ?? widget.initialAccountId;

    if (original != null && !_unsupportedActivityType) {
      _type = original.type;
      _date.text = original.date.substring(0, 10);
      _quantity.text = formatActivityNumber(original.quantity);
      _unitPrice.text = formatActivityNumber(original.unitPrice);
      _fee.text = formatActivityNumber(original.fee);
      _tax.text = original.tax == null
          ? ''
          : formatActivityNumber(original.tax!);
      _notes.text = original.comment ?? '';

      if (_manual) {
        _name.text = original.symbol;
      } else {
        _asset = AssetLookupItem(
          symbol: original.symbol,
          dataSource: original.dataSource,
          currency: original.assetCurrency ?? original.currency,
          name: original.assetName,
        );
      }
    }

    final client = widget.client ?? PortfolioClient();
    _accounts = _unsupportedActivityType
        ? Future.value(const PortfolioAccountsCatalog([]))
        : widget.accounts != null
        ? Future.value(PortfolioAccountsCatalog(widget.accounts!))
        : client.getAccountsCatalog(
            serverUrl: widget.serverUrl,
            jwt: widget.jwt,
          );
    if (original == null) {
      final today = DateTime.now();
      _date.text =
          '${today.year.toString().padLeft(4, '0')}-'
          '${today.month.toString().padLeft(2, '0')}-'
          '${today.day.toString().padLeft(2, '0')}';
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    if (_validationLocale != null &&
        locale != _validationLocale &&
        _validationShown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _form.currentState?.validate();
      });
    }
    _validationLocale = locale;
  }

  @override
  void dispose() {
    for (final controller in [
      _date,
      _name,
      _quantity,
      _unitPrice,
      _fee,
      _tax,
      _notes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _selectType(String type) {
    setState(() {
      _type = type;
      _asset = null;
      _error = null;
      if (!widget.isGhostfolioNg) _updateAccountBalance = false;
      _quantity.text = type == 'FEE' ? '0' : '1';
      _unitPrice.text = '0';
      _fee.text = '0';
      _tax.clear();
    });
  }

  String get _effectiveCurrency {
    if (_editing) return widget.initialActivity!.currency;
    if (!_manual) {
      return _asset?.currency ?? '';
    }

    final accountId = _accountId;
    if (accountId != null) {
      for (final account in _loadedAccounts) {
        if (account.id == accountId) {
          return account.currency;
        }
      }
      return '';
    }

    return widget.baseCurrency ?? '';
  }

  Future<void> _selectAsset() async {
    final item = await showModalBottomSheet<AssetLookupItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AssetLookupSheet(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        client: widget.client,
        portfolioAssets: _portfolioAssets,
        resolveIncompletePortfolioAssets: true,
        selectingInstrument: true,
      ),
    );
    if (!mounted ||
        item == null ||
        !item.canFilter ||
        !isActivityCurrencyCode(item.currency)) {
      return;
    }
    _updateBalanceAvailability(() {
      _asset = item;
      _error = null;
    });
  }

  List<AssetLookupItem> get _portfolioAssets {
    final unique = <String, AssetLookupItem>{};

    for (final holding in widget.portfolioHoldings) {
      final symbol = holding.symbol.trim();
      final source = holding.dataSource?.trim();
      final currency = holding.assetProfile?.currency?.trim();

      if (symbol.isEmpty) continue;

      final validSource =
          source != null && RegExp(r'^[A-Za-z0-9_]+$').hasMatch(source);
      final validCurrency =
          currency != null && isActivityCurrencyCode(currency);

      final key = '${validSource ? source : ''}:$symbol';

      unique.putIfAbsent(
        key,
        () => AssetLookupItem(
          symbol: symbol,
          dataSource: validSource ? source : null,
          currency: validCurrency ? currency : '',
          name: holding.name,
        ),
      );
    }

    final items = unique.values.toList()
      ..sort((a, b) {
        final first = (a.name ?? a.symbol).toLowerCase();
        final second = (b.name ?? b.symbol).toLowerCase();
        return first.compareTo(second);
      });

    return items;
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    Key? key,
    bool required = true,
    TextInputType? keyboardType,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key: key,
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) => required && (value == null || value.trim().isEmpty)
          ? l10n.commonRequired
          : null,
    ),
  );

  Future<void> _preview() async {
    if (_unsupportedActivityType) return;
    _validationShown = true;
    if (!(_form.currentState?.validate() ?? false)) return;

    if (_editing && widget.sessionLease?.isValid != true) {
      setState(() {
        _error = const ActivityValidationException(
          ActivityValidationKind.sessionUnavailable,
          'Activity write session is unavailable.',
        );
      });
      return;
    }
    try {
      final asset = _asset;
      if (!_manual && (asset == null || !asset.canFilter)) {
        throw const ActivityValidationException(
          ActivityValidationKind.instrumentRequired,
          'Select a financial instrument',
        );
      }
      final request = ActivityWriteRequest(
        type: _type,
        date: _date.text.trim(),
        currency: _effectiveCurrency.trim(),
        symbol: _manual ? _name.text.trim() : asset!.symbol,
        dataSource: _manual ? 'MANUAL' : asset!.dataSource!,
        quantity: _quantity.text.trim(),
        unitPrice: _unitPrice.text.trim(),
        fee: _fee.text.trim(),
        updateAccountBalance: _cashPayload,
        cashDescription: _cashDescription,
        tax: !widget.isGhostfolioNg || _tax.text.trim().isEmpty
            ? null
            : _tax.text.trim(),
        clearTax:
            _editing &&
            widget.isGhostfolioNg &&
            widget.initialActivity!.tax != null &&
            _tax.text.trim().isEmpty,
        clearComment:
            _editing &&
            widget.initialActivity!.comment != null &&
            _notes.text.trim().isEmpty,
        comment: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        accountId: _accountId,
      );
      final capabilities = widget.isGhostfolioNg
          ? ActivityBackendCapabilities.ghostfolioNg
          : ActivityBackendCapabilities.standard;

      if (_editing) {
        request.toUpdateJson(
          widget.initialActivity!.id,
          clearAccount:
              widget.initialActivity!.accountId != null && _accountId == null,
        );
      } else {
        capabilities.validateCreatePayload(request.toCreateJson());
      }
      setState(() => _error = null);
      widget.onDraftReady?.call(request);

      String? accountName;
      if (_accountId != null) {
        for (final account in _loadedAccounts) {
          if (account.id == _accountId) {
            accountName = account.name;
            break;
          }
        }
      }

      if (_editing) {
        final original = widget.initialActivity!;
        final lease = widget.sessionLease!;

        final flowKey = GlobalKey<ActivityUpdateFlowState>();
        final result = await Navigator.of(context).push<String>(
          ActivityMutationRoute(
            result: () {
              if (!lease.isValid) return null;
              return switch (flowKey.currentState?.status) {
                ActivityUpdateStatus.completed => 'updated',
                ActivityUpdateStatus.outcomeUnknown => 'outcomeUnknown',
                _ => null,
              };
            },
            builder: (_) => ActivityUpdateFlow(
              key: flowKey,
              activityId: original.id,
              sourceAccountId: original.accountId,
              request: request,
              clearAccount: original.accountId != null && _accountId == null,
              serverUrl: widget.serverUrl,
              jwt: widget.jwt,
              sessionLease: lease,
              service:
                  widget.activityService ??
                  ActivityManagementService(reader: widget.client),
              accountName: accountName,
              originalAccountUnavailable:
                  _accountId != null && accountName == null,
              capabilities: capabilities,
            ),
          ),
        );

        if (!mounted) return;

        if ((result == 'updated' || result == 'outcomeUnknown') &&
            lease.isValid &&
            identical(lease, widget.sessionLease) &&
            widget.initialActivity?.id == original.id) {
          _navigationResult = result == 'updated'
              ? ActivityEditorResult.updated
              : ActivityEditorResult.outcomeUnknown;
          widget.onResultChanged?.call(_navigationResult);
          Navigator.of(context).pop(_navigationResult);
        }

        return;
      }

      final flowKey = GlobalKey<ActivityCreateFlowState>();
      final originalLease = widget.sessionLease;

      final result = await Navigator.of(context).push<ActivityEditorResult>(
        ActivityCreateRoute(
          result: () => flowKey.currentState?.navigationResult,
          builder: (_) => ActivityCreateFlow(
            key: flowKey,
            request: request,
            accountName: accountName,
            sessionLease: widget.sessionLease,
            serverUrl: widget.serverUrl,
            jwt: widget.jwt,
            capabilities: capabilities,
            service:
                widget.activityService ??
                ActivityManagementService(reader: widget.client),
          ),
        ),
      );

      if (!mounted) return;

      if (result == ActivityEditorResult.created &&
          originalLease != null &&
          originalLease.isValid &&
          identical(originalLease, widget.sessionLease)) {
        _navigationResult = ActivityEditorResult.created;
        widget.onResultChanged?.call(_navigationResult);
        Navigator.of(context).pop(ActivityEditorResult.created);
      }
    } on FormatException catch (error) {
      setState(
        () => _error = error is ActivityValidationException
            ? error
            : const ActivityValidationException(
                ActivityValidationKind.draft,
                'Invalid activity draft',
              ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_editing ? l10n.activityEdit : l10n.activityNew),
    ),
    body: SafeArea(
      child: FutureBuilder<PortfolioAccountsCatalog>(
        future: _accounts,
        builder: (context, snapshot) {
          if (_unsupportedActivityType) {
            return Center(child: Text(l10n.activityEditUnsupported));
          }
          if (!snapshot.hasData) {
            return Center(
              child: snapshot.hasError
                  ? Text(l10n.activityAccountsUnavailable)
                  : const CircularProgressIndicator(),
            );
          }
          final accounts = snapshot.requireData.accounts;
          final originalAccountMissing =
              _editing &&
              _accountId != null &&
              _accountId == widget.initialActivity!.accountId &&
              !accounts.any((a) => a.id == _accountId);
          final selected =
              originalAccountMissing || accounts.any((a) => a.id == _accountId)
              ? _accountId
              : null;
          _loadedAccounts = accounts;
          return Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('activity-type-$_type'),
                  initialValue: _type,
                  decoration: InputDecoration(
                    labelText: l10n.activityTypeField,
                  ),
                  items: _types
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(localizeActivityType(l10n, t)),
                        ),
                      )
                      .toList(),
                  onChanged: _editing
                      ? null
                      : (value) {
                          if (value != null) _selectType(value);
                        },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  key: ValueKey('activity-account-$selected'),
                  initialValue: selected,
                  decoration: InputDecoration(labelText: l10n.activityAccount),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(l10n.activityNoAccount),
                    ),
                    if (originalAccountMissing)
                      DropdownMenuItem<String?>(
                        value: _accountId,
                        child: Text(l10n.activityOriginalAccountUnavailable),
                      ),
                    ...accounts.map(
                      (a) => DropdownMenuItem<String?>(
                        value: a.id,
                        child: Text('${a.name} · ${a.currency}'),
                      ),
                    ),
                  ],
                  onChanged: (value) => _updateBalanceAvailability(() {
                    _accountId = value;
                  }),
                ),
                const SizedBox(height: 12),
                _field(
                  l10n.activityDateInput,
                  _date,
                  key: const ValueKey('activity-date'),
                  onChanged: (_) => _updateBalanceAvailability(() {}),
                ),
                if (_manual)
                  _field(l10n.activityDescription, _name)
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OutlinedButton.icon(
                      onPressed: _selectAsset,
                      icon: const Icon(Icons.search),
                      label: Text(
                        _asset == null
                            ? l10n.activitySelectInstrument
                            : '${_asset!.name ?? _asset!.symbol} · ${_asset!.symbol}',
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _effectiveCurrency.isEmpty
                        ? l10n.activityCurrencyValue(l10n.commonNotAvailable)
                        : l10n.activityCurrencyValue(_effectiveCurrency),
                    key: const ValueKey('activity-currency'),
                  ),
                ),
                if (!_manual) ...[
                  _field(
                    l10n.financialQuantity,
                    _quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  _field(
                    _type == 'DIVIDEND'
                        ? l10n.activityGrossDividendPerUnit
                        : l10n.activityUnitPrice,
                    _unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  _field(
                    l10n.activityFee,
                    _fee,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ] else
                  _field(
                    l10n.activityAmount,
                    _type == 'FEE' ? _fee : _unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                if (!_editing || widget.isGhostfolioNg)
                  CheckboxListTile(
                    key: const ValueKey('activity-update-cash-balance'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(l10n.activityUpdateCash),
                    subtitle: Text(
                      _editing &&
                              widget.isGhostfolioNg &&
                              widget.initialActivity!.updateAccountBalance ==
                                  null
                          ? l10n.activityCashLinkUnavailable
                          : l10n.activityApplyCash,
                    ),
                    tristate:
                        widget.isGhostfolioNg &&
                        _editing &&
                        widget.initialActivity!.updateAccountBalance == null,
                    value:
                        widget.isGhostfolioNg &&
                            _editing &&
                            !_cashTouched &&
                            widget.initialActivity!.updateAccountBalance == null
                        ? null
                        : (_canUpdateAccountBalance && _cashSelected),
                    onChanged: _canUpdateAccountBalance
                        ? (value) => setState(() {
                            _cashTouched = true;
                            _updateAccountBalance = value ?? false;
                          })
                        : null,
                  ),
                if (widget.isGhostfolioNg)
                  _field(
                    l10n.activityOptionalTax,
                    _tax,
                    required: false,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                _field(
                  l10n.activityOptionalNotes,
                  _notes,
                  required: false,
                  maxLines: 3,
                ),
                if (_error != null)
                  Text(
                    localizeActivityValidation(l10n, _error!),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _preview,
                  child: Text(
                    _editing ? l10n.activityReviewChanges : l10n.activityReview,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
