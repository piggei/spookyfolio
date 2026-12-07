import 'activity_write_models.dart';
import 'server_info.dart';

/// Explicit API compatibility contract.
///
/// This is not a security authorization mechanism.
/// Permissions and scopes are checked separately against the
/// authenticated user profile and enforced by the backend.
enum ActivityBackendContract { standard, ghostfolioNg }

class ActivityBackendCapabilities {
  const ActivityBackendCapabilities._({
    required this.contract,
    required this.supportsTax,
    required this.supportsCashConfirmation,
  });

  final ActivityBackendContract contract;
  final bool supportsTax;
  final bool supportsCashConfirmation;

  static const standard = ActivityBackendCapabilities._(
    contract: ActivityBackendContract.standard,
    supportsTax: false,
    supportsCashConfirmation: false,
  );

  static const ghostfolioNg = ActivityBackendCapabilities._(
    contract: ActivityBackendContract.ghostfolioNg,
    supportsTax: true,
    supportsCashConfirmation: true,
  );

  static ActivityBackendCapabilities fromServerInfo(ServerInfo info) {
    return info.isGhostfolioNg ? ghostfolioNg : standard;
  }

  static ActivityBackendCapabilities forContract(
    ActivityBackendContract contract,
  ) {
    return switch (contract) {
      ActivityBackendContract.standard => standard,
      ActivityBackendContract.ghostfolioNg => ghostfolioNg,
    };
  }

  /// Reject unsupported financial fields instead of silently
  /// dropping them from the outgoing request.
  void validateCreatePayload(Map<String, dynamic> payload) {
    if (!supportsTax && payload.containsKey('tax')) {
      throw const ActivityValidationException(
        ActivityValidationKind.taxUnsupported,
        'This backend does not support activity tax',
      );
    }

    if (!supportsCashConfirmation &&
        (payload.containsKey('confirmNegativeBalance') ||
            payload.containsKey('cashRevisions'))) {
      throw const ActivityValidationException(
        ActivityValidationKind.cashConfirmationUnsupported,
        'This backend does not support cash confirmation',
      );
    }
  }
}
