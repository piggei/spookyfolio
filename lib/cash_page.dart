import 'l10n/generated/app_localizations.dart';
import 'cash_l10n.dart';
import 'cash_review_models.dart';
import 'activity_data_changes.dart';
import 'display_format.dart';

import 'dart:async';
import 'dart:collection';

import 'activity_models.dart';
import 'cash_event_label.dart';
import 'account_balance_color.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';
import 'activity_detail_page.dart';
import 'activity_write_models.dart';
import 'portfolio_client.dart';
import 'cash_models.dart';
import 'cash_service.dart';
import 'cash_client.dart';
import 'cash_review_page.dart';

class CashPage extends StatefulWidget {
  const CashPage({
    super.key,
    required this.serverUrl,
    required this.jwt,
    required this.accountId,
    required this.baseCurrency,
    required this.lease,
    required this.profile,
    required this.service,
    required this.onChanged,
    required this.isContextValid,
  });
  final String serverUrl, jwt, accountId, baseCurrency;
  final ActivitySessionLease lease;
  final GhostfolioProfile profile;
  final CashService service;
  final VoidCallback onChanged;
  final bool Function() isContextValid;
  @override
  State<CashPage> createState() => CashPageState();
}

class CashPageState extends State<CashPage>
    with ActivityDataObserver<CashPage> {
  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  late Future<(CashSnapshot, PortfolioAccount)> _data;
  Future<void>? _pendingRefresh;
  bool _gestureRefresh = false;
  bool _openingEditor = false;
  final _activityLabels = <String, Future<PortfolioActivity?>>{};
  final _labelWaiters = Queue<Completer<void>>();
  int _activeLabelReads = 0, _labelGeneration = 0;

  @override
  void activityDataInvalidated() {
    if (!_valid) return;
    _pendingRefresh = null;
    refresh();
  }

  Future<PortfolioActivity?> _activityLabel(String id) =>
      _activityLabels.putIfAbsent(id, () async {
        if (!widget.profile.scopes.contains('activity:read')) return null;
        final generation = _labelGeneration;
        if (_activeLabelReads < 2) {
          _activeLabelReads++;
        } else {
          final waiter = Completer<void>();
          _labelWaiters.add(waiter);
          await waiter.future;
        }
        try {
          if (!_valid || generation != _labelGeneration) return null;
          final activity = await widget.service.reader.getActivityById(
            serverUrl: _server,
            jwt: _jwt,
            activityId: id,
          );
          return _valid && generation == _labelGeneration && activity.id == id
              ? activity
              : null;
        } catch (_) {
          return null;
        } finally {
          if (_labelWaiters.isNotEmpty) {
            _labelWaiters.removeFirst().complete();
          } else {
            _activeLabelReads--;
          }
        }
      });

  Widget _eventTitle(CashEvent event) => event.orderId == null
      ? _eventHeader(event, cashEventLabel(event, l10n: _l10n))
      : FutureBuilder<PortfolioActivity?>(
          future: _activityLabel(event.orderId!),
          builder: (context, result) => _eventHeader(
            event,
            cashEventLabel(event, activityType: result.data?.type, l10n: _l10n),
          ),
        );

  Widget _eventHeader(CashEvent event, String label) => Row(
    key: ValueKey('cash-header-${event.id}'),
    children: [
      Text(
        DisplayFormat.of(context).date(event.date),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 6),
        child: Text('—'),
      ),
      Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    ],
  );

  late final String _id = widget.accountId,
      _server = widget.serverUrl,
      _jwt = widget.jwt;
  late final ActivitySessionLease _lease = widget.lease;
  bool get _valid =>
      mounted &&
      _lease.isValid &&
      identical(_lease, widget.lease) &&
      _id == widget.accountId &&
      _server == widget.serverUrl &&
      _jwt == widget.jwt &&
      widget.isContextValid();
  bool get _write => cashCanWriteProfile(
    widget.profile.permissions,
    widget.profile.scopes,
    widget.profile.isRestrictedView,
  );
  bool get _read =>
      !widget.profile.isRestrictedView &&
      widget.profile.scopes.contains('account:read') &&
      widget.profile.scopes.contains('portfolio:read:values');
  @override
  void initState() {
    super.initState();
    _lease.addListener(_changed);
    if (_read && _valid) _reload();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lease.removeListener(_changed);
    super.dispose();
  }

  void _reload() {
    _labelGeneration++;
    _activityLabels.clear();
    _data = () async {
      final s = await widget.service.load(_server, _jwt, _id);
      final a = await widget.service.reader.getAccountById(
        serverUrl: _server,
        jwt: _jwt,
        accountId: _id,
      );
      return (s, a);
    }();
  }

  Future<void> refresh({bool gesture = false}) {
    if (!_valid || !_read) return Future.value();
    final pending = _pendingRefresh;
    if (pending != null) return pending;
    setState(() {
      _gestureRefresh = gesture;
      _reload();
    });
    final request = _data;
    late Future<void> result;
    result = () async {
      try {
        await request;
      } catch (_) {
      } finally {
        if (mounted && identical(_pendingRefresh, result)) {
          setState(() {
            _pendingRefresh = null;
            _gestureRefresh = false;
          });
        }
      }
    }();
    _pendingRefresh = result;
    return result;
  }

  Future<void> _openEditor(
    CashSnapshot snapshot,
    PortfolioAccount account, {
    CashEvent? event,
    String? mode,
  }) async {
    if (!_valid || !_write || _openingEditor) return;
    _openingEditor = true;
    GhostfolioProfile profile;
    try {
      profile = await widget.service.reader.getProfile(
        serverUrl: _server,
        jwt: _jwt,
      );
      if (profile.baseCurrency == null ||
          profile.baseCurrency!.trim().isEmpty) {
        throw const PortfolioApiException(
          'Portfolio base currency unavailable',
        );
      }
    } catch (_) {
      if (mounted && _valid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Builder(
              builder: (context) => Text(
                AppLocalizations.of(context)!.cashFinancialContextFailed,
              ),
            ),
          ),
        );
      }
      return;
    } finally {
      _openingEditor = false;
    }
    if (!mounted ||
        !_valid ||
        !cashCanWriteProfile(
          profile.permissions,
          profile.scopes,
          profile.isRestrictedView,
        )) {
      return;
    }
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CashEditorPage(
          snapshot: snapshot,
          account: account,
          event: event,
          mode: mode,
          serverUrl: _server,
          jwt: _jwt,
          baseCurrency: profile.baseCurrency!,
          lease: _lease,
          service: widget.service,
          isContextValid: () => _valid,
        ),
      ),
    );
    if (_valid && result == true) {
      await refresh();
      if (_valid) widget.onChanged();
    }
  }

  Future<void> _delete(CashSnapshot s, CashEvent event) async {
    if (!_valid || !_write || event.linked) return;
    final cmd = CashCommand(
      method: 'DELETE',
      path: '/api/v1/account/$_id/cash/events/${event.id}',
      payload: {'expectedRevision': s.revision},
      label: 'Delete Cash event',
      kind: CashCommandKind.deleteEvent,
      accounts: {_id: s.revision},
      currencies: {_id: s.currency},
      eventId: event.id,
    );
    final result = await Navigator.of(context).push<bool>(
      CashReviewRoute(
        builder: (reviewKey) => CashReviewPage(
          key: reviewKey,
          command: cmd,
          rows: {
            CashReviewField.date: event.date,
            CashReviewField.sequence: '${event.sequence}',
            CashReviewField.type: event.type,
            CashReviewField.currency: s.currency,
            if (event.type == 'CHECKPOINT')
              CashReviewField.absoluteBalance: event.amount
            else ...{
              CashReviewField.amount: event.amount,
              CashReviewField.fee: event.fee,
              CashReviewField.classification: event.classification,
            },
            CashReviewField.notes: event.comment,
          },
          serverUrl: _server,
          jwt: _jwt,
          lease: _lease,
          service: widget.service,
          isContextValid: () => _valid,
          destructive: true,
        ),
      ),
    );
    if (_valid && result == true) {
      await refresh();
      if (_valid) widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_valid) return Center(child: Text(_l10n.commonSessionExpired));
    if (!_read) return Center(child: Text(_l10n.cashReadDenied));
    return FutureBuilder<(CashSnapshot, PortfolioAccount)>(
      future: _data,
      builder: (context, state) {
        if (state.connectionState != ConnectionState.done &&
            !(_gestureRefresh && state.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(localizedCashFailure(_l10n, state.error)),
                TextButton(onPressed: refresh, child: Text(_l10n.commonRetry)),
              ],
            ),
          );
        }
        final (s, a) = state.requireData;
        final managed = a.cashManagement != null;
        return RefreshIndicator(
          key: const ValueKey('cash-pull-refresh'),
          onRefresh: () => refresh(gesture: true),
          child: ListView(
            key: const ValueKey('cash-event-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _l10n.cashMovements(s.events.length),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (_write && managed)
                    IconButton(
                      key: const ValueKey('cash-add'),
                      tooltip: _l10n.cashAddOperation,
                      onPressed: () => _openEditor(s, a),
                      icon: const Icon(Icons.add),
                    ),
                  if (managed && _write)
                    IconButton(
                      key: const ValueKey('cash-preferences'),
                      tooltip: _l10n.cashPreferences,
                      onPressed: () => _openEditor(s, a, mode: 'PREFERENCES'),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                ],
              ),
              Text(
                _l10n.accountCashBalance,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                DisplayFormat.of(context).money(s.currentBalance, s.currency),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: accountBalanceColor(context, s.currentBalance),
                ),
              ),
              if (!s.automaticOpening && s.opening['date'] != '0001-01-01')
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: _l10n.cashOpeningDate(
                          DisplayFormat.of(context).date(s.opening['date']),
                        ),
                      ),
                      TextSpan(
                        text: DisplayFormat.of(context)
                            .money(s.opening['balance'], s.currency),
                        style: TextStyle(
                          color: accountBalanceColor(
                            context,
                            s.opening['balance'],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!managed) ...[
                Text(_l10n.cashManagedPreview),
                if (_write)
                  OutlinedButton(
                    key: const ValueKey('cash-activate'),
                    onPressed: () => _openEditor(s, a, mode: 'PREFERENCES'),
                    child: Text(_l10n.cashEnableManagement),
                  ),
              ],
              for (final e in s.events)
                Card(
                  key: ValueKey('cash-event-${e.id}'),
                  child: InkWell(
                    onTap: e.orderId == null
                        ? null
                        : () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => ActivityDetailPage(
                                activityId: e.orderId!,
                                serverUrl: _server,
                                jwt: _jwt,
                                baseCurrency: widget.baseCurrency,
                                client: widget.service.reader,
                              ),
                            ),
                          ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Builder(builder: (_) => _eventTitle(e)),
                          const SizedBox(height: 8),
                          Text(
                            e.type == 'CHECKPOINT'
                                ? _l10n.cashAbsoluteBalanceValue(
                                    DisplayFormat.of(context)
                                        .money(e.amount, s.currency),
                                  )
                                : _l10n.cashValue(
                                    DisplayFormat.of(context)
                                        .money(e.amount, s.currency),
                                  ),
                            key: ValueKey('cash-amount-${e.id}'),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.normal,
                                  color: e.type == 'CHECKPOINT'
                                      ? accountBalanceColor(context, e.amount)
                                      : null,
                                ),
                          ),
                          if (e.orderId != null)
                            Text(_l10n.cashIncludesCharges),
                          if (e.orderId == null &&
                              !RegExp(r'^-?0(?:\.0+)?$').hasMatch(e.fee))
                            Text(
                              _l10n.cashFeeValue(
                                DisplayFormat.of(context)
                                    .money(e.fee, s.currency),
                              ),
                              key: ValueKey('cash-fee-${e.id}'),
                            ),
                          if (e.classification != null)
                            Text(
                              localizedCashClassification(
                                _l10n,
                                e.classification,
                              ),
                              key: ValueKey('cash-classification-${e.id}'),
                            ),
                          if (e.comment != null && e.comment!.trim().isNotEmpty)
                            Text(
                              e.comment!,
                              key: ValueKey('cash-notes-${e.id}'),
                            ),
                          if (e.json['transferCounterparty']
                              case {
                                'amount': final String counterpartyAmount,
                                'currency': final String counterpartyCurrency,
                              }
                              when counterpartyAmount.trim().isNotEmpty &&
                                  counterpartyCurrency.trim().isNotEmpty)
                            Text(
                              _l10n.cashCounterpartyAmount(
                                DisplayFormat.of(context).money(
                                  counterpartyAmount,
                                  counterpartyCurrency,
                                ),
                              ),
                            ),
                          if (e.transferId != null ||
                              e.json['transferCounterparty'] is Map)
                            Text(_l10n.cashLinkedTransferNotice),
                          if (_write && managed && !e.linked)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  tooltip: _l10n.cashEditEvent,
                                  onPressed: () => _openEditor(s, a, event: e),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: _l10n.cashDeleteEvent,
                                  onPressed: () => _delete(s, e),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class CashEditorPage extends StatefulWidget {
  const CashEditorPage({
    super.key,
    required this.snapshot,
    required this.account,
    required this.serverUrl,
    required this.jwt,
    required this.baseCurrency,
    required this.lease,
    required this.service,
    required this.isContextValid,
    this.event,
    this.mode,
  });
  final CashSnapshot snapshot;
  final PortfolioAccount account;
  final String serverUrl, jwt, baseCurrency;
  final ActivitySessionLease lease;
  final CashService service;
  final bool Function() isContextValid;
  final CashEvent? event;
  final String? mode;
  @override
  State<CashEditorPage> createState() => _CashEditorPageState();
}

class _CashEditorPageState extends State<CashEditorPage> {
  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  final _date = TextEditingController(),
      _amount = TextEditingController(),
      _fee = TextEditingController(text: '0'),
      _notes = TextEditingController();
  String _operation = 'DEPOSIT';
  String? _classification, _destination;
  Object? _error;
  bool _automatic = true, _include = true, _openingReview = false;
  late final ActivitySessionLease _lease = widget.lease;
  late final CashSnapshot _snapshot = widget.snapshot;
  late final String _server = widget.serverUrl, _jwt = widget.jwt;
  Future<PortfolioAccountsCatalog>? _accounts;
  bool get _valid =>
      mounted &&
      _lease.isValid &&
      identical(_lease, widget.lease) &&
      identical(_snapshot, widget.snapshot) &&
      _server == widget.serverUrl &&
      _jwt == widget.jwt &&
      widget.isContextValid();
  @override
  void initState() {
    super.initState();
    _lease.addListener(_changed);
    _operation =
        widget.mode ??
        (widget.event?.type == 'CHECKPOINT'
            ? 'CHECKPOINT'
            : widget.event?.amount.startsWith('-') == true
            ? 'WITHDRAWAL'
            : 'DEPOSIT');
    _date.text =
        widget.event?.date ?? DateTime.now().toIso8601String().substring(0, 10);
    _amount.text = widget.event?.amount ?? '';
    if (_operation == 'WITHDRAWAL') {
      _amount.text = _amount.text.replaceFirst('-', '');
    }
    _fee.text = widget.event?.fee ?? '0';
    _notes.text = widget.event?.comment ?? '';
    _classification = widget.event?.classification;
    _automatic = widget.account.cashManagement == null
        ? true
        : _snapshot.defaultUpdateCash;
    _include = _snapshot.includeCashInPortfolio;
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lease.removeListener(_changed);
    for (final c in [_date, _amount, _fee, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _review() async {
    if (!_valid || _openingReview) return;
    setState(() => _openingReview = true);
    try {
      final s = _snapshot;
      late CashCommand command;
      final rows = <CashReviewField, Object?>{
        CashReviewField.operation: _operation,
        CashReviewField.account: widget.account.name,
        CashReviewField.currency: s.currency,
      };
      if (_operation == 'PREFERENCES') {
        command = CashCommand(
          method: 'PUT',
          path: '/api/v1/account/${s.accountId}/cash/preferences',
          payload: {
            'expectedRevision': s.revision,
            'defaultUpdateCash': _automatic,
            if (s.supportsPortfolioPreference)
              'includeCashInPortfolio': _include,
          },
          label: widget.account.cashManagement == null
              ? 'Enable Cash Management'
              : 'Save Cash preferences',
          kind: widget.account.cashManagement == null
              ? CashCommandKind.activate
              : CashCommandKind.preferences,
          accounts: {s.accountId: s.revision},
          currencies: {s.accountId: s.currency},
        );
        rows.addAll({
          CashReviewField.automatic: _automatic,
          CashReviewField.includeInPortfolio: s.supportsPortfolioPreference
              ? _include
              : CashReviewNotice.notConfigurable,
          CashReviewField.history: CashReviewNotice.preservedHistory,
        });
      } else if (_operation == 'TRANSFER') {
        if (_destination == null || _destination == s.accountId) {
          throw const CashValidationException(
            CashValidationKind.destinationRequired,
            'Choose a different destination account',
          );
        }
        final text = cashDecimal(_amount.text.trim());
        final number = num.tryParse(text);
        String canonical(String v) => v.contains('.')
            ? v
                  .replaceFirst(RegExp(r'0+$'), '')
                  .replaceFirst(RegExp(r'\.$'), '')
            : v;
        if (number == null ||
            !number.isFinite ||
            number <= 0 ||
            canonical(formatActivityNumber(number.toDouble())) !=
                canonical(text)) {
          throw const CashValidationException(
            CashValidationKind.transferAmount,
            'Enter an exactly representable positive transfer amount',
          );
        }
        final destinationId = _destination!;
        final catalogFuture = _accounts;
        if (catalogFuture == null) {
          throw const CashValidationException(
            CashValidationKind.destinationUnavailable,
            'Destination account unavailable',
          );
        }
        final catalog = await catalogFuture;
        if (!mounted || !_valid) return;

        final matches = catalog.accounts.where(
          (account) => account.id == destinationId,
        );
        if (matches.length != 1 || matches.single.name.trim().isEmpty) {
          throw const CashValidationException(
            CashValidationKind.destinationUnavailable,
            'Destination account unavailable',
          );
        }
        final destination = matches.single;

        final target = await widget.service.load(_server, _jwt, destinationId);
        if (!mounted || !_valid) return;
        if (_destination != destinationId ||
            _operation != 'TRANSFER' ||
            target.accountId != destinationId ||
            destination.currency != target.currency) {
          throw const CashValidationException(
            CashValidationKind.destinationChanged,
            'Destination account changed. Reopen the editor.',
          );
        }
        command = CashCommand(
          method: 'POST',
          path: '/api/v1/account/transfer-balance',
          payload: {
            'accountIdFrom': s.accountId,
            'accountIdTo': target.accountId,
            'balance': number,
            'cashRevisions': {
              s.accountId: s.revision,
              target.accountId: target.revision,
            },
          },
          label: 'Transfer balance',
          kind: CashCommandKind.transfer,
          accounts: {
            s.accountId: s.revision,
            target.accountId: target.revision,
          },
          currencies: {
            s.accountId: s.currency,
            target.accountId: target.currency,
          },
          allowEmpty: true,
        );
        rows.addAll({
          CashReviewField.sourceAmount: '$text ${s.currency}',
          CashReviewField.destination: destination.name,
          CashReviewField.destinationCurrency: target.currency,
          CashReviewField.convertedAmount: CashReviewNotice.serverConversion,
          CashReviewField.date: CashReviewNotice.serverDate,
          CashReviewField.fee: CashReviewNotice.noTransferFees,
        });
      } else {
        final date = cashDate(_date.text.trim());
        if (date.compareTo(DateTime.now().toIso8601String().substring(0, 10)) >
            0) {
          throw const CashValidationException(
            CashValidationKind.futureDate,
            'Cash dates cannot be in the future',
          );
        }
        var amount = cashDecimal(_amount.text.trim());
        final fee = cashDecimal(_fee.text.trim());
        if (_operation != 'CHECKPOINT') {
          if (amount.startsWith('-') ||
              (RegExp(r'^0(?:\.0+)?$').hasMatch(amount) &&
                  RegExp(r'^0(?:\.0+)?$').hasMatch(fee))) {
            throw const CashValidationException(
              CashValidationKind.positiveAmount,
              'Enter a positive amount, or a zero-principal fee',
            );
          }
          if (_operation == 'WITHDRAWAL' &&
              !RegExp(r'^0(?:\.0+)?$').hasMatch(amount)) {
            amount = '-$amount';
          }
        }
        if (fee.startsWith('-')) {
          throw const CashValidationException(
            CashValidationKind.negativeFee,
            'Fees cannot be negative',
          );
        }
        final event = <String, dynamic>{
          'type': _operation == 'CHECKPOINT' ? 'CHECKPOINT' : 'MOVEMENT',
          if (_operation == 'CHECKPOINT') 'balance': amount,
          if (_operation != 'CHECKPOINT') 'amount': amount,
          'fee': _operation == 'CHECKPOINT' ? '0' : fee,
          'date': date,
          if (_classification != null || widget.event?.classification != null)
            'economicClassification': _operation == 'CHECKPOINT'
                ? null
                : _classification,
          'comment': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        };
        if (_notes.text.length > 2000) {
          throw const CashValidationException(
            CashValidationKind.notesLength,
            'Notes must contain at most 2000 characters',
          );
        }
        if (_operation == 'CHECKPOINT' && _classification != null) {
          throw const CashValidationException(
            CashValidationKind.reconciliationClassification,
            'Clear the classification before reconciliation',
          );
        }
        command = cashEventCommand(s, event, eventId: widget.event?.id);
        rows.addAll({
          CashReviewField.date: date,
          _operation == 'CHECKPOINT'
                  ? CashReviewField.balance
                  : CashReviewField.amount:
              amount,
          CashReviewField.fee: event['fee'] as String,
          CashReviewField.classification: _classification,
          CashReviewField.notes: event['comment'] as String?,
        });
      }
      if (!mounted || !_valid) return;
      final result = await Navigator.of(context).push<bool>(
        CashReviewRoute(
          builder: (reviewKey) => CashReviewPage(
            key: reviewKey,
            command: command,
            rows: rows,
            serverUrl: _server,
            jwt: _jwt,
            lease: _lease,
            service: widget.service,
            isContextValid: () => _valid,
          ),
        ),
      );
      if (mounted && _valid && result == true) Navigator.of(context).pop(true);
    } on FormatException catch (e) {
      if (_valid) setState(() => _error = e);
    } on CashUnsupported {
      if (_valid) {
        setState(() => _error = const CashUnsupported());
      }
    } catch (e) {
      if (_valid) {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _openingReview = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_l10n.cashOperation)),
    body: SafeArea(
      child: !_valid
          ? Center(child: Text(_l10n.commonSessionExpired))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.mode != 'PREFERENCES')
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    key: const ValueKey('cash-operation'),
                    initialValue: _operation,
                    decoration: InputDecoration(
                      labelText: _l10n.cashOperationLabel,
                    ),
                    items: [
                      for (final v in [
                        'DEPOSIT',
                        'WITHDRAWAL',
                        'CHECKPOINT',
                        if (widget.event == null) 'TRANSFER',
                      ])
                        DropdownMenuItem(
                          value: v,
                          child: Text(localizedCashOperation(_l10n, v)),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _operation = v!;
                      if (v == 'TRANSFER') {
                        _accounts ??= widget.service.reader.getAccountsCatalog(
                          serverUrl: _server,
                          jwt: _jwt,
                        );
                      }
                    }),
                  ),
                if (_operation == 'PREFERENCES') ...[
                  if (widget.account.cashManagement == null)
                    Text(_l10n.cashActivationNotice),
                  SwitchListTile(
                    title: Text(_l10n.cashAutomatic),
                    value: _automatic,
                    onChanged: (v) => setState(() => _automatic = v),
                  ),
                  SwitchListTile(
                    title: Text(_l10n.cashIncludeInPortfolio),
                    value: _include,
                    onChanged: _snapshot.supportsPortfolioPreference
                        ? (v) => setState(() => _include = v)
                        : null,
                  ),
                ] else ...[
                  if (_operation == 'TRANSFER')
                    FutureBuilder<PortfolioAccountsCatalog>(
                      future: _accounts,
                      builder: (c, s) {
                        if (s.hasError) {
                          return Text(_l10n.cashDestinationsLoadFailed);
                        }
                        if (!s.hasData) return const LinearProgressIndicator();
                        return DropdownButtonFormField<String>(
                          isExpanded: true,
                          key: const ValueKey('cash-destination'),
                          decoration: InputDecoration(
                            labelText: _l10n.cashDestinationAccount,
                          ),
                          items: [
                            for (final a in s.requireData.accounts.where(
                              (a) => a.id != _snapshot.accountId,
                            ))
                              DropdownMenuItem(
                                value: a.id,
                                child: Text('${a.name} · ${a.currency}'),
                              ),
                          ],
                          onChanged: (v) => setState(() => _destination = v),
                        );
                      },
                    )
                  else
                    TextField(
                      key: const ValueKey('cash-date'),
                      controller: _date,
                      decoration: InputDecoration(
                        labelText: _l10n.cashDateInput,
                      ),
                    ),
                  TextField(
                    key: const ValueKey('cash-amount'),
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: InputDecoration(
                      labelText: _operation == 'CHECKPOINT'
                          ? _l10n.cashBalanceLabel
                          : _l10n.cashAmountLabel,
                    ),
                  ),
                  if (_operation == 'DEPOSIT' || _operation == 'WITHDRAWAL')
                    TextField(
                      key: const ValueKey('cash-fee'),
                      controller: _fee,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: _l10n.cashFeeLabel,
                      ),
                    ),
                  if (_operation != 'TRANSFER') ...[
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: ValueKey('cash-classification-$_classification'),
                      initialValue: _classification ?? '',
                      decoration: InputDecoration(
                        labelText: _l10n.cashClassificationLabel,
                      ),
                      items: [
                        for (final v in [
                          '',
                          'EXTERNAL_CAPITAL',
                          'INCOME',
                          'EXPENSE',
                        ])
                          DropdownMenuItem(
                            value: v,
                            child: Text(localizedCashClassification(_l10n, v)),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _classification = v == '' ? null : v),
                    ),
                    TextField(
                      key: const ValueKey('cash-notes'),
                      controller: _notes,
                      maxLength: 2000,
                      decoration: InputDecoration(labelText: _l10n.commonNotes),
                    ),
                  ],
                ],
                if (_error != null) Text(localizedCashFailure(_l10n, _error)),
                const SizedBox(height: 24),
                FilledButton(
                  key: const ValueKey('cash-editor-review'),
                  onPressed: _openingReview ? null : _review,
                  child: Text(_l10n.cashReviewOperation),
                ),
              ],
            ),
    ),
  );
}
