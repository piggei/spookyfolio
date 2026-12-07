import 'account_balance_failure.dart';
import 'account_write_client.dart';
import 'account_write_models.dart';
import 'portfolio_client.dart';

class AccountSessionExpiredException implements Exception {
  const AccountSessionExpiredException();
}

class AccountHasActivitiesException implements Exception {
  const AccountHasActivitiesException(this.count);
  final int count;
  @override
  String toString() =>
      'This account contains $count activities and cannot be deleted.';
}

class AccountManagementService {
  AccountManagementService({
    PortfolioClient? reader,
    AccountWriteClient? writer,
  }) : _reader = reader ?? PortfolioClient(),
       _writer = writer ?? AccountWriteClient();
  final PortfolioClient _reader;
  final AccountWriteClient _writer;

  Future<EditableAccount> load({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    validateAccountWriteId(accountId);
    final value = EditableAccount.fromJson(
      await _reader.getEditableAccountJson(
        serverUrl: serverUrl,
        jwt: jwt,
        accountId: accountId,
      ),
    );
    if (value.id != accountId) {
      throw const FormatException('Account identity mismatch');
    }
    return value;
  }

  void _session(bool Function() valid) {
    if (!valid()) throw const AccountSessionExpiredException();
  }

  Future<void> _authorize(
    String server,
    String jwt,
    String operation,
    bool Function() valid,
  ) async {
    _session(valid);
    final profile = await _reader.getProfile(serverUrl: server, jwt: jwt);
    _session(valid);
    if (!profile.canWriteAccount(operation)) {
      throw const AccountWriteException(
        'Account write access denied',
        statusCode: 403,
      );
    }
  }

  bool _same(EditableAccount a, EditableAccount b) =>
      a.id == b.id &&
      a.name == b.name &&
      a.currency == b.currency &&
      a.platformId == b.platformId &&
      a.comment == b.comment &&
      a.managedCash == b.managedCash;

  void _identity(Map<String, dynamic> response, {String? expected}) {
    final id = response['id'];
    try {
      if (id is! String || expected != null && id != expected) {
        throw const FormatException('Unexpected account identity');
      }
      validateAccountWriteId(id);
    } on FormatException {
      throw const AccountWriteOutcomeUnknownException(
        'The server returned an unexpected account identity. Refresh accounts before trying again.',
      );
    }
  }

  Future<String> create({
    required String serverUrl,
    required String jwt,
    required AccountWriteRequest request,
    required bool Function() isSessionValid,
  }) async {
    final payload = request.toJson();
    await _authorize(serverUrl, jwt, 'create', isSessionValid);
    _session(isSessionValid);
    final response = await _writer.create(
      serverUrl: serverUrl,
      jwt: jwt,
      payload: payload,
    );
    _identity(response);
    return response['id'] as String;
  }

  Future<String> update({
    required String serverUrl,
    required String jwt,
    required EditableAccount original,
    required AccountWriteRequest request,
    required bool Function() isSessionValid,
  }) async {
    final payload = request.toJson(id: original.id);
    await _authorize(serverUrl, jwt, 'update', isSessionValid);
    final current = await load(
      serverUrl: serverUrl,
      jwt: jwt,
      accountId: original.id,
    );
    _session(isSessionValid);
    if (!_same(current, original) ||
        request.balance != null && current.balance != original.balance) {
      throw const AccountWriteException(
        'The account changed on the server. Reopen the editor before saving.',
        issue: AccountBalanceIssue.accountChanged,
      );
    }
    if (current.managedCash &&
        (request.currency != current.currency || request.balance != null)) {
      throw const AccountWriteException(
        'Managed Cash currency is fixed. Use Cash reconciliation to change its balance.',
        issue: AccountBalanceIssue.accountManagedCurrencyNotice,
      );
    }
    final response = await _writer.update(
      serverUrl: serverUrl,
      jwt: jwt,
      accountId: original.id,
      payload: payload,
    );
    _identity(response, expected: original.id);
    return original.id;
  }

  Future<String> delete({
    required String serverUrl,
    required String jwt,
    required EditableAccount original,
    required bool Function() isSessionValid,
  }) async {
    await _authorize(serverUrl, jwt, 'delete', isSessionValid);
    final current = await load(
      serverUrl: serverUrl,
      jwt: jwt,
      accountId: original.id,
    );
    _session(isSessionValid);
    final count = current.activitiesCount;
    if (count == null) {
      throw const AccountWriteException(
        'Could not verify linked activities. Refresh the account before deleting.',
        issue: AccountBalanceIssue.accountActivitiesRefresh,
      );
    }
    if (count > 0) throw AccountHasActivitiesException(count);
    if (!_same(current, original) || current.balance != original.balance) {
      throw const AccountWriteException(
        'The account changed on the server. Reopen the deletion preview.',
        issue: AccountBalanceIssue.accountDeleteChanged,
      );
    }
    try {
      final response = await _writer.delete(
        serverUrl: serverUrl,
        jwt: jwt,
        accountId: original.id,
      );
      _identity(response, expected: original.id);
    } on AccountWriteException catch (error) {
      if (error.statusCode == 403 || error.statusCode == 409) {
        // A 403 is also used for permissions/ownership: never claim it proves activities exist.
        try {
          final latest = await load(
            serverUrl: serverUrl,
            jwt: jwt,
            accountId: original.id,
          );
          _session(isSessionValid);
          if ((latest.activitiesCount ?? 0) > 0) {
            throw AccountHasActivitiesException(latest.activitiesCount!);
          }
        } on AccountHasActivitiesException {
          rethrow;
        } on AccountSessionExpiredException {
          rethrow;
        } catch (_) {
          // Preserve the refusal if the explanatory read also fails.
        }
        if (error.statusCode == 409) rethrow;
        throw const AccountWriteException(
          'Deletion was refused. Linked activities or changed permissions may prevent deleting this account.',
          issue: AccountBalanceIssue.accountDeleteRefused,
        );
      }
      rethrow;
    }
    return original.id;
  }
}
