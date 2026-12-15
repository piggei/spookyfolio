import 'l10n/generated/app_localizations.dart';
import 'account_balance_l10n.dart';
import 'account_balance_failure.dart';
import 'display_format.dart';
import 'account_balance_color.dart';

import 'package:material_ui/material_ui.dart';

import 'account_management_service.dart';
import 'account_write_client.dart';
import 'account_write_models.dart';
import 'activity_session_lease.dart';
import 'portfolio_client.dart';
import 'cash_service.dart';
import 'cash_client.dart';
import 'cash_models.dart';

class _AccountCashPreferenceUnavailable extends CashFailure {
  const _AccountCashPreferenceUnavailable()
    : super(
        'This server does not expose the requested portfolio Cash preference. Account saved; configuration requires a compatible NG version.',
        kind: CashFailureKind.invalidContext,
      );
}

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
  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  late final String _server;
  late final String _jwt;
  late final ActivitySessionLease _lease;
  late final EditableAccount? _original;
  late final AccountWriteRequest? _request;
  late final String _operation;
  String _status = 'ready';
  Object? _error;
  String? _savedId;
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
          _error = error;
        });
      }
    } on AccountWriteOutcomeUnknownException catch (error) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'unknown';
          _error = error;
        });
      }
    } on AccountWriteException catch (error) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'failed';
          _error = error;
        });
      }
    } on CashFailure catch (error) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'partial';
          _error = error is _AccountCashPreferenceUnavailable
              ? AccountBalanceIssue.accountCashPreferenceUnsupported
              : error;
        });
      }
    } on CashUnsupported {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'partial';
          _error = AccountBalanceIssue.accountCashUnsupported;
        });
      }
    } on PortfolioApiException {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'failed';
          _error = AccountBalanceIssue.accountWriteVerifyFailed;
        });
      }
    } on FormatException {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'failed';
          _error = AccountBalanceIssue.accountWriteVerifyFailed;
        });
      }
    } catch (_) {
      if (_valid && revision == _revision) {
        setState(() {
          _status = 'unknown';
          _error = AccountBalanceIssue.accountWriteUncertain;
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
      throw const _AccountCashPreferenceUnavailable();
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
          () => _error = e is _AccountCashPreferenceUnavailable
              ? AccountBalanceIssue.accountCashPreferenceUnsupported
              : e is CashFailure
              ? e
              : AccountBalanceIssue.accountCashIncomplete,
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
    final reviewedPlatformId = request != null
        ? request.platformId
        : original?.platformId;
    final reviewedPlatformName =
        widget.platformName ??
        (reviewedPlatformId == null
            ? _l10n.commonNone
            : reviewedPlatformId == original?.platformId
            ? original?.platformName ?? _l10n.accountExistingPlatform
            : _l10n.accountExistingPlatform);
    final title = _delete
        ? _l10n.accountDelete
        : _operation == 'update'
        ? _l10n.accountReviewChanges
        : _l10n.accountReview;
    final message = !valid || _status == 'expired'
        ? _l10n.commonSessionExpiredReturn
        : _blocked
        ? original!.activitiesCount == null
              ? _l10n.accountActivitiesUnverified
              : _l10n.accountActivitiesBlockDeletion(original.activitiesCount!)
        : _status == 'partial'
        ? _l10n.accountCashPartial(
            _savedId!,
            _error == null
                ? _l10n.accountCashResumeNotice
                : localizedAccountBalanceFailure(_l10n, _error),
          )
        : _status == 'saving'
        ? _l10n.accountSaving
        : _status == 'completed'
        ? (_delete ? _l10n.accountDeleted : _l10n.accountSaved)
        : _error != null
        ? localizedAccountBalanceFailure(_l10n, _error)
        : (_delete ? _l10n.accountDeleteNotice : _l10n.accountValidated);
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
                  _row(
                    _l10n.commonCurrency,
                    request?.currency ?? original!.currency,
                  ),
                  _row(_l10n.commonPlatform, reviewedPlatformName),
                  _row(
                    _l10n.commonNotes,
                    (request != null ? request.comment : original?.comment) ??
                        _l10n.commonNone,
                  ),
                  _row(
                    _l10n.accountCashBalance,
                    request != null
                        ? request.balance == null
                              ? (_operation == 'update'
                                    ? _l10n.accountUnchanged
                                    : _l10n.accountNotSet)
                              : DisplayFormat.of(context).money(
                                  request.balance,
                                  request.currency,
                                  detailed: true,
                                )
                        : original!.balance == null
                        ? _l10n.commonNotAvailable
                        : DisplayFormat.of(context).money(
                            original.balance,
                            original.currency,
                            detailed: true,
                          ),
                    color: accountBalanceColor(
                      context,
                      request != null ? request.balance : original?.balance,
                    ),
                  ),
                  if (request?.balance != null)
                    Text(_l10n.accountBalanceTodayNotice),
                  if (_operation == 'update' &&
                      request!.currency != original!.currency)
                    Text(_l10n.accountCurrencyChangeNotice),
                  if (cashSetup != null) ...[
                    _row(
                      _l10n.accountEnableCash,
                      cashSetup.enabled ? _l10n.commonYes : _l10n.commonNo,
                    ),
                    if (cashSetup.enabled) ...[
                      _row(
                        _l10n.accountAutomaticCash,
                        cashSetup.defaultUpdateCash
                            ? _l10n.commonYes
                            : _l10n.commonNo,
                      ),
                      _row(
                        _l10n.accountIncludeCash,
                        cashSetup.includeCashInPortfolio
                            ? _l10n.commonYes
                            : _l10n.commonNo,
                      ),
                    ],
                  ],
                  if (_delete && _original!.managedCash)
                    Text(_l10n.accountCashDeleteNotice),
                  if (_delete)
                    _row(
                      _l10n.financialTransactions,
                      original!.activitiesCount?.toString() ??
                          _l10n.commonNotAvailable,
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
            child: Text(
              _delete ? _l10n.accountBackToAccount : _l10n.commonBackToEditor,
            ),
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
        child: Text(_delete ? _l10n.accountDelete : _l10n.accountSave),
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
        child: Text(_l10n.commonDone),
      );
    } else if (valid && (_status == 'unknown' || _status == 'partial')) {
      action = FilledButton(
        key: const ValueKey('account-write-reconcile'),
        onPressed: () => Navigator.of(context).pop(
          AccountMutationResult(_savedId ?? original?.id ?? '', 'reconcile'),
        ),
        child: Text(_l10n.accountReturnToAccounts),
      );
    } else {
      action = null;
    }
    final compactReady =
        valid &&
        !_delete &&
        !_blocked &&
        !_attempted &&
        !_busy &&
        _status == 'ready' &&
        _error == null;

    final status = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_busy) const LinearProgressIndicator(),
        Text(message, key: const ValueKey('account-write-status')),
        if (valid && _status == 'partial' && !_busy)
          OutlinedButton(
            key: const ValueKey('account-cash-resume'),
            onPressed: _resumeCash,
            child: Text(_l10n.accountResumeCash),
          ),
      ],
    );
    return PopScope<AccountMutationResult>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ?summary,
              const SizedBox(height: 12),
              if (!compactReady) ...[status, const SizedBox(height: 12)],
              if (back != null) ...[back, const SizedBox(height: 8)],
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}
