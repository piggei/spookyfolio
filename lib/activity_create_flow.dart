import 'display_format.dart';
import 'l10n/generated/app_localizations.dart';

import 'dart:collection';

import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';

import 'activity_create_context.dart';
import 'activity_editor_result.dart';
import 'activity_create_coordinator.dart';
import 'activity_management_service.dart';
import 'activity_backend_capabilities.dart';
import 'activity_create_review_page.dart';
import 'activity_write_models.dart';

/// Owns one validated CREATE draft and its review route.
///
/// Owns the validated draft, its coordinator and explicit write actions.
///
/// CREATE is initiated only by an authenticated user's Save action.
/// Cash confirmation requires a separate explicit user action.
class ActivityCreateFlow extends StatefulWidget {
  ActivityCreateFlow({
    super.key,
    required ActivityWriteRequest request,
    this.accountName,
    this.sessionLease,
    this.serverUrl,
    this.jwt,
    this.capabilities,
    this.service,
    this.coordinator,
  }) : request = request,
       payload = UnmodifiableMapView(
         Map<String, dynamic>.of(request.toCreateJson()),
       );

  final ActivityWriteRequest request;
  final Map<String, dynamic> payload;
  final String? accountName;
  final ActivitySessionLease? sessionLease;
  final String? serverUrl;
  final String? jwt;
  final ActivityBackendCapabilities? capabilities;
  final ActivityManagementService? service;
  final ActivityCreateCoordinator? coordinator;

  ActivityCreateContext createContext({
    required String serverUrl,
    required String jwt,
    required ActivityBackendCapabilities capabilities,
    required ActivityManagementService service,
  }) {
    final lease = sessionLease;

    if (lease == null || !lease.isValid) {
      throw const ActivityCreateSessionExpiredException();
    }

    return ActivityCreateContext(
      request: request,
      serverUrl: serverUrl,
      jwt: jwt,
      capabilities: capabilities,
      isSessionValid: () => lease.isValid,
      service: service,
    );
  }

  @override
  State<ActivityCreateFlow> createState() => ActivityCreateFlowState();
}

class ActivityCreateFlowState extends State<ActivityCreateFlow> {
  int _operationRevision = 0;
  ActivityCreateCoordinator? _ownedCoordinator;
  bool _writeInProgress = false;
  bool _createAttempted = false;
  bool _cashConfirmationAttempted = false;
  ActivityCreateCoordinator? _createCoordinator;

  bool get writeInProgress => _writeInProgress;
  bool get createAttempted => _createAttempted;

  ActivityEditorResult? get navigationResult {
    final lease = widget.sessionLease;
    final coordinator = effectiveCoordinator;

    if (!mounted ||
        lease == null ||
        !lease.isValid ||
        !_createAttempted ||
        !identical(coordinator, _createCoordinator) ||
        coordinator?.status != ActivityCreateStatus.completed) {
      return null;
    }

    return ActivityEditorResult.created;
  }

  bool get canConfirmCash {
    final lease = widget.sessionLease;
    final coordinator = effectiveCoordinator;

    return mounted &&
        lease != null &&
        lease.isValid &&
        !_writeInProgress &&
        _createAttempted &&
        !_cashConfirmationAttempted &&
        identical(coordinator, _createCoordinator) &&
        coordinator != null &&
        coordinator.status == ActivityCreateStatus.cashConfirmationRequired &&
        coordinator.cashChallenge != null;
  }

  ActivityCreateCoordinator? get effectiveCoordinator =>
      widget.coordinator ?? _ownedCoordinator;

  @override
  void initState() {
    super.initState();
    _initializeCoordinator();
  }

  void _initializeCoordinator() {
    _ownedCoordinator = null;

    if (widget.coordinator != null) return;

    final lease = widget.sessionLease;
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;
    final capabilities = widget.capabilities;
    final service = widget.service;

    if (lease == null ||
        !lease.isValid ||
        serverUrl == null ||
        jwt == null ||
        capabilities == null ||
        service == null) {
      return;
    }

    _ownedCoordinator = widget
        .createContext(
          serverUrl: serverUrl,
          jwt: jwt,
          capabilities: capabilities,
          service: service,
        )
        .createCoordinator();
  }

  @override
  void didUpdateWidget(covariant ActivityCreateFlow oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(widget.sessionLease, oldWidget.sessionLease) ||
        !identical(widget.coordinator, oldWidget.coordinator) ||
        !identical(widget.request, oldWidget.request) ||
        widget.serverUrl != oldWidget.serverUrl ||
        widget.jwt != oldWidget.jwt ||
        !identical(widget.capabilities, oldWidget.capabilities) ||
        !identical(widget.service, oldWidget.service)) {
      _operationRevision++;
      _initializeCoordinator();
    }
  }

  @override
  void dispose() {
    _operationRevision++;
    super.dispose();
  }

  /// Starts one CREATE attempt from the idle state.
  ///
  /// The Flow lock also prevents concurrent operations across coordinator
  /// replacements. No automatic retries are performed.
  Future<bool> submitCreate() {
    if (_createAttempted) return Future.value(false);

    return _runCoordinatorOperation(
      requiredStatus: ActivityCreateStatus.idle,
      operation: (coordinator) => coordinator.submit(),
      onAccepted: (coordinator) {
        _createAttempted = true;
        _createCoordinator = coordinator;
      },
    );
  }

  /// Confirms a previously validated Cash challenge.
  ///
  /// This operation must be triggered by a separate explicit user action.
  Future<bool> confirmCash() {
    if (!_createAttempted ||
        _cashConfirmationAttempted ||
        !identical(effectiveCoordinator, _createCoordinator)) {
      return Future.value(false);
    }

    return _runCoordinatorOperation(
      requiredStatus: ActivityCreateStatus.cashConfirmationRequired,
      operation: (coordinator) => coordinator.confirmCash(),
      onAccepted: (_) => _cashConfirmationAttempted = true,
    );
  }

  Future<bool> _runCoordinatorOperation({
    required ActivityCreateStatus requiredStatus,
    required Future<Object?> Function(ActivityCreateCoordinator) operation,
    required void Function(ActivityCreateCoordinator) onAccepted,
  }) async {
    if (!mounted || _writeInProgress) return false;

    final lease = widget.sessionLease;
    final coordinator = effectiveCoordinator;

    if (lease == null ||
        !lease.isValid ||
        coordinator == null ||
        coordinator.status != requiredStatus) {
      return false;
    }

    // Consume the attempt synchronously, before invoking the coordinator.
    // Rebuilds and coordinator replacements must not reopen this draft.
    onAccepted(coordinator);
    _writeInProgress = true;

    try {
      final pending = Future<Object?>.sync(() => operation(coordinator));

      await observeOperation(pending);
      return true;
    } finally {
      _writeInProgress = false;
    }
  }

  /// Observes an already-started operation.
  ///
  /// This method never starts CREATE or Cash confirmation.
  /// Only the future Save action will own those operations.
  Future<void> observeOperation(Future<Object?> operation) async {
    final revision = ++_operationRevision;
    final lease = widget.sessionLease;
    final coordinator = effectiveCoordinator;

    if (!mounted || lease == null || !lease.isValid) {
      // Still consume the Future to avoid unhandled async errors.
      try {
        await operation;
      } catch (_) {}
      return;
    }

    setState(() {});

    try {
      await operation;
    } catch (_) {
      // Coordinator owns operation error classification.
    }

    if (!mounted ||
        revision != _operationRevision ||
        !identical(lease, widget.sessionLease) ||
        !identical(coordinator, effectiveCoordinator) ||
        !lease.isValid) {
      return;
    }

    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lease = widget.sessionLease;
    final sessionExpired = lease != null && !lease.isValid;
    final coordinator = effectiveCoordinator;
    final status = sessionExpired ? null : coordinator?.status;

    final canSave =
        !sessionExpired &&
        lease != null &&
        lease.isValid &&
        widget.coordinator == null &&
        identical(coordinator, _ownedCoordinator) &&
        widget.serverUrl != null &&
        widget.serverUrl!.isNotEmpty &&
        widget.jwt != null &&
        widget.jwt!.isNotEmpty &&
        widget.capabilities != null &&
        widget.service != null &&
        coordinator != null &&
        status == ActivityCreateStatus.idle &&
        !_createAttempted &&
        !_writeInProgress;

    final completed = navigationResult == ActivityEditorResult.created;

    final canReturnToEditor =
        !_writeInProgress && !_createAttempted && !sessionExpired;

    return PopScope<ActivityEditorResult>(
      canPop: !_writeInProgress,
      child: ActivityCreateReviewPage(
        payload: widget.payload,
        accountName: widget.accountName,
        cashUpdateDescription: widget.request.cashUpdateDescription,
        cashDescription: widget.request.cashDescription,
        showBackToEditor: canReturnToEditor,
        statusContent: canSave
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (sessionExpired)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        l10n.commonSessionExpiredReturn,
                        key: const ValueKey('activity-create-session-expired'),
                      ),
                    ),
                  if (status != null)
                    _ActivityCreateStatusPanel(
                      status: status,
                      canSave: canSave,
                      challenge: effectiveCoordinator?.cashChallenge,
                    ),
                ],
              ),
        bottomActions: (completed || canSave || canConfirmCash)
            ? Padding(
                padding: EdgeInsets.zero,
                child: SizedBox(
                  width: double.infinity,
                  child: completed
                      ? FilledButton(
                          key: const ValueKey('activity-create-done'),
                          onPressed: () =>
                              Navigator.of(context)
                                  .pop(ActivityEditorResult.created),
                          child: Text(l10n.commonDone),
                        )
                      : canSave
                      ? FilledButton(
                          key: const ValueKey('activity-create-save'),
                          onPressed: submitCreate,
                          child: Text(l10n.activitySave),
                        )
                      : FilledButton(
                          key: const ValueKey('activity-create-confirm-cash'),
                          onPressed: confirmCash,
                          child: Text(l10n.activityConfirmNegativeCash),
                        ),
                ),
              )
            : null,
      ),
    );
  }
}

class _ActivityCreateStatusPanel extends StatelessWidget {
  const _ActivityCreateStatusPanel({
    required this.status,
    required this.canSave,
    this.challenge,
  });

  final ActivityCreateStatus status;
  final bool canSave;
  final Map<String, dynamic>? challenge;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final message = switch (status) {
      ActivityCreateStatus.idle =>
        canSave ? l10n.activityValidatedSave : l10n.activitySavingDisabled,
      ActivityCreateStatus.submitting => l10n.activitySaving,
      ActivityCreateStatus.completed => l10n.activityCreatedSuccess,
      ActivityCreateStatus.failed => l10n.activityCreateFailed,
      ActivityCreateStatus.cashConfirmationRequired =>
        l10n.activityCashConfirmationRequired,
      ActivityCreateStatus.outcomeUnknown => l10n.activityOutcomeUnknown,
    };

    return Material(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (status == ActivityCreateStatus.submitting)
              const LinearProgressIndicator(),
            Text(message, key: const ValueKey('activity-create-status')),
            if (status == ActivityCreateStatus.cashConfirmationRequired &&
                challenge != null) ...[
              const SizedBox(height: 8),
              Text(
                l10n.portfolioAccountLabel(challenge!['accountId'].toString()),
              ),
              Text(
                l10n.activityCashRevision(challenge!['revision'].toString()),
              ),
              Text(
                l10n.activityNegativeBalanceDate(
                  DisplayFormat.of(context)
                      .date(challenge!['negativeBalanceDate']),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
