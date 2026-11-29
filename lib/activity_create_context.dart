import 'activity_backend_capabilities.dart';
import 'activity_create_coordinator.dart';
import 'activity_management_service.dart';
import 'activity_write_models.dart';

typedef ActivitySessionValidator = bool Function();

/// Immutable binding between a validated CREATE draft and its session.
///
/// The request, server, JWT and backend capabilities are captured once.
/// Session validity is checked before each mutation attempt.
///
/// Credentials must never be included in logs or diagnostic output.
class ActivityCreateContext {
  const ActivityCreateContext({
    required this.request,
    required this.serverUrl,
    required this.jwt,
    required this.capabilities,
    required this.isSessionValid,
    required this.service,
  });

  final ActivityWriteRequest request;
  final String serverUrl;
  final String jwt;
  final ActivityBackendCapabilities capabilities;
  final ActivitySessionValidator isSessionValid;
  final ActivityManagementService service;

  ActivityCreateCoordinator createCoordinator() {
    Future<Map<String, dynamic>> create() {
      _checkSession();

      return service.create(
        serverUrl: serverUrl,
        jwt: jwt,
        request: request,
        capabilities: capabilities,
        isSessionValid: isSessionValid,
      );
    }

    Future<Map<String, dynamic>> confirm(CashWriteConfirmation confirmation) {
      _checkSession();

      return service.create(
        serverUrl: serverUrl,
        jwt: jwt,
        request: request,
        capabilities: capabilities,
        confirmation: confirmation,
        isSessionValid: isSessionValid,
      );
    }

    return ActivityCreateCoordinator(
      create,
      accountId: request.accountId,
      capabilities: capabilities,
      confirmOperation: capabilities.supportsCashConfirmation ? confirm : null,
    );
  }

  void _checkSession() {
    if (!isSessionValid()) {
      throw const ActivityCreateSessionExpiredException();
    }
  }
}
