import 'display_format.dart';
import 'account_balance_color.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';
import 'cash_models.dart';
import 'cash_service.dart';
import 'cash_client.dart';

class CashReviewRoute extends MaterialPageRoute<bool> {
  CashReviewRoute._({required super.builder, required this.result});
  final bool? Function() result;
  factory CashReviewRoute({
    required Widget Function(GlobalKey<CashReviewPageState>) builder,
  }) {
    final key = GlobalKey<CashReviewPageState>();
    return CashReviewRoute._(
      result: () => key.currentState?.navigationResult,
      builder: (_) => builder(key),
    );
  }
  @override
  bool? get currentResult => result();
}

class CashReviewPage extends StatefulWidget {
  const CashReviewPage({
    super.key,
    required this.command,
    required this.rows,
    required this.serverUrl,
    required this.jwt,
    required this.lease,
    required this.service,
    required this.isContextValid,
    this.destructive = false,
  });
  final CashCommand command;
  final Map<String, String> rows;
  final String serverUrl, jwt;
  final ActivitySessionLease lease;
  final CashService service;
  final bool Function() isContextValid;
  final bool destructive;
  @override
  State<CashReviewPage> createState() => CashReviewPageState();
}

class CashReviewPageState extends State<CashReviewPage> {
  String _displayRow(String key, String value) {
    final format = DisplayFormat.of(context);
    if (key == 'Date' && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(value)) {
      return format.date(value);
    }
    if (const {
      'Balance',
      'Amount',
      'Fee',
      'Source amount',
      'Target amount',
      'Absolute balance',
    }.contains(key)) {
      final match = RegExp(r'^([+-]?[0-9]+(?:\.[0-9]+)?) ([A-Za-z]{3})$')
          .firstMatch(value);
      if (match != null) {
        return format.money(match[1], match[2], detailed: true);
      }
      final currency = widget.rows['Currency'];
      if (currency != null &&
          RegExp(r'^[+-]?[0-9]+(?:\.[0-9]+)?$').hasMatch(value)) {
        return format.money(value, currency, detailed: true);
      }
    }
    return value;
  }

  bool _busy = false,
      _attempted = false,
      _completed = false,
      _unknown = false,
      _confirm = false,
      _confirmationAttempted = false;
  String? _error;
  late final ActivitySessionLease _lease = widget.lease;
  late final String _server = widget.serverUrl, _jwt = widget.jwt;
  late final CashCommand _command = widget.command;
  bool get _valid =>
      mounted &&
      _lease.isValid &&
      identical(_lease, widget.lease) &&
      identical(_command, widget.command) &&
      _server == widget.serverUrl &&
      _jwt == widget.jwt &&
      widget.isContextValid();
  bool? get navigationResult =>
      _valid && (_completed || _unknown) ? true : null;
  @override
  void initState() {
    super.initState();
    _lease.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lease.removeListener(_changed);
    super.dispose();
  }

  Future<void> _submit({bool confirm = false}) async {
    if (!_valid ||
        _busy ||
        (!confirm && _attempted) ||
        (confirm && (!_confirm || _confirmationAttempted))) {
      return;
    }
    if (confirm) _confirmationAttempted = true;
    setState(() {
      _busy = true;
      _attempted = true;
      _confirm = false;
      _error = null;
    });
    try {
      await widget.service.execute(
        _server,
        _jwt,
        _command,
        () => _valid,
        confirmNegative: confirm,
      );
      if (_valid) setState(() => _completed = true);
    } on CashFailure catch (e) {
      if (_valid) {
        final d = e.details;
        final id = d['accountId'];
        final revision = d['revision'];
        var validDate = false;
        try {
          cashDate(d['negativeBalanceDate']);
          validDate = true;
        } catch (_) {}
        final challenge =
            !confirm &&
            d['code'] == 'CASH_CONFIRMATION_REQUIRED' &&
            id is String &&
            revision is int &&
            _command.accounts[id] == revision &&
            validDate;
        setState(() {
          _unknown = e.uncertain;
          _error = e.message;
          _confirm = challenge;
        });
      }
    } catch (_) {
      if (_valid) {
        setState(
          () => _error =
              'Cash data could not be verified. Reload and review again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget? action;
    if (!_valid) {
      action = null;
    } else if (_completed || _unknown) {
      action = FilledButton(
        key: const ValueKey('cash-review-done'),
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(_unknown ? 'Return and refresh' : 'Done'),
      );
    } else if (_confirm) {
      action = FilledButton(
        key: const ValueKey('cash-review-confirm-negative'),
        onPressed: _busy ? null : () => _submit(confirm: true),
        child: const Text('Confirm negative Cash balance'),
      );
    } else if (!_attempted) {
      action = FilledButton(
        key: const ValueKey('cash-review-save'),
        onPressed: _busy ? null : _submit,
        style: widget.destructive
            ? FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              )
            : null,
        child: Text(widget.command.label),
      );
    } else {
      action = null;
    }
    return PopScope<bool>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.destructive ? 'Delete Cash event' : 'Review Cash'),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_valid)
                Card(
                  key: const ValueKey('cash-review-card'),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final row in widget.rows.entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(child: Text(row.key)),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(
                                    _displayRow(row.key, row.value),
                                    textAlign: TextAlign.end,
                                    style: row.key == 'Balance'
                                        ? TextStyle(
                                            color: accountBalanceColor(
                                              context,
                                              row.value.split(' ').first,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (widget.destructive)
                const Text(
                  'This manual event will be permanently deleted. Balances will be rebuilt by the server.',
                ),
              const SizedBox(height: 20),
              if (_busy) const LinearProgressIndicator(),
              Text(
                !_valid
                    ? 'Session expired.'
                    : _completed
                    ? 'Cash operation completed.'
                    : _unknown
                    ? 'The result is uncertain. Return and refresh before continuing.'
                    : _error ?? 'Review before saving.',
                key: const ValueKey('cash-review-status'),
              ),
              if (_confirm)
                const Text(
                  'Confirm only if you accept the negative Cash balance at the reviewed revisions.',
                ),
              const SizedBox(height: 20),
              if (!_busy && !_completed && !_unknown) ...[
                OutlinedButton(
                  key: const ValueKey('cash-review-back'),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    widget.destructive ? 'Back to Cash' : 'Back to editor',
                  ),
                ),
                const SizedBox(height: 8),
              ],
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}
