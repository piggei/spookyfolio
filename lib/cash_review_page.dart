import 'l10n/generated/app_localizations.dart';
import 'cash_l10n.dart';
import 'cash_review_models.dart';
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
  final Map<CashReviewField, Object?> rows;
  final String serverUrl, jwt;
  final ActivitySessionLease lease;
  final CashService service;
  final bool Function() isContextValid;
  final bool destructive;
  @override
  State<CashReviewPage> createState() => CashReviewPageState();
}

class CashReviewPageState extends State<CashReviewPage> {
  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  String _displayRow(CashReviewField key, Object? value) {
    if (value is CashReviewNotice) {
      return localizedCashReviewNotice(_l10n, value);
    }
    if (value is bool) return value ? _l10n.commonYes : _l10n.commonNo;
    if (key == CashReviewField.classification) {
      return localizedCashClassification(_l10n, value as String?);
    }
    if (value == null) return _l10n.commonNone;
    final text = value.toString();
    if (key == CashReviewField.operation || key == CashReviewField.type) {
      return localizedCashOperation(_l10n, text);
    }
    final format = DisplayFormat.of(context);
    if (key == CashReviewField.date &&
        RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(text)) {
      return format.date(text);
    }
    if (const {
      CashReviewField.balance,
      CashReviewField.amount,
      CashReviewField.fee,
      CashReviewField.sourceAmount,
      CashReviewField.targetAmount,
      CashReviewField.absoluteBalance,
    }.contains(key)) {
      final match = RegExp(r'^([+-]?[0-9]+(?:\.[0-9]+)?) ([A-Za-z]{3})$')
          .firstMatch(text);
      if (match != null) {
        return format.money(match[1], match[2], detailed: true);
      }
      final currency = widget.rows[CashReviewField.currency];
      if (currency is String &&
          RegExp(r'^[+-]?[0-9]+(?:\.[0-9]+)?$').hasMatch(text)) {
        return format.money(text, currency, detailed: true);
      }
    }
    return text;
  }

  bool _busy = false,
      _attempted = false,
      _completed = false,
      _unknown = false,
      _confirm = false,
      _confirmationAttempted = false;
  Object? _error;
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
          _error = e;
          _confirm = challenge;
        });
      }
    } catch (_) {
      if (_valid) {
        setState(
          () => _error = const CashFailure(
            'Cash data could not be verified. Reload and review again.',
            kind: CashFailureKind.resultUnverified,
          ),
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
        child: Text(_unknown ? _l10n.cashReturnRefresh : _l10n.commonDone),
      );
    } else if (_confirm) {
      action = FilledButton(
        key: const ValueKey('cash-review-confirm-negative'),
        onPressed: _busy ? null : () => _submit(confirm: true),
        child: Text(_l10n.cashConfirmNegative),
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
        child: Text(localizedCashCommand(_l10n, widget.command)),
      );
    } else {
      action = null;
    }
    return PopScope<bool>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.destructive ? _l10n.cashDeleteEvent : _l10n.cashReviewTitle,
          ),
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
                                Expanded(
                                  child: Text(
                                    localizedCashReviewField(_l10n, row.key),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(
                                    _displayRow(row.key, row.value),
                                    textAlign: TextAlign.end,
                                    style: row.key == CashReviewField.balance
                                        ? TextStyle(
                                            color: accountBalanceColor(
                                              context,
                                              row.value
                                                  .toString()
                                                  .split(' ')
                                                  .first,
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
              if (widget.destructive) Text(_l10n.cashDeleteNotice),
              const SizedBox(height: 12),
              if (_busy) const LinearProgressIndicator(),
              if (!_valid || _completed || _unknown || _error != null || _busy)
                Text(
                  !_valid
                      ? _l10n.commonSessionExpired
                      : _completed
                      ? _l10n.cashCompleted
                      : _unknown
                      ? _l10n.cashResultUncertain
                      : _error == null
                      ? _l10n.accountSaving
                      : localizedCashFailure(_l10n, _error),
                  key: const ValueKey('cash-review-status'),
                ),
              if (_confirm) Text(_l10n.cashNegativeNotice),
              if (!_valid ||
                  _completed ||
                  _unknown ||
                  _error != null ||
                  _busy ||
                  _confirm)
                const SizedBox(height: 12),
              if (!_busy && !_completed && !_unknown) ...[
                OutlinedButton(
                  key: const ValueKey('cash-review-back'),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    widget.destructive
                        ? _l10n.cashBack
                        : _l10n.commonBackToEditor,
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
