import 'package:material_ui/material_ui.dart';

import 'activity_backend_capabilities.dart';
import 'activity_create_review_page.dart';
import 'activity_management_service.dart';
import 'activity_session_lease.dart';
import 'activity_write_client.dart';
import 'activity_write_models.dart';

enum ActivityUpdateStatus {
  ready,
  saving,
  completed,
  failed,
  cashConfirmationRequired,
  outcomeUnknown,
  sessionExpired,
}

class ActivityUpdateFlow extends StatefulWidget {
  const ActivityUpdateFlow({
    super.key,
    required this.activityId,
    required this.request,
    required this.serverUrl,
    required this.jwt,
    required this.sessionLease,
    required this.service,
    this.accountName,
    this.sourceAccountId,
    this.clearAccount = false,
    this.capabilities = ActivityBackendCapabilities.standard,
  });

  final String activityId;
  final ActivityWriteRequest request;
  final String serverUrl;
  final String jwt;
  final ActivitySessionLease sessionLease;
  final ActivityManagementService service;
  final String? accountName;
  final String? sourceAccountId;
  final bool clearAccount;
  final ActivityBackendCapabilities capabilities;

  @override
  State<ActivityUpdateFlow> createState() => ActivityUpdateFlowState();
}

class ActivityUpdateFlowState extends State<ActivityUpdateFlow> {
  ActivityUpdateStatus _status = ActivityUpdateStatus.ready;
  CashWriteConfirmation? _challenge;
  String? _error;
  bool _attempted = false;
  bool _confirmationAttempted = false;
  bool _busy = false;
  int _revision = 0;

  ActivityUpdateStatus get status => _status;

  @override
  void initState() {
    super.initState();
    widget.sessionLease.addListener(_onSessionChanged);
  }

  void _onSessionChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant ActivityUpdateFlow oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.sessionLease, widget.sessionLease)) {
      oldWidget.sessionLease.removeListener(_onSessionChanged);
      widget.sessionLease.addListener(_onSessionChanged);
      _revision++;
      _status = ActivityUpdateStatus.ready;
      _challenge = null;
      _error = null;
      _attempted = false;
      _confirmationAttempted = false;
      _busy = false;
    }
  }

  @override
  void dispose() {
    _revision++;
    widget.sessionLease.removeListener(_onSessionChanged);
    super.dispose();
  }

  bool get _sessionValid => widget.sessionLease.isValid;

  Future<void> save() async {
    if (!mounted || !_sessionValid || _attempted || _busy) return;

    _attempted = true;
    await _submit();
  }

  Future<void> confirmCash() async {
    if (!mounted ||
        !_sessionValid ||
        _busy ||
        _status != ActivityUpdateStatus.cashConfirmationRequired ||
        _challenge == null ||
        _confirmationAttempted) {
      return;
    }

    _confirmationAttempted = true;
    await _submit(confirmation: _challenge);
  }

  Future<void> _submit({CashWriteConfirmation? confirmation}) async {
    if (!mounted || !_sessionValid || _busy) return;

    final revision = ++_revision;
    final lease = widget.sessionLease;
    _busy = true;

    setState(() {
      _status = ActivityUpdateStatus.saving;
      _error = null;
    });

    try {
      final result = await widget.service.update(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        activityId: widget.activityId,
        request: widget.request,
        clearAccount: widget.clearAccount,
        confirmation: confirmation,
        isSessionValid: () => _current(revision, lease),
      );

      if (!_current(revision, lease)) return;

      if (result['id'] != widget.activityId) {
        setState(() {
          _status = ActivityUpdateStatus.outcomeUnknown;
          _error = 'The server returned an unexpected activity identity.';
        });
        return;
      }

      setState(() => _status = ActivityUpdateStatus.completed);
    } on ActivityWriteOutcomeUnknownException catch (error) {
      if (_current(revision, lease)) {
        setState(() {
          _status = ActivityUpdateStatus.outcomeUnknown;
          _error = error.message;
        });
      }
    } on ActivityWriteException catch (error) {
      if (!_current(revision, lease)) return;

      if (widget.capabilities == ActivityBackendCapabilities.ghostfolioNg &&
          error.requiresCashConfirmation) {
        try {
          final challenge = CashWriteConfirmation.fromChallenge(error.details!);
          final knownAccounts = {
            widget.sourceAccountId,
            widget.request.accountId,
          }..remove(null);
          final previousRevisions =
              confirmation?.toJson()['cashRevisions'] as Map?;
          final additional =
              confirmation != null &&
              widget.sourceAccountId != null &&
              widget.request.accountId != null &&
              knownAccounts.contains(challenge.accountId) &&
              !previousRevisions!.containsKey(challenge.accountId);
          if (confirmation == null || additional) {
            setState(() {
              _challenge = confirmation == null
                  ? challenge
                  : challenge.withPrevious(confirmation);
              if (additional) _confirmationAttempted = false;
              _status = ActivityUpdateStatus.cashConfirmationRequired;
            });
            return;
          }
        } on FormatException {
          // Invalid challenges cannot authorize another PUT.
        }
      }

      setState(() {
        _status = ActivityUpdateStatus.failed;
        _error = error.message;
      });
    } catch (error) {
      if (_current(revision, lease)) {
        setState(() {
          _status = ActivityUpdateStatus.failed;
          _error = 'Activity could not be updated.';
        });
      }
    } finally {
      if (mounted &&
          revision == _revision &&
          identical(lease, widget.sessionLease)) {
        _busy = false;
        setState(() {
          if (!lease.isValid && _status != ActivityUpdateStatus.completed) {
            _status = ActivityUpdateStatus.sessionExpired;
          }
        });
      }
    }
  }

  bool _current(int revision, ActivitySessionLease lease) =>
      mounted &&
      revision == _revision &&
      lease.isValid &&
      identical(lease, widget.sessionLease);

  @override
  Widget build(BuildContext context) {
    final status = !_sessionValid && _status != ActivityUpdateStatus.completed
        ? ActivityUpdateStatus.sessionExpired
        : _status;

    final message = switch (status) {
      ActivityUpdateStatus.ready => 'Activity validated. Ready to update.',
      ActivityUpdateStatus.saving => 'Saving changes. Please wait.',
      ActivityUpdateStatus.completed => 'Activity updated successfully.',
      ActivityUpdateStatus.failed => _error ?? 'Activity update failed.',
      ActivityUpdateStatus.cashConfirmationRequired =>
        'This change requires confirmation of a negative Cash balance.',
      ActivityUpdateStatus.outcomeUnknown =>
        _error ?? 'The result is uncertain. Check the activity list.',
      ActivityUpdateStatus.sessionExpired =>
        'Session expired. Return to the connection screen.',
    };

    final canSave = status == ActivityUpdateStatus.ready && !_busy;
    final canConfirm =
        status == ActivityUpdateStatus.cashConfirmationRequired &&
        !_confirmationAttempted &&
        !_busy;

    return PopScope<String>(
      canPop: !_busy,
      child: ActivityCreateReviewPage(
        title: 'Review changes',
        payload: widget.request.toUpdateJson(
          widget.activityId,
          clearAccount: widget.clearAccount,
        ),
        accountName: widget.accountName,
        cashUpdateDescription: widget.request.cashUpdateDescription,
        showBackToEditor: canSave,
        statusContent: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (status == ActivityUpdateStatus.saving)
                const LinearProgressIndicator(),
              Text(message, key: const ValueKey('activity-update-status')),
              if (status == ActivityUpdateStatus.cashConfirmationRequired) ...[
                Text(
                  'Account: ${_challenge!.accountId} · Revision: ${_challenge!.revision}',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Confirm only if you accept the resulting negative Cash balance.',
                ),
              ],
            ],
          ),
        ),
        bottomActions:
            canSave || canConfirm || status == ActivityUpdateStatus.completed
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: status == ActivityUpdateStatus.completed
                      ? FilledButton(
                          key: const ValueKey('activity-update-done'),
                          onPressed: () => Navigator.of(context).pop('updated'),
                          child: const Text('Done'),
                        )
                      : canConfirm
                      ? FilledButton(
                          key: const ValueKey('activity-update-confirm-cash'),
                          onPressed: confirmCash,
                          child: const Text('Confirm negative Cash balance'),
                        )
                      : FilledButton(
                          key: const ValueKey('activity-update-save'),
                          onPressed: save,
                          child: const Text('Save changes'),
                        ),
                ),
              )
            : null,
      ),
    );
  }
}
