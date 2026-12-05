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
      ? _eventHeader(event, cashEventLabel(event))
      : FutureBuilder<PortfolioActivity?>(
          future: _activityLabel(event.orderId!),
          builder: (context, result) => _eventHeader(
            event,
            cashEventLabel(event, activityType: result.data?.type),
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
          const SnackBar(
            content: Text('Could not verify the current financial context.'),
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
            'Date': event.date,
            'Sequence': '${event.sequence}',
            'Type': event.type == 'CHECKPOINT'
                ? cashEventLabel(event)
                : event.type,
            'Currency': s.currency,
            if (event.type == 'CHECKPOINT')
              'Absolute balance': event.amount
            else ...{
              'Amount': event.amount,
              'Fee': event.fee,
              'Classification': event.classification ?? 'Unclassified',
            },
            'Notes': event.comment ?? 'None',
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
    if (!_valid) return const Center(child: Text('Session expired.'));
    if (!_read) return const Center(child: Text('Cash read access denied.'));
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
                Text(
                  state.error is CashUnsupported
                      ? 'This server does not support NG Cash.'
                      : state.error is CashFailure
                      ? (state.error as CashFailure).message
                      : 'Cash data could not be verified.',
                ),
                TextButton(onPressed: refresh, child: const Text('Retry')),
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
                      'Cash Movements (${s.events.length})',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (_write && managed)
                    IconButton(
                      key: const ValueKey('cash-add'),
                      tooltip: 'Add Cash operation',
                      onPressed: () => _openEditor(s, a),
                      icon: const Icon(Icons.add),
                    ),
                  if (managed && _write)
                    IconButton(
                      key: const ValueKey('cash-preferences'),
                      tooltip: 'Cash preferences',
                      onPressed: () => _openEditor(s, a, mode: 'PREFERENCES'),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                ],
              ),
              Text(
                'Cash balance',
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
                        text:
                            'Opening: ${DisplayFormat.of(context).date(s.opening['date'])} · ',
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
                const Text(
                  'Cash Management is not active. The preview preserves legacy balance history; viewing it makes no changes.',
                ),
                if (_write)
                  OutlinedButton(
                    key: const ValueKey('cash-activate'),
                    onPressed: () => _openEditor(s, a, mode: 'PREFERENCES'),
                    child: const Text('Enable Cash Management'),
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
                                ? 'Absolute balance: ${DisplayFormat.of(context).money(e.amount, s.currency)}'
                                : 'Value: ${DisplayFormat.of(context).money(e.amount, s.currency)}',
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
                            const Text('Includes activity charges'),
                          if (e.orderId == null &&
                              !RegExp(r'^-?0(?:\.0+)?$').hasMatch(e.fee))
                            Text(
                              'Fee: ${DisplayFormat.of(context).money(e.fee, s.currency)}',
                              key: ValueKey('cash-fee-${e.id}'),
                            ),
                          if (e.classification != null)
                            Text(
                              e.classification!,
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
                              'Counterparty amount: ${DisplayFormat.of(context).money(counterpartyAmount, counterpartyCurrency)}',
                            ),
                          if (e.transferId != null ||
                              e.json['transferCounterparty'] is Map)
                            const Text(
                              'Linked transfers cannot be edited or deleted as manual events.',
                            ),
                          if (_write && managed && !e.linked)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  tooltip: 'Edit Cash event',
                                  onPressed: () => _openEditor(s, a, event: e),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Delete Cash event',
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
  final _date = TextEditingController(),
      _amount = TextEditingController(),
      _fee = TextEditingController(text: '0'),
      _notes = TextEditingController();
  String _operation = 'DEPOSIT';
  String? _classification, _destination, _error;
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
      final rows = <String, String>{
        'Operation': _operation,
        'Account': widget.account.name,
        'Currency': s.currency,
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
          accounts: {s.accountId: s.revision},
          currencies: {s.accountId: s.currency},
        );
        rows.addAll({
          'Always update cash balance': _automatic ? 'Yes' : 'No',
          'Include cash in portfolio': s.supportsPortfolioPreference
              ? (_include ? 'Yes' : 'No')
              : 'Not configurable on this server',
          'History': 'Existing balance history is preserved as reconciliations. Missing activity movements are not reconstructed.',
        });
      } else if (_operation == 'TRANSFER') {
        if (_destination == null || _destination == s.accountId) {
          throw const FormatException('Choose a different destination account');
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
          throw const FormatException(
            'Enter an exactly representable positive transfer amount',
          );
        }
        final destinationId = _destination!;
        final catalogFuture = _accounts;
        if (catalogFuture == null) {
          throw const FormatException('Destination account unavailable');
        }
        final catalog = await catalogFuture;
        if (!mounted || !_valid) return;

        final matches = catalog.accounts.where(
          (account) => account.id == destinationId,
        );
        if (matches.length != 1 || matches.single.name.trim().isEmpty) {
          throw const FormatException('Destination account unavailable');
        }
        final destination = matches.single;

        final target = await widget.service.load(_server, _jwt, destinationId);
        if (!mounted || !_valid) return;
        if (_destination != destinationId ||
            _operation != 'TRANSFER' ||
            target.accountId != destinationId ||
            destination.currency != target.currency) {
          throw const FormatException(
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
          'Source amount': '$text ${s.currency}',
          'Destination': destination.name,
          'Destination currency': target.currency,
          'Converted amount': 'Determined by the server',
          'Date': 'Today (server date)',
          'Fee': '0 (contract does not support transfer fees)',
        });
      } else {
        final date = cashDate(_date.text.trim());
        if (date.compareTo(DateTime.now().toIso8601String().substring(0, 10)) >
            0) {
          throw const FormatException('Cash dates cannot be in the future');
        }
        var amount = cashDecimal(_amount.text.trim());
        final fee = cashDecimal(_fee.text.trim());
        if (_operation != 'CHECKPOINT') {
          if (amount.startsWith('-') ||
              (RegExp(r'^0(?:\.0+)?$').hasMatch(amount) &&
                  RegExp(r'^0(?:\.0+)?$').hasMatch(fee))) {
            throw const FormatException(
              'Enter a positive amount, or a zero-principal fee',
            );
          }
          if (_operation == 'WITHDRAWAL' &&
              !RegExp(r'^0(?:\.0+)?$').hasMatch(amount)) {
            amount = '-$amount';
          }
        }
        if (fee.startsWith('-')) {
          throw const FormatException('Fees cannot be negative');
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
          throw const FormatException(
            'Notes must contain at most 2000 characters',
          );
        }
        if (_operation == 'CHECKPOINT' && _classification != null) {
          throw const FormatException(
            'Clear the classification before reconciliation',
          );
        }
        command = cashEventCommand(s, event, eventId: widget.event?.id);
        rows.addAll({
          'Date': date,
          _operation == 'CHECKPOINT' ? 'Balance' : 'Amount': amount,
          'Fee': event['fee'] as String,
          'Classification': _classification ?? 'Unclassified',
          'Notes': event['comment'] as String? ?? 'None',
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
      if (_valid) setState(() => _error = e.message);
    } on CashUnsupported {
      if (_valid) {
        setState(() => _error = 'The destination does not support NG Cash.');
      }
    } catch (e) {
      if (_valid) {
        setState(
          () => _error = e is CashFailure
              ? e.message
              : 'Could not verify Cash data.',
        );
      }
    } finally {
      if (mounted) setState(() => _openingReview = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cash operation')),
    body: SafeArea(
      child: !_valid
          ? const Center(child: Text('Session expired.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.mode != 'PREFERENCES')
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    key: const ValueKey('cash-operation'),
                    initialValue: _operation,
                    decoration: const InputDecoration(labelText: 'Operation'),
                    items: [
                      for (final v in [
                        'DEPOSIT',
                        'WITHDRAWAL',
                        'CHECKPOINT',
                        if (widget.event == null) 'TRANSFER',
                      ])
                        DropdownMenuItem(value: v, child: Text(v)),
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
                    const Text(
                      'Explicit activation preserves existing dated balances; viewing the preview does not migrate data.',
                    ),
                  SwitchListTile(
                    title: const Text('Always update cash balance'),
                    value: _automatic,
                    onChanged: (v) => setState(() => _automatic = v),
                  ),
                  SwitchListTile(
                    title: const Text('Include cash in portfolio'),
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
                          return const Text(
                            'Could not load destination accounts. Return and retry.',
                          );
                        }
                        if (!s.hasData) return const LinearProgressIndicator();
                        return DropdownButtonFormField<String>(
                          isExpanded: true,
                          key: const ValueKey('cash-destination'),
                          decoration: const InputDecoration(
                            labelText: 'Destination account',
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
                      decoration: const InputDecoration(
                        labelText: 'Date (YYYY-MM-DD)',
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
                          ? 'Balance'
                          : 'Amount',
                    ),
                  ),
                  if (_operation == 'DEPOSIT' || _operation == 'WITHDRAWAL')
                    TextField(
                      key: const ValueKey('cash-fee'),
                      controller: _fee,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Fee'),
                    ),
                  if (_operation != 'TRANSFER') ...[
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: ValueKey('cash-classification-$_classification'),
                      initialValue: _classification ?? '',
                      decoration: const InputDecoration(
                        labelText: 'Economic classification',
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
                            child: Text(v.isEmpty ? 'Unclassified' : v),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _classification = v == '' ? null : v),
                    ),
                    TextField(
                      key: const ValueKey('cash-notes'),
                      controller: _notes,
                      maxLength: 2000,
                      decoration: const InputDecoration(labelText: 'Notes'),
                    ),
                  ],
                ],
                if (_error != null) Text(_error!),
                const SizedBox(height: 24),
                FilledButton(
                  key: const ValueKey('cash-editor-review'),
                  onPressed: _openingReview ? null : _review,
                  child: const Text('Review Cash operation'),
                ),
              ],
            ),
    ),
  );
}
