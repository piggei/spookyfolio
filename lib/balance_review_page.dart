import 'display_format.dart';

import 'package:material_ui/material_ui.dart';

import 'account_balance_color.dart';
import 'activity_session_lease.dart';
import 'activity_write_models.dart';
import 'balance_management_service.dart';
import 'balance_write_models.dart';
import 'portfolio_client.dart';

class BalanceReviewRoute extends MaterialPageRoute<bool> {
  BalanceReviewRoute._({required super.builder, required this.result});
  final bool? Function() result;
  factory BalanceReviewRoute({
    required Widget Function(GlobalKey<BalanceReviewPageState>) builder,
  }) {
    final key = GlobalKey<BalanceReviewPageState>();
    return BalanceReviewRoute._(
      result: () => key.currentState?.navigationResult,
      builder: (_) => builder(key),
    );
  }
  @override
  bool? get currentResult => result();
}

class BalanceReviewPage extends StatefulWidget {
  const BalanceReviewPage({
    super.key,
    required this.server,
    required this.jwt,
    required this.lease,
    required this.service,
    required this.reviewed,
    required this.date,
    required this.original,
    required this.isCurrent,
    required this.isGhostfolioNg,
    this.request,
    this.delete = false,
  });
  final String server, jwt, date;
  final ActivitySessionLease lease;
  final BalanceManagementService service;
  final BalanceContext reviewed;
  final PortfolioAccountBalance? original;
  final BalanceWriteRequest? request;
  final bool delete, isGhostfolioNg;
  final bool Function() isCurrent;
  @override
  State<BalanceReviewPage> createState() => BalanceReviewPageState();
}

class BalanceReviewPageState extends State<BalanceReviewPage> {
  bool _busy = false, _attempted = false, _completed = false, _unknown = false;
  String? _error;
  late final _lease = widget.lease;
  late final _context = widget.reviewed;
  late final _server = widget.server, _jwt = widget.jwt;
  late final _request = widget.request;
  late final _original = widget.original;
  late final _date = widget.date;
  late final _delete = widget.delete;
  bool get _valid =>
      mounted &&
      _lease.isValid &&
      identical(_lease, widget.lease) &&
      identical(_context, widget.reviewed) &&
      identical(_request, widget.request) &&
      identical(_original, widget.original) &&
      _date == widget.date &&
      _delete == widget.delete &&
      _server == widget.server &&
      _jwt == widget.jwt &&
      widget.isCurrent();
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

  Future<void> _submit() async {
    if (!_valid || _busy || _attempted) return;
    setState(() {
      _busy = true;
      _attempted = true;
      _error = null;
    });
    try {
      await widget.service.execute(
        server: _server,
        jwt: _jwt,
        reviewed: _context,
        isGhostfolioNg: widget.isGhostfolioNg,
        isCurrent: () => _valid,
        date: _date,
        original: _original,
        request: _request,
        delete: _delete,
      );
      if (_valid) setState(() => _completed = true);
    } on BalanceFailure catch (e) {
      if (_valid) {
        setState(() {
          _unknown = e.uncertain;
          _error = e.message;
        });
      }
    } catch (_) {
      if (_valid) {
        setState(
          () => _error = 'Balance data could not be verified. Return and reload before continuing.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget row(
    String title,
    String value, {
    Object? balance,
    bool money = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(title)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: money ? accountBalanceColor(context, balance) : null,
            ),
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final currency = _context.account.currency;
    final old = _original?.value;
    final String? value = _delete
        ? old == null
              ? null
              : formatActivityNumber(old)
        : _request?.balance;
    final replace = !_delete && _original != null;
    return PopScope<bool>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_delete ? 'Delete balance' : 'Review balance'),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_valid)
                Card(
                  key: const ValueKey('balance-review-card'),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _context.account.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        row('Date', DisplayFormat.of(context).date(_date)),
                        row('Currency', currency),
                        if (!_delete)
                          row(
                            'Previously recorded balance',
                            old == null
                                ? 'No recorded balance'
                                : DisplayFormat.of(context)
                                      .money(old, currency, detailed: true),
                            balance: old,
                            money: true,
                          ),
                        row(
                          _delete ? 'Balance' : 'New balance',
                          value == null
                              ? 'Not available'
                              : DisplayFormat.of(context)
                                    .money(value, currency, detailed: true),
                          balance: value,
                          money: true,
                        ),
                        if (_original?.comment != null)
                          row('Notes (preserved)', _original!.comment!),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              Text(
                _delete
                    ? 'This deletes the recorded balance for this date and changes balance history. Activities are not deleted.'
                    : replace
                    ? 'This replaces the balance already recorded for this date. It does not add a cash movement.'
                    : 'Saving sets the balance for this date. It replaces any balance recorded for the same date; it does not add a cash movement.',
                key: const ValueKey('balance-review-information'),
              ),
              if (_busy) const LinearProgressIndicator(),
              Text(
                !_valid
                    ? 'Session expired.'
                    : _completed
                    ? (_delete ? 'Balance deleted.' : 'Balance saved.')
                    : _unknown
                    ? 'The result is uncertain. Return and refresh before continuing.'
                    : _error ?? 'Review before saving.',
                key: const ValueKey('balance-review-status'),
              ),
              const SizedBox(height: 20),
              if (!_busy && !_completed && !_unknown) ...[
                OutlinedButton(
                  key: const ValueKey('balance-review-back'),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(_delete ? 'Back to balances' : 'Back to editor'),
                ),
                const SizedBox(height: 8),
              ],
              if (_valid && (_completed || _unknown))
                FilledButton(
                  key: const ValueKey('balance-review-done'),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(_unknown ? 'Return and refresh' : 'Done'),
                )
              else if (_valid && !_attempted)
                FilledButton(
                  key: const ValueKey('balance-review-save'),
                  onPressed: _busy ? null : _submit,
                  style: _delete
                      ? FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                        )
                      : null,
                  child: Text(_delete ? 'Delete balance' : 'Save balance'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
