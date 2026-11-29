// ignore_for_file: prefer_initializing_formals

import 'activity_backend_capabilities.dart';
import 'activity_write_client.dart';
import 'activity_write_models.dart';

/// The operation was blocked before reaching the mutation service.
class ActivityCreateSessionExpiredException implements Exception {
  const ActivityCreateSessionExpiredException();

  @override
  String toString() => 'Activity session is no longer valid';
}

typedef ActivityCreateOperation = Future<Map<String, dynamic>> Function();

typedef ActivityCashConfirmOperation = Future<Map<String, dynamic>> Function(
  CashWriteConfirmation confirmation,
);

enum ActivityCreateStatus {
  idle,
  submitting,
  completed,
  failed,
  cashConfirmationRequired,
  outcomeUnknown,
}

/// Coordinates exactly one CREATE attempt.
///
/// No automatic retries, HTTP access, credentials or UI dependencies.
/// Cash confirmation requires a separate explicit user action.
class ActivityCreateCoordinator {
  ActivityCreateCoordinator(
    this._operation, {
    ActivityCashConfirmOperation? confirmOperation,
    String? accountId,
    ActivityBackendCapabilities capabilities =
        ActivityBackendCapabilities.standard,
  }) : _confirmOperation = confirmOperation,
       _accountId = accountId,
       _capabilities = capabilities;

  final ActivityCreateOperation _operation;
  final ActivityCashConfirmOperation? _confirmOperation;
  final String? _accountId;
  final ActivityBackendCapabilities _capabilities;

  ActivityCreateStatus _status = ActivityCreateStatus.idle;
  ActivityCreateStatus get status => _status;

  Map<String, dynamic>? _result;
  Map<String, dynamic>? get result =>
      _result == null ? null : Map.unmodifiable(_result!);

  Object? _error;
  Object? get error => _error;

  Map<String, dynamic>? _cashChallenge;
  Map<String, dynamic>? get cashChallenge =>
      _cashChallenge == null ? null : Map.unmodifiable(_cashChallenge!);

  CashWriteConfirmation? _pendingConfirmation;

  Future<ActivityCreateStatus> submit() async {
    if (_status != ActivityCreateStatus.idle) {
      return _status;
    }

    _status = ActivityCreateStatus.submitting;

    try {
      final result = await _operation();
      _complete(result);
    } on ActivityWriteException catch (error) {
      _handleWriteException(error, allowCashChallenge: true);
    } on ActivityWriteOutcomeUnknownException catch (error) {
      _unknown(error);
    } on ActivityCreateSessionExpiredException catch (error) {
      _fail(error);
    } on FormatException catch (error) {
      _fail(error);
    } catch (error) {
      _unknown(error);
    }

    return _status;
  }

  /// Called only after explicit user consent.
  ///
  /// The confirmation operation must capture the same immutable
  /// activity, server, session and backend contract as the first CREATE.
  Future<ActivityCreateStatus> confirmCash() async {
    if (_status != ActivityCreateStatus.cashConfirmationRequired) {
      return _status;
    }

    final confirmation = _pendingConfirmation;
    final operation = _confirmOperation;

    if (confirmation == null || operation == null) {
      _fail(StateError('Cash confirmation is not available'));
      return _status;
    }

    // Consume the confirmation before the first await.
    _pendingConfirmation = null;
    _cashChallenge = null;
    _status = ActivityCreateStatus.submitting;

    try {
      final result = await operation(confirmation);
      _complete(result);
    } on ActivityWriteException catch (error) {
      // A second challenge must never trigger a third POST.
      _handleWriteException(error, allowCashChallenge: false);
    } on ActivityWriteOutcomeUnknownException catch (error) {
      _unknown(error);
    } on ActivityCreateSessionExpiredException catch (error) {
      _fail(error);
    } on FormatException catch (error) {
      _fail(error);
    } catch (error) {
      _unknown(error);
    }

    return _status;
  }

  void _complete(Map<String, dynamic> result) {
    _result = Map.unmodifiable(Map<String, dynamic>.of(result));
    _error = null;
    _pendingConfirmation = null;
    _cashChallenge = null;
    _status = ActivityCreateStatus.completed;
  }

  void _fail(Object error) {
    _error = error;
    _pendingConfirmation = null;
    _cashChallenge = null;
    _status = ActivityCreateStatus.failed;
  }

  void _unknown(Object error) {
    _error = error;
    _pendingConfirmation = null;
    _cashChallenge = null;
    _status = ActivityCreateStatus.outcomeUnknown;
  }

  void _handleWriteException(
    ActivityWriteException error, {
    required bool allowCashChallenge,
  }) {
    if (error.statusCode != null && error.statusCode! >= 500) {
      _unknown(error);
      return;
    }

    if (error.statusCode == 409 && error.code == 'CASH_CONFIRMATION_REQUIRED') {
      if (!allowCashChallenge) {
        _fail(error);
        return;
      }

      if (_capabilities.contract != ActivityBackendContract.ghostfolioNg ||
          _confirmOperation == null ||
          _accountId == null) {
        _fail(error);
        return;
      }

      try {
        final confirmation = CashWriteConfirmation.fromChallenge({
          ...error.details!,
          'code': error.code,
        });

        if (confirmation.accountId != _accountId) {
          _fail(
            const FormatException(
              'Cash confirmation account does not match activity',
            ),
          );
          return;
        }

        _pendingConfirmation = confirmation;
        _cashChallenge = Map.unmodifiable({
          'accountId': confirmation.accountId,
          'revision': confirmation.revision,
          'negativeBalanceDate': confirmation.negativeBalanceDate,
        });
        _error = error;
        _status = ActivityCreateStatus.cashConfirmationRequired;
      } on FormatException catch (validationError) {
        _fail(validationError);
      }
      return;
    }

    _fail(error);
  }
}
