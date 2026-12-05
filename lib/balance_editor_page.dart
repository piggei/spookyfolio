import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';
import 'activity_write_models.dart';
import 'balance_management_service.dart';
import 'balance_review_page.dart';
import 'balance_write_models.dart';
import 'portfolio_client.dart';

class BalanceEditorPage extends StatefulWidget {
  const BalanceEditorPage({
    super.key,
    required this.server,
    required this.jwt,
    required this.lease,
    required this.service,
    required this.contextData,
    required this.isCurrent,
    required this.isGhostfolioNg,
    this.original,
  });
  final String server, jwt;
  final ActivitySessionLease lease;
  final BalanceManagementService service;
  final BalanceContext contextData;
  final PortfolioAccountBalance? original;
  final bool Function() isCurrent;
  final bool isGhostfolioNg;
  @override
  State<BalanceEditorPage> createState() => _BalanceEditorPageState();
}

class _BalanceEditorPageState extends State<BalanceEditorPage> {
  final _date = TextEditingController(), _amount = TextEditingController();
  bool _opening = false;
  String? _error;
  late final _lease = widget.lease;
  late final _context = widget.contextData;
  late final _server = widget.server, _jwt = widget.jwt;
  late final _original = widget.original;
  bool get _valid =>
      mounted &&
      _lease.isValid &&
      identical(_lease, widget.lease) &&
      identical(_context, widget.contextData) &&
      identical(_original, widget.original) &&
      _server == widget.server &&
      _jwt == widget.jwt &&
      widget.isCurrent();
  @override
  void initState() {
    super.initState();
    _lease.addListener(_changed);
    _date.text = _original == null
        ? balanceToday()
        : balanceDay(_original.date);
    _amount.text = _original?.value == null
        ? ''
        : formatActivityNumber(_original!.value!);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lease.removeListener(_changed);
    _date.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _review() async {
    if (!_valid || _opening) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final request = BalanceWriteRequest(
        date: _date.text.trim(),
        balance: _amount.text.trim(),
        currency: _context.account.currency,
      );
      request.toJson();
      if (_original != null && request.date != balanceDay(_original.date)) {
        throw const BalanceFailure('The balance date is fixed while editing.');
      }
      final fresh = await widget.service.load(
        server: _server,
        jwt: _jwt,
        accountId: _context.account.id,
        isGhostfolioNg: widget.isGhostfolioNg,
        isCurrent: () => _valid,
        operation: 'save',
      );
      if (!mounted || !_valid) return;
      if (fresh.managedCash || fresh.account.currency != request.currency) {
        throw const BalanceFailure(
          'Account currency or Cash management changed. Reopen Daily Balances.',
        );
      }
      final existing = fresh.onDate(request.date);
      if (_original != null && !sameBalance(existing, _original)) {
        throw const BalanceFailure('This balance changed. Reopen the editor.');
      }
      if (existing != null && existing.value == null) {
        throw const BalanceFailure('The existing balance is unavailable.');
      }
      final result = await Navigator.of(context).push<bool>(
        BalanceReviewRoute(
          builder: (key) => BalanceReviewPage(
            key: key,
            server: _server,
            jwt: _jwt,
            lease: _lease,
            service: widget.service,
            reviewed: fresh,
            date: request.date,
            original: existing,
            request: request,
            isGhostfolioNg: widget.isGhostfolioNg,
            isCurrent: () => _valid,
          ),
        ),
      );
      if (mounted && _valid && result == true) Navigator.of(context).pop(true);
    } catch (e) {
      if (_valid) {
        setState(
          () => _error = e is FormatException
              ? e.message
              : e is BalanceFailure
              ? e.message
              : 'Could not verify the balance. Reload and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !_opening,
    child: Scaffold(
      appBar: AppBar(
        title: Text(_original == null ? 'Create balance' : 'Edit balance'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              _context.account.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('balance-editor-date'),
              controller: _date,
              enabled: _valid && !_opening && _original == null,
              decoration: InputDecoration(
                labelText: 'Date',
                hintText: 'YYYY-MM-DD',
                helperText: _original == null
                    ? 'A daily balance is an absolute value.'
                    : 'The date is fixed while editing.',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('balance-editor-amount'),
              controller: _amount,
              enabled: _valid && !_opening,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(labelText: 'Balance'),
            ),
            const SizedBox(height: 16),
            Text(
              'Currency: ${_context.account.currency}',
              key: const ValueKey('balance-editor-currency'),
            ),
            if (_original?.comment != null)
              Text('Notes will be preserved: ${_original!.comment}'),
            if (!_valid) const Text('Session expired.'),
            if (_opening) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!, key: const ValueKey('balance-editor-error')),
            const SizedBox(height: 24),
            FilledButton(
              key: const ValueKey('balance-editor-review'),
              onPressed: _valid && !_opening ? _review : null,
              child: const Text('Review balance'),
            ),
          ],
        ),
      ),
    ),
  );
}
