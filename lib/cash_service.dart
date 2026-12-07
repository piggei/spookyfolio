import 'cash_client.dart';
import 'cash_models.dart';
import 'portfolio_client.dart';

class CashService {
  CashService({CashClient? client, PortfolioClient? reader})
    : client = client ?? CashClient(),
      reader = reader ?? PortfolioClient();
  final CashClient client;
  final PortfolioClient reader;
  void valid(bool Function() check) {
    if (!check()) {
      throw const CashFailure(
        'Session expired.',
        kind: CashFailureKind.sessionExpired,
      );
    }
  }

  Future<CashSnapshot> load(String server, String jwt, String accountId) async {
    try {
      return await client.get(
        serverUrl: server,
        jwt: jwt,
        accountId: accountId,
      );
    } on CashFailure catch (e) {
      if (e.status == 404 || e.status == 405) {
        // A missing account is different from a missing NG Cash route.
        final a = await reader.getAccountById(
          serverUrl: server,
          jwt: jwt,
          accountId: accountId,
        );
        if (a.id == accountId) {
          throw const CashUnsupported();
        }
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> execute(
    String server,
    String jwt,
    CashCommand command,
    bool Function() isValid, {
    bool confirmNegative = false,
  }) async {
    if (command.path == '/api/v1/account/transfer-balance') {
      final from = command.payload['accountIdFrom'],
          to = command.payload['accountIdTo'];
      if (command.method != 'POST' ||
          !command.allowEmpty ||
          from == to ||
          command.accounts.length != 2 ||
          !command.accounts.containsKey(from) ||
          !command.accounts.containsKey(to)) {
        throw const CashFailure(
          'Invalid transfer context.',
          kind: CashFailureKind.invalidContext,
        );
      }
      final revisions = command.payload['cashRevisions'];
      if (revisions is! Map ||
          command.accounts.entries.any((e) => revisions[e.key] != e.value)) {
        throw const CashFailure(
          'Invalid transfer revisions.',
          kind: CashFailureKind.invalidContext,
        );
      }
    } else {
      final match = RegExp(
        r'^/api/v1/account/([^/]+)/cash/(preferences|events(?:/([^/]+))?)$',
      ).firstMatch(command.path);
      if (match == null ||
          command.accounts.length != 1 ||
          !command.accounts.containsKey(match.group(1)) ||
          command.payload['expectedRevision'] !=
              command.accounts[match.group(1)] ||
          !const ['POST', 'PUT', 'DELETE'].contains(command.method)) {
        throw const CashFailure(
          'Invalid Cash mutation context.',
          kind: CashFailureKind.invalidContext,
        );
      }
      if (match.group(3) != command.eventId) {
        throw const CashFailure(
          'Cash event identity mismatch.',
          kind: CashFailureKind.invalidContext,
        );
      }
    }
    valid(isValid);
    final profile = await reader.getProfile(serverUrl: server, jwt: jwt);
    valid(isValid);
    if (!cashCanWriteProfile(
      profile.permissions,
      profile.scopes,
      profile.isRestrictedView,
    )) {
      throw const CashFailure(
        'Cash write access denied.',
        kind: CashFailureKind.accessDenied,
        status: 403,
      );
    }
    for (final entry in command.accounts.entries) {
      final current = await load(server, jwt, entry.key);
      valid(isValid);
      if (current.revision != entry.value) {
        throw const CashFailure(
          'Cash history changed. Reload and review again.',
          kind: CashFailureKind.historyChanged,
          status: 409,
        );
      }
      if (command.currencies[entry.key] != null &&
          current.currency != command.currencies[entry.key]) {
        throw const CashFailure(
          'Account currency changed. Reopen the editor.',
          kind: CashFailureKind.currencyChanged,
          status: 409,
        );
      }
      if (command.eventId != null) {
        final matching = current.events.where((e) => e.id == command.eventId);
        if (matching.length != 1 || matching.single.linked) {
          throw const CashFailure(
            'Edit the linked activity or transfer instead.',
            kind: CashFailureKind.linkedEvent,
            status: 409,
          );
        }
      }
    }
    valid(isValid);
    final data = await client.send(
      serverUrl: server,
      jwt: jwt,
      method: command.method,
      path: command.path,
      payload: {
        ...command.payload,
        if (confirmNegative) 'confirmNegativeBalance': true,
      },
      allowEmpty: command.allowEmpty,
    );
    if (!command.allowEmpty) {
      try {
        final s = CashSnapshot(data);
        if (!command.accounts.containsKey(s.accountId) ||
            s.revision <= command.accounts[s.accountId]!) {
          throw const FormatException('Cash identity mismatch');
        }
      } catch (_) {
        throw const CashFailure(
          'Unverifiable Cash result. Reload before continuing.',
          kind: CashFailureKind.resultUnverified,
          uncertain: true,
        );
      }
    }
    return data;
  }
}
