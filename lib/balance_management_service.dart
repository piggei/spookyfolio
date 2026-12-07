import 'account_balance_failure.dart';
import 'balance_write_models.dart';
import 'cash_client.dart';
import 'cash_models.dart';
import 'cash_service.dart';
import 'portfolio_client.dart';

class BalanceManagementService {
  BalanceManagementService({
    PortfolioClient? reader,
    CashClient? transport,
    CashService? cashService,
  }) : reader = reader ?? PortfolioClient(),
       transport = transport ?? CashClient(),
       cashService = cashService ?? CashService(reader: reader);
  final PortfolioClient reader;
  final CashClient transport;
  final CashService cashService;
  void valid(bool Function() check) {
    if (!check()) {
      throw const BalanceFailure(
        'Session expired.',
        issue: AccountBalanceIssue.commonSessionExpired,
      );
    }
  }

  Future<BalanceContext> load({
    required String server,
    required String jwt,
    required String accountId,
    required bool isGhostfolioNg,
    required bool Function() isCurrent,
    String? operation,
  }) async {
    cashId(accountId);
    valid(isCurrent);
    final profile = await reader.getProfile(serverUrl: server, jwt: jwt);
    valid(isCurrent);
    if (!balanceCanRead(profile) ||
        operation != null &&
            !balanceCanWrite(profile, delete: operation == 'delete')) {
      throw const BalanceFailure(
        'Balance access denied.',
        issue: AccountBalanceIssue.balanceAccessDenied,
        status: 403,
      );
    }
    final account = await reader.getAccountById(
      serverUrl: server,
      jwt: jwt,
      accountId: accountId,
    );
    valid(isCurrent);
    if (account.id != accountId) {
      throw const BalanceFailure(
        'Account identity mismatch.',
        issue: AccountBalanceIssue.balanceIdentityMismatch,
      );
    }
    final balances = await reader.getAccountBalances(
      serverUrl: server,
      jwt: jwt,
      accountId: accountId,
    );
    valid(isCurrent);
    final days = <String>{}, ids = <String>{};
    for (final b in balances.balances) {
      cashId(b.id);
      if (b.accountId != accountId ||
          !days.add(balanceDay(b.date)) ||
          !ids.add(b.id) ||
          b.value != null && !b.value!.isFinite) {
        throw const BalanceFailure(
          'Daily balances could not be verified. Reload before continuing.',
          issue: AccountBalanceIssue.balanceHistoryUnverified,
        );
      }
    }
    var managed = account.cashManagement != null;
    CashSnapshot? snapshot;
    if (isGhostfolioNg) {
      try {
        snapshot = await cashService.load(server, jwt, accountId);
        valid(isCurrent);
        if (snapshot.currency != account.currency) {
          throw const BalanceFailure(
            'Cash currency changed. Reload the account.',
            issue: AccountBalanceIssue.balanceCashCurrencyChanged,
            status: 409,
          );
        }
        managed = managed || snapshot.revision > 0;
        if (account.cashManagement != null && snapshot.revision == 0) {
          throw const BalanceFailure(
            'Cash management state could not be verified.',
            issue: AccountBalanceIssue.balanceCashStateUnverified,
          );
        }
      } on CashUnsupported {
        if (managed) {
          throw const BalanceFailure(
            'Cash management state could not be verified.',
            issue: AccountBalanceIssue.balanceCashStateUnverified,
          );
        }
      }
    }
    valid(isCurrent);
    return BalanceContext(
      account: account,
      profile: profile,
      balances: balances.balances,
      managedCash: managed,
      cash: snapshot,
    );
  }

  Future<void> execute({
    required String server,
    required String jwt,
    required BalanceContext reviewed,
    required bool isGhostfolioNg,
    required bool Function() isCurrent,
    required String date,
    required PortfolioAccountBalance? original,
    BalanceWriteRequest? request,
    bool delete = false,
  }) async {
    validateBalanceDate(date);
    if (reviewed.managedCash) {
      throw const BalanceFailure(
        'Use Cash reconciliation for a managed account.',
        issue: AccountBalanceIssue.balanceUseReconciliation,
        status: 409,
      );
    }
    if (!sameBalance(reviewed.onDate(date), original)) {
      throw const BalanceFailure(
        'Invalid reviewed balance.',
        issue: AccountBalanceIssue.balanceReviewedInvalid,
      );
    }
    if (original != null && original.value == null) {
      throw const BalanceFailure(
        'The original balance is unavailable.',
        issue: AccountBalanceIssue.balanceOriginalUnavailable,
      );
    }
    if (delete && original == null) {
      throw const BalanceFailure(
        'Select an existing daily balance.',
        issue: AccountBalanceIssue.balanceSelectExisting,
      );
    }
    final payload = delete ? null : request?.toJson();
    if (!delete &&
        (payload == null ||
            request!.date != date ||
            request.currency != reviewed.account.currency)) {
      throw const BalanceFailure(
        'Balance date or currency changed. Reopen the editor.',
        issue: AccountBalanceIssue.balanceDateCurrencyChanged,
      );
    }
    final current = await load(
      server: server,
      jwt: jwt,
      accountId: reviewed.account.id,
      isGhostfolioNg: isGhostfolioNg,
      isCurrent: isCurrent,
      operation: delete ? 'delete' : 'save',
    );
    if (current.profile.id != reviewed.profile.id ||
        current.managedCash ||
        current.account.currency != reviewed.account.currency ||
        !sameBalance(current.onDate(date), original)) {
      throw const BalanceFailure(
        'The account or daily balance changed. Reload and review again.',
        issue: AccountBalanceIssue.balanceAccountChanged,
        status: 409,
      );
    }
    valid(isCurrent);
    Map<String, dynamic> response;
    try {
      response = await transport.send(
        serverUrl: server,
        jwt: jwt,
        method: delete ? 'DELETE' : 'POST',
        path:
            '/api/v1/accounts/${cashId(current.account.id)}/balances${delete ? '/${cashId(original!.id)}' : ''}',
        payload: payload,
        allowEmpty: delete,
      );
    } on CashFailure catch (e) {
      throw BalanceFailure(
        e.message.replaceAll('Cash', 'Balance'),
        status: e.status,
        uncertain: e.uncertain,
      );
    }
    try {
      if (delete) {
        if (response.isNotEmpty) {
          throw const FormatException('Unexpected deletion response');
        }
      } else {
        final saved = PortfolioAccountBalance.fromJson(response);
        cashId(saved.id);
        if (saved.accountId != current.account.id ||
            balanceDay(saved.date) != date ||
            saved.value != payload!['balance'] ||
            original != null && saved.id != original.id ||
            saved.comment != original?.comment) {
          throw const FormatException('Unexpected saved balance');
        }
      }
    } catch (_) {
      throw const BalanceFailure(
        'The balance result could not be verified. Return and refresh before continuing.',
        uncertain: true,
      );
    }
  }
}
