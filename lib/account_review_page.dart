import 'account_balance_color.dart';

import 'package:material_ui/material_ui.dart';

import 'account_management_service.dart';
import 'account_write_client.dart';
import 'account_write_models.dart';
import 'activity_session_lease.dart';
import 'activity_write_models.dart';
import 'portfolio_client.dart';
import 'cash_service.dart';
import 'cash_client.dart';
import 'cash_models.dart';

/// Preserve confirmed outcomes for AppBar/system Back, as for activity CREATE.
class AccountReviewRoute extends MaterialPageRoute<AccountMutationResult> {
  AccountReviewRoute({required super.builder, required this.result});
  final AccountMutationResult? Function() result;
  @override
  AccountMutationResult? get currentResult => result();
}

class AccountReviewPage extends StatefulWidget {
  const AccountReviewPage({
    super.key,
    required this.operation,
    required this.serverUrl,
    required this.jwt,
    required this.sessionLease,
    required this.service,
    this.request,
    this.original,
    this.platformName,
    this.isContextValid,
    this.cashService,
  }) : assert(
         operation == 'create' ||
             operation == 'update' ||
             operation == 'delete',
       ),
       assert(operation == 'delete' ? original != null : request != null);
  final CashService? cashService;
  final String operation, serverUrl, jwt;
  final ActivitySessionLease sessionLease;
  final AccountManagementService service;
  final AccountWriteRequest? request;
  final EditableAccount? original;
  final String? platformName;
  final bool Function()? isContextValid;
  @override
  State<AccountReviewPage> createState() => AccountReviewPageState();
}

class AccountReviewPageState extends State<AccountReviewPage> {
  late final String _server;
  late final String _jwt;
  late final ActivitySessionLease _lease;
  late final EditableAccount? _original;
  late final AccountWriteRequest? _request;
  late final String _operation;
  String _status = 'ready';
  String? _error, _savedId;
  bool _busy = false, _attempted = false;
  int _revision = 0;
  bool get _valid =>
      mounted &&
      _lease.isValid &&
      identical(_lease, widget.sessionLease) &&
      _server == widget.serverUrl &&
      _jwt == widget.jwt &&
      identical(_original, widget.original) &&
      identical(_request, widget.request) &&
      _operation == widget.operation &&
      (widget.isContextValid?.call() ?? true);
  AccountMutationResult? get navigationResult {
    if (!_valid) return null;
    if (_status == 'completed') {
      return AccountMutationResult(
        _savedId!,
        _operation,
        name: _request?.name ?? _original?.name,
      );
    }
    if (_status == 'unknown' || _status == 'partial') {
      return AccountMutationResult(
        _savedId ?? _original?.id ?? '',
        'reconcile',
      );
    }
    return null;
  }

  bool get _delete => _operation == 'delete';
  bool get _blocked => _delete && _original?.activitiesCount != 0;

  @override
  void initState() {
    super.initState();
    // Initialize the context eagerly, before a parent can replace the widget.
    _server = widget.serverUrl;
    _jwt = widget.jwt;
    _lease = widget.sessionLease;
    _original = widget.original;
    _request = widget.request;
    _operation = widget.operation;
    _lease.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _revision++;
    _lease.removeListener(_sessionChanged);
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_valid || _busy || _attempted || _blocked) return;
    final revision = ++_revision;
    _attempted = true;
    setState(() {
      _busy = true;
      _status = 'saving';
      _error = null;
    });
    try {
      final String id;
      switch (_operation) {
        case 'create':
          id = await widget.service.create(
            serverUrl: _server,
            jwt: _jwt,
            request: _request!,
            isSessionValid: () => _valid && revision == _revision,
          );
        case 'update':
          id = await widget.service.update(
            serverUrl: _server,
            jwt: _jwt,
            original: _original!,
            request: _request!,
            isSessionValid: () => _valid && revision == _revision,
          );
        default:
          id = await widget.service.delete(
            serverUrl: _server,
            jwt: _jwt,
            original: _original!,
            isSessionValid: () => _valid && revision == _revision,
          );
      }
      if (_valid && revision == _revision) {
        setState(() {
          _savedId = id;
        });
        await _configureCash();
        if (_valid) {
          setState(() {
            _status = 'completed';
          });
        }
      }
    } on AccountSessionExpiredException {
      if (mounted && revision == _revision) setState(() => _status = 'expired');
    } on AccountHasActivitiesException catch (error) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'failed';
          _error = error.toString();
        });
      }
    } on AccountWriteOutcomeUnknownException catch (error) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'unknown';
          _error = error.message;
        });
      }
    } on AccountWriteException catch (error) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'failed';
          _error = error.message;
        });
      }
    } on CashFailure catch (error) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'partial';
          _error = error.message;
        });
      }
    } on CashUnsupported {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'partial';
          _error = 'This server does not support NG Cash. The account was saved as legacy.';
        });
      }
    } on PortfolioApiException {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'failed';
          _error = 'Could not verify the current account. Refresh accounts before trying again.';
        });
      }
    } on FormatException {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'failed';
          _error = 'The account data could not be verified. Refresh accounts before trying again.';
        });
      }
    } catch (_) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'unknown';
          _error =
              'The result is uncertain. Refresh accounts before trying again.';
        });
      }
    } finally {
      if (mounted && revision == _revision) {
        setState(() {
          _busy = false;
          if (_valid && _savedId != null && _status != 'completed') {
            _status = 'partial';
          }
        });
      }
    }
  }

  Future<void> _configureCash({bool recovering = false}) async {
    final setup = _request?.cashSetup;
    if (setup == null ||
        !setup.enabled ||
        !setup.needsConfiguration ||
        _delete) {
      return;
    }
    final api = widget.cashService ?? CashService();
    final current = await api.load(_server, _jwt, _savedId!);
    if (!_valid) return;
    // Recovery may only resume configuration of the already-created identity.
    // There is never a second POST account or an automatic rollback.
    if (recovering) {
      final a = await api.reader.getAccountById(
        serverUrl: _server,
        jwt: _jwt,
        accountId: _savedId!,
      );
      if (!_valid) return;
      if (a.cashManagement != null &&
          current.defaultUpdateCash == setup.defaultUpdateCash &&
          current.includeCashInPortfolio == setup.includeCashInPortfolio) {
        return;
      }
    }
    if (!current.supportsPortfolioPreference) {
      throw const CashFailure(
        'This server does not expose the requested portfolio Cash preference. Account saved; configuration requires a compatible NG version.',
      );
    }
    final revision = recovering
        ? current.revision
        : setup.revision ?? current.revision;
    await api.execute(
      _server,
      _jwt,
      CashCommand(
        method: 'PUT',
        path: '/api/v1/account/$_savedId/cash/preferences',
        payload: {
          'expectedRevision': revision,
          'defaultUpdateCash': setup.defaultUpdateCash,
          if (current.supportsPortfolioPreference)
            'includeCashInPortfolio': setup.includeCashInPortfolio,
        },
        label: 'Configure Cash',
        accounts: {_savedId!: revision},
        currencies: {_savedId!: current.currency},
      ),
      () => _valid,
    );
  }

  Future<void> _resumeCash() async {
    if (!_valid || _busy || _savedId == null || _status != 'partial') return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _configureCash(recovering: true);
      if (_valid) setState(() => _status = 'completed');
    } catch (e) {
      if (_valid) {
        setState(
          () => _error = e is CashFailure ? e.message : 'Cash configuration is still incomplete. Reload the account before trying again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(String label, String value, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final valid = _valid;
    final request = _request;
    final original = _original;
    final cashSetup = request?.cashSetup;
    final title = _delete
        ? 'Delete account'
        : _operation == 'update'
        ? 'Review account changes'
        : 'Review account';
    final message = !valid || _status == 'expired'
        ? 'Session expired. Return to the connection screen.'
        : _blocked
        ? original!.activitiesCount == null
              ? 'Could not verify linked activities. This account cannot be deleted.'
              : 'This account contains ${original.activitiesCount} activities and cannot be deleted.'
        : _status == 'partial'
        ? 'Account saved ($_savedId). Cash configuration is incomplete. ${_error ?? 'Return to accounts or resume only the Cash configuration.'}'
        : _status == 'saving'
        ? 'Saving. Please wait.'
        : _status == 'completed'
        ? (_delete
              ? 'Account deleted successfully.'
              : 'Account saved successfully.')
        : _error ??
              (_delete
                  ? 'This account and its balance history will be permanently deleted.'
                  : 'Account validated. Ready to save.');
    final summary = valid
        ? Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    request?.name ?? original!.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  _row('Currency', request?.currency ?? original!.currency),
                  _row(
                    'Platform',
                    widget.platformName ?? original?.platformName ?? 'None',
                  ),
                  _row(
                    'Notes',
                    (request != null ? request.comment : original?.comment) ??
                        'None',
                  ),
                  _row(
                    'Cash balance',
                    request != null
                        ? request.balance == null
                              ? (_operation == 'update'
                                    ? 'Unchanged'
                                    : 'Not set')
                              : '${request.balance} ${request.currency}'
                        : original!.balance == null
                        ? 'Not available'
                        : '${formatActivityNumber(original.balance!)} ${original.currency}',
                    color: accountBalanceColor(
                      context,
                      request != null ? request.balance : original?.balance,
                    ),
                  ),
                  if (request?.balance != null)
                    const Text('The cash balance will be recorded for today.'),
                  if (_operation == 'update' &&
                      request!.currency != original!.currency)
                    const Text(
                      'Changing currency does not convert existing balances or activities.',
                    ),
                  if (cashSetup != null) ...[
                    _row(
                      'Enable Cash Management',
                      cashSetup.enabled ? 'Yes' : 'No',
                    ),
                    if (cashSetup.enabled) ...[
                      _row(
                        'Always update cash balance',
                        cashSetup.defaultUpdateCash ? 'Yes' : 'No',
                      ),
                      _row(
                        'Include cash in portfolio',
                        cashSetup.includeCashInPortfolio ? 'Yes' : 'No',
                      ),
                    ],
                  ],
                  if (_delete && _original!.managedCash)
                    const Text(
                      'The Cash journal and reconciliations will also be removed if the server permits deletion. Linked transfers may prevent it.',
                    ),
                  if (_delete)
                    _row(
                      'Activities',
                      original!.activitiesCount?.toString() ?? 'Not available',
                    ),
                ],
              ),
            ),
          )
        : null;

    final back = !_busy && _status != 'completed' && _status != 'unknown'
        ? OutlinedButton(
            key: const ValueKey('account-review-back'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_delete ? 'Back to account' : 'Back to editor'),
          )
        : null;
    final Widget? action;
    if (valid && !_attempted && !_blocked) {
      action = FilledButton(
        key: const ValueKey('account-write-confirm'),
        onPressed: _busy ? null : _submit,
        style: _delete
            ? FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              )
            : null,
        child: Text(_delete ? 'Delete account' : 'Save account'),
      );
    } else if (valid && _status == 'completed') {
      action = FilledButton(
        key: const ValueKey('account-write-done'),
        onPressed: () => Navigator.of(context).pop(
          AccountMutationResult(
            _savedId!,
            _operation,
            name: request?.name ?? original?.name,
          ),
        ),
        child: const Text('Done'),
      );
    } else if (valid && (_status == 'unknown' || _status == 'partial')) {
      action = FilledButton(
        key: const ValueKey('account-write-reconcile'),
        onPressed: () => Navigator.of(context).pop(
          AccountMutationResult(_savedId ?? original?.id ?? '', 'reconcile'),
        ),
        child: const Text('Return to accounts'),
      );
    } else {
      action = null;
    }
    final status = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_busy) const LinearProgressIndicator(),
        Text(message, key: const ValueKey('account-write-status')),
        if (valid && _status == 'partial' && !_busy)
          OutlinedButton(
            key: const ValueKey('account-cash-resume'),
            onPressed: _resumeCash,
            child: const Text('Resume Cash configuration'),
          ),
      ],
    );
    return PopScope<AccountMutationResult>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: _delete
              ? ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    ?summary,
                    const SizedBox(height: 20),
                    status,
                    const SizedBox(height: 24),
                    if (back != null) ...[back, const SizedBox(height: 8)],
                    ?action,
                  ],
                )
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        children: [
                          ?summary,
                          if (back != null) ...[
                            const SizedBox(height: 20),
                            back,
                          ],
                        ],
                      ),
                    ),
                    Padding(padding: const EdgeInsets.all(16), child: status),
                  ],
                ),
        ),
        bottomNavigationBar: !_delete && action != null
            ? SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(width: double.infinity, child: action),
                ),
              )
            : null,
      ),
    );
  }
}
