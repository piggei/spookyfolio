import 'display_format.dart';
import 'activity_financial_summary.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_backend_capabilities.dart';
import 'activity_models.dart';
import 'activity_management_service.dart';
import 'activity_session_lease.dart';
import 'activity_write_client.dart';
import 'activity_write_models.dart';

enum ActivityDeleteStatus {
  ready,
  deleting,
  completed,
  failed,
  cashConfirmationRequired,
  outcomeUnknown,
  sessionExpired,
}

class ActivityDeleteFlow extends StatefulWidget {
  const ActivityDeleteFlow({
    super.key,
    required this.activityId,
    required this.serverUrl,
    required this.jwt,
    required this.sessionLease,
    required this.service,
    this.activityLabel,
    this.activity,
    this.capabilities = ActivityBackendCapabilities.standard,
  });

  final String activityId;
  final String serverUrl;
  final String jwt;
  final ActivitySessionLease sessionLease;
  final ActivityManagementService service;
  final String? activityLabel;
  final PortfolioActivity? activity;
  final ActivityBackendCapabilities capabilities;

  @override
  State<ActivityDeleteFlow> createState() => ActivityDeleteFlowState();
}

class ActivityDeleteFlowState extends State<ActivityDeleteFlow> {
  ActivityDeleteStatus _status = ActivityDeleteStatus.ready;
  CashWriteConfirmation? _challenge;
  String? _error;
  bool _attempted = false;
  bool _confirmationAttempted = false;
  bool _busy = false;
  int _revision = 0;

  ActivityDeleteStatus get status => _status;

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
  void didUpdateWidget(covariant ActivityDeleteFlow oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.sessionLease, widget.sessionLease)) {
      oldWidget.sessionLease.removeListener(_onSessionChanged);
      widget.sessionLease.addListener(_onSessionChanged);

      _revision++;
      _status = ActivityDeleteStatus.ready;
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

  bool _current(int revision, ActivitySessionLease lease) =>
      mounted &&
      revision == _revision &&
      lease.isValid &&
      identical(lease, widget.sessionLease);

  Future<void> delete() async {
    if (!mounted || !_sessionValid || _attempted || _busy) return;

    _attempted = true;
    await _submit();
  }

  Future<void> confirmCash() async {
    if (!mounted ||
        !_sessionValid ||
        _busy ||
        _status != ActivityDeleteStatus.cashConfirmationRequired ||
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
      _status = ActivityDeleteStatus.deleting;
      _error = null;
    });

    try {
      final result = await widget.service.delete(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        activityId: widget.activityId,
        confirmation: confirmation,
        isSessionValid: () => _current(revision, lease),
      );

      if (!_current(revision, lease)) return;

      if (result['id'] != widget.activityId) {
        setState(() {
          _status = ActivityDeleteStatus.outcomeUnknown;
          _error = 'The server returned an unexpected activity identity.';
        });
        return;
      }

      setState(() => _status = ActivityDeleteStatus.completed);
    } on ActivityWriteOutcomeUnknownException catch (error) {
      if (_current(revision, lease)) {
        setState(() {
          _status = ActivityDeleteStatus.outcomeUnknown;
          _error = error.message;
        });
      }
    } on ActivityWriteException catch (error) {
      if (!_current(revision, lease)) return;

      if (confirmation == null &&
          widget.capabilities == ActivityBackendCapabilities.ghostfolioNg &&
          error.requiresCashConfirmation) {
        try {
          final challenge = CashWriteConfirmation.fromChallenge(error.details!);

          setState(() {
            _challenge = challenge;
            _status = ActivityDeleteStatus.cashConfirmationRequired;
          });
          return;
        } on FormatException {
          // Invalid challenges must never authorize another DELETE.
        }
      }

      setState(() {
        _status = ActivityDeleteStatus.failed;
        _error = error.message;
      });
    } catch (_) {
      if (_current(revision, lease)) {
        setState(() {
          _status = ActivityDeleteStatus.failed;
          _error = 'Activity could not be deleted.';
        });
      }
    } finally {
      if (mounted &&
          revision == _revision &&
          identical(lease, widget.sessionLease)) {
        _busy = false;
        setState(() {
          if (!lease.isValid && _status != ActivityDeleteStatus.completed) {
            _status = ActivityDeleteStatus.sessionExpired;
          }
        });
      }
    }
  }

  String _number(BuildContext context, double value) =>
      DisplayFormat.of(context).quantity(value);

  String _money(BuildContext context, double value, String? currency) =>
      DisplayFormat.of(context).money(value, currency, detailed: true);

  Widget _previewRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  Widget _activityPreview(BuildContext context) {
    final activity = widget.activity;
    if (activity == null) {
      return widget.activityLabel == null
          ? const SizedBox.shrink()
          : Text(
              widget.activityLabel!,
              style: Theme.of(context).textTheme.titleLarge,
            );
    }

    final currency = activity.currency ?? activity.assetCurrency;
    final financial = ActivityFinancialSummary.fromActivity(activity);
    final date = activity.date;
    final dateText = DisplayFormat.of(context).date(date);

    return Card(
      key: const ValueKey('activity-delete-preview'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              activity.name ?? activity.symbol ?? activity.type,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            _previewRow('Type', activity.type),
            _previewRow('Date', dateText),
            _previewRow('Symbol', activity.symbol ?? 'Not specified'),
            _previewRow('Currency', currency ?? 'Not specified'),
            if (activity.quantity != null)
              _previewRow('Quantity', _number(context, activity.quantity!)),
            if (activity.unitPrice != null)
              _previewRow(
                'Unit price',
                DisplayFormat.of(context).price(activity.unitPrice, currency),
              ),
            if (activity.value != null)
              _previewRow(
                'Activity value',
                _money(context, activity.value!, currency),
              ),
            if (activity.fee != null)
              _previewRow('Fees', _money(context, activity.fee!, currency)),
            if (activity.tax != null)
              _previewRow('Tax', _money(context, activity.tax!, currency)),
            if (financial != null)
              _previewRow(
                financial.label,
                DisplayFormat.of(
                  context,
                ).money(financial.amount, financial.currency, detailed: true),
              ),
            if (activity.accountName != null)
              _previewRow('Account', activity.accountName!),
            if (activity.comment != null && activity.comment!.trim().isNotEmpty)
              _previewRow('Notes', activity.comment!),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = !_sessionValid && _status != ActivityDeleteStatus.completed
        ? ActivityDeleteStatus.sessionExpired
        : _status;

    final message = switch (status) {
      ActivityDeleteStatus.ready =>
        'This activity will be permanently deleted.',
      ActivityDeleteStatus.deleting => 'Deleting activity. Please wait.',
      ActivityDeleteStatus.completed => 'Activity deleted successfully.',
      ActivityDeleteStatus.failed => _error ?? 'Activity deletion failed.',
      ActivityDeleteStatus.cashConfirmationRequired =>
        'This deletion requires confirmation of a negative Cash balance.',
      ActivityDeleteStatus.outcomeUnknown =>
        _error ?? 'The result is uncertain. Check the activity list.',
      ActivityDeleteStatus.sessionExpired =>
        'Session expired. Return to the connection screen.',
    };

    return PopScope<String>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Delete activity')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _activityPreview(context),
              const SizedBox(height: 20),
              if (status == ActivityDeleteStatus.deleting)
                const LinearProgressIndicator(),
              Text(message, key: const ValueKey('activity-delete-status')),
              const SizedBox(height: 24),
              if (status == ActivityDeleteStatus.ready ||
                  status == ActivityDeleteStatus.cashConfirmationRequired) ...[
                OutlinedButton(
                  key: const ValueKey('activity-delete-back'),
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Back to activity'),
                ),
                const SizedBox(height: 8),
              ],
              if (status == ActivityDeleteStatus.ready)
                FilledButton(
                  key: const ValueKey('activity-delete-confirm'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: _busy ? null : delete,
                  child: const Text('Delete activity permanently'),
                ),
              if (status == ActivityDeleteStatus.cashConfirmationRequired)
                FilledButton(
                  key: const ValueKey('activity-delete-confirm-cash'),
                  onPressed: _busy ? null : confirmCash,
                  child: const Text('Confirm negative Cash balance'),
                ),
              if (status == ActivityDeleteStatus.completed)
                FilledButton(
                  key: const ValueKey('activity-delete-done'),
                  onPressed: () => Navigator.of(context).pop('deleted'),
                  child: const Text('Done'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
