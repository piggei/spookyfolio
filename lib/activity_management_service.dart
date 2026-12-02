import 'activity_backend_capabilities.dart';
import 'activity_create_coordinator.dart';
import 'activity_write_client.dart';
import 'activity_write_models.dart';
import 'portfolio_client.dart';

/// Coordinates activity operations; the backend remains the source of truth.
/// No automatic mutation retries, cash-balance changes, or UI state updates.
class ActivityManagementService {
  ActivityManagementService({
    PortfolioClient? reader,
    ActivityWriteClient? writer,
  }) : _reader = reader ?? PortfolioClient(),
       _writer = writer ?? ActivityWriteClient();

  final PortfolioClient _reader;
  final ActivityWriteClient _writer;

  Future<EditableActivity> load({
    required String serverUrl,
    required String jwt,
    required String activityId,
  }) async {
    final json = await _reader.getEditableActivityJson(
      serverUrl: serverUrl,
      jwt: jwt,
      activityId: activityId,
    );
    return EditableActivity.fromJson(json);
  }

  Future<void> _authorize({
    required String serverUrl,
    required String jwt,
    required String operation,
  }) async {
    // Fetch fresh permissions for every mutation; stale UI state cannot grant
    // write access. Backend authorization is still mandatory.
    final profile = await _reader.getProfile(serverUrl: serverUrl, jwt: jwt);
    if (!profile.canWriteActivity(operation)) {
      throw ActivityWriteException(
        'Activity write access denied',
        statusCode: 403,
      );
    }
  }

  Future<Map<String, dynamic>> create({
    required String serverUrl,
    required String jwt,
    required ActivityWriteRequest request,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
    ActivityBackendCapabilities capabilities =
        ActivityBackendCapabilities.standard,
  }) async {
    final payload = request.toCreateJson();
    if (confirmation != null) payload.addAll(confirmation.toJson());
    capabilities.validateCreatePayload(payload);
    // Use the effective permissions and scopes of the current session.
    // The backend remains authoritative for every mutation.
    await _authorize(serverUrl: serverUrl, jwt: jwt, operation: 'create');

    // Authorization is asynchronous. The session may have been invalidated
    // while the profile request was in flight.
    if (isSessionValid != null && !isSessionValid()) {
      throw const ActivityCreateSessionExpiredException();
    }

    return _writer.create(serverUrl: serverUrl, jwt: jwt, payload: payload);
  }

  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String activityId,
    required ActivityWriteRequest request,
    bool clearAccount = false,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) async {
    final payload = request.toUpdateJson(
      activityId,
      clearAccount: clearAccount,
    );
    if (confirmation != null) payload.addAll(confirmation.toJson());
    await _authorize(serverUrl: serverUrl, jwt: jwt, operation: 'update');

    if (isSessionValid != null && !isSessionValid()) {
      throw const ActivityCreateSessionExpiredException();
    }

    return _writer.update(
      serverUrl: serverUrl,
      jwt: jwt,
      activityId: activityId,
      payload: payload,
    );
  }

  Future<Map<String, dynamic>> delete({
    required String serverUrl,
    required String jwt,
    required String activityId,
    CashWriteConfirmation? confirmation,
    bool Function()? isSessionValid,
  }) async {
    await _authorize(serverUrl: serverUrl, jwt: jwt, operation: 'delete');

    if (isSessionValid != null && !isSessionValid()) {
      throw const ActivityCreateSessionExpiredException();
    }

    return _writer.delete(
      serverUrl: serverUrl,
      jwt: jwt,
      activityId: activityId,
      confirmation: confirmation?.toJson() ?? const {},
    );
  }
}
