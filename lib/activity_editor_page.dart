import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';

import 'activity_create_flow.dart';
import 'activity_create_route.dart';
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

  @override
  State<ActivityEditorPage> createState() => _ActivityEditorPageState();
}

class _ActivityEditorPageState extends State<ActivityEditorPage> {
  static const _types = ['BUY', 'SELL', 'DIVIDEND', 'FEE', 'INTEREST'];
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
  String? _error;
  ActivityEditorResult? _navigationResult;
  bool _updateAccountBalance = false;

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

  bool get _canUpdateAccountBalance =>
      _isCurrentDate && (!_manual || _accountId != null);

  void _updateBalanceAvailability(VoidCallback update) {
    setState(() {
      update();
      if (!_canUpdateAccountBalance) {
        _updateAccountBalance = false;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _accountId = widget.initialAccountId;
    final client = widget.client ?? PortfolioClient();
    _accounts = widget.accounts != null
        ? Future.value(PortfolioAccountsCatalog(widget.accounts!))
        : client.getAccountsCatalog(
            serverUrl: widget.serverUrl,
            jwt: widget.jwt,
          );
    final today = DateTime.now();
    _date.text =
        '${today.year.toString().padLeft(4, '0')}-'
        '${today.month.toString().padLeft(2, '0')}-'
        '${today.day.toString().padLeft(2, '0')}';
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
      _updateAccountBalance = false;
      _quantity.text = type == 'FEE' ? '0' : '1';
      _unitPrice.text = '0';
      _fee.text = '0';
      _tax.clear();
    });
  }

  String get _effectiveCurrency {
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
        title: 'Select instrument',
      ),
    );
    if (!mounted ||
        item == null ||
        !item.canFilter ||
        !RegExp(r'^[A-Za-z]{3}$').hasMatch(item.currency)) {
      return;
    }
    setState(() {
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
          currency != null && RegExp(r'^[A-Za-z]{3}$').hasMatch(currency);

      final key = '${validSource ? source : ''}:$symbol';

      unique.putIfAbsent(
        key,
        () => AssetLookupItem(
          symbol: symbol,
          dataSource: validSource ? source : null,
          currency: validCurrency ? currency.toUpperCase() : '',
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
          ? 'Required'
          : null,
    ),
  );

  Future<void> _preview() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    try {
      final asset = _asset;
      if (!_manual && (asset == null || !asset.canFilter)) {
        throw const FormatException('Select a financial instrument');
      }
      final request = ActivityWriteRequest(
        type: _type,
        date: _date.text.trim(),
        currency: _effectiveCurrency.trim().toUpperCase(),
        symbol: _manual ? _name.text.trim() : asset!.symbol,
        dataSource: _manual ? 'MANUAL' : asset!.dataSource!,
        quantity: _quantity.text.trim(),
        unitPrice: _unitPrice.text.trim(),
        fee: _fee.text.trim(),
        updateAccountBalance: _canUpdateAccountBalance
            ? _updateAccountBalance
            : false,
        tax: _tax.text.trim().isEmpty ? null : _tax.text.trim(),
        comment: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        accountId: _accountId,
      );
      final payload = request.toCreateJson();
      final capabilities = widget.isGhostfolioNg
          ? ActivityBackendCapabilities.ghostfolioNg
          : ActivityBackendCapabilities.standard;
      capabilities.validateCreatePayload(payload);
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
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New activity')),
    body: SafeArea(
      child: FutureBuilder<PortfolioAccountsCatalog>(
        future: _accounts,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return Center(
              child: snapshot.hasError
                  ? const Text('Accounts unavailable')
                  : const CircularProgressIndicator(),
            );
          }
          final accounts = snapshot.requireData.accounts;
          final selected = accounts.any((a) => a.id == _accountId)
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
                  decoration: const InputDecoration(labelText: 'Activity type'),
                  items: _types
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) _selectType(value);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  key: ValueKey('activity-account-$selected'),
                  initialValue: selected,
                  decoration: const InputDecoration(labelText: 'Account'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No account'),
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
                  'Date (YYYY-MM-DD)',
                  _date,
                  key: const ValueKey('activity-date'),
                  onChanged: (_) => _updateBalanceAvailability(() {}),
                ),
                if (_manual)
                  _field('Description', _name)
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OutlinedButton.icon(
                      onPressed: _selectAsset,
                      icon: const Icon(Icons.search),
                      label: Text(
                        _asset == null
                            ? 'Select instrument'
                            : '${_asset!.name ?? _asset!.symbol} · ${_asset!.symbol}',
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _effectiveCurrency.isEmpty
                        ? 'Currency: Not available'
                        : 'Currency: $_effectiveCurrency',
                    key: const ValueKey('activity-currency'),
                  ),
                ),
                if (!_manual) ...[
                  _field(
                    'Quantity',
                    _quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  _field(
                    _type == 'DIVIDEND'
                        ? 'Gross dividend per unit'
                        : 'Unit price',
                    _unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  _field(
                    'Fee',
                    _fee,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ] else
                  _field(
                    'Amount',
                    _type == 'FEE' ? _fee : _unitPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                CheckboxListTile(
                  key: const ValueKey('activity-update-cash-balance'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Update Cash Balance'),
                  subtitle: const Text(
                    'Apply this activity to the account cash balance.',
                  ),
                  value: _canUpdateAccountBalance && _updateAccountBalance,
                  onChanged: _canUpdateAccountBalance
                      ? (value) => setState(() {
                          _updateAccountBalance = value ?? false;
                        })
                      : null,
                ),
                if (widget.isGhostfolioNg)
                  _field(
                    'Tax (optional)',
                    _tax,
                    required: false,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                _field(
                  'Notes (optional)',
                  _notes,
                  required: false,
                  maxLines: 3,
                ),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _preview,
                  child: const Text('Review activity'),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
