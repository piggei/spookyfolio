import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/balance_management_service.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_test_support.dart' as accounts;

const id = accounts.accountId;
const firstId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeee1';
const lastId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeee2';
GhostfolioProfile profile({
  bool save = true,
  bool delete = true,
  bool cash = true,
  bool restricted = false,
  List<String>? scopes,
  String owner = 'owner',
}) => GhostfolioProfile(
  id: owner,
  baseCurrency: 'EUR',
  isRestrictedView: restricted,
  permissions: [
    if (save) 'createAccountBalance',
    if (delete) 'deleteAccountBalance',
    if (cash) 'updateAccount',
    'createAccount',
    'deleteAccount',
  ],
  scopes:
      scopes ??
      [
        'account:read',
        'account:update',
        'account:create',
        'account:delete',
        'portfolio:read:values',
      ],
);
Map<String, dynamic> row(
  String identity,
  String day,
  num value, {
  String? comment,
}) => {
  'id': identity,
  'accountId': id,
  'date': '${day}T00:00:00.000Z',
  'value': value,
  'valueInBaseCurrency': value,
  'comment': comment,
};
GhostfolioProfile _defaultBalanceProfile() => profile();

class Reader extends accounts.AccountReader {
  Reader() {
    data['balance'] = 100.0;
  }
  GhostfolioProfile balanceProfile = _defaultBalanceProfile();
  List<Map<String, dynamic>> rows = [
    row(firstId, '2026-01-01', 10, comment: 'Keep note'),
    row(lastId, '2026-01-02', 100),
  ];
  final allocationAccounts = <String?>[];
  int balanceReads = 0, detailReads = 0, details = 0, allocationReads = 0;
  bool balanceError = false, managed = false, restrictedIdentity = false;
  Completer<PortfolioAccountBalances>? pendingBalances;
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async {
    profileCalls++;
    return balanceProfile;
  }

  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    detailReads++;
    return PortfolioAccount.fromJson({
      ...data,
      if (managed)
        'cashManagement': {
          'defaultUpdateCash': true,
          'includeCashInPortfolio': true,
          'openingDate': '1900-01-01',
        },
    });
  }

  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogCalls++;
    return PortfolioAccountsCatalog([
      await getAccountById(serverUrl: serverUrl, jwt: jwt, accountId: id),
    ]);
  }

  @override
  Future<PortfolioAccountBalances> getAccountBalances({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    balanceReads++;
    if (pendingBalances != null) return pendingBalances!.future;
    if (balanceError) {
      throw const PortfolioApiException(
        'Synthetic balance failure',
        statusCode: 503,
      );
    }
    return PortfolioAccountBalances(
      rows.map((r) => PortfolioAccountBalance.fromJson(r)).toList(),
    );
  }

  @override
  Future<PortfolioSnapshot> getDetails({
    required String serverUrl,
    required String jwt,
  }) async {
    details++;
    return const PortfolioSnapshot(holdings: []);
  }

  @override
  Future<PortfolioSnapshot> getDetailsForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) => getDetails(serverUrl: serverUrl, jwt: jwt);
  @override
  Future<PortfolioHistory> getHistory({
    required String serverUrl,
    required String jwt,
    String? range,
  }) async => const PortfolioHistory([]);
  @override
  Future<PortfolioHistory> getHistoryForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    String? range,
  }) async => const PortfolioHistory([]);
  @override
  Future<PortfolioSnapshot> getAllocationDetails({
    required String serverUrl,
    required String jwt,
    String? accountId,
    bool withMarkets = true,
  }) async {
    allocationReads++;
    allocationAccounts.add(accountId);
    return const PortfolioSnapshot(holdings: []);
  }

  @override
  Future<ActivityBatch> getActivities({
    required String serverUrl,
    required String jwt,
    int skip = 0,
    int take = 40,
  }) async => const ActivityBatch(activities: [], count: 0);
}

class Backend {
  final reader = Reader();
  final writes = <http.Request>[];
  final reads = <http.Request>[];
  int cashStatus = 200, cashRevision = 0;
  int? refusal;
  bool malformed = false;
  Map<String, dynamic> Function(Map<String, dynamic>)? alterAck;
  Completer<http.Response>? pending;
  void Function()? afterWrite;
  Map<String, dynamic> cashJson() => {
    'accountId': id,
    'currency': reader.data['currency'],
    'revision': cashRevision,
    'defaultUpdateCash': true,
    'includeCashInPortfolio': true,
    'isAutomaticOpening': true,
    'openingBalance': {'date': '1900-01-01', 'balance': '0', 'sequence': 0},
    'balances': [
      for (final r in reader.rows)
        {
          'date': (r['date'] as String).substring(0, 10),
          'value': r['value'].toString(),
        },
    ],
    'events': <Map<String, dynamic>>[],
  };
  http.Response reply(Object object) => http.Response(
    jsonEncode(object),
    200,
    headers: {'content-type': 'application/json'},
  );
  late final transport = CashClient(
    clientFactory: () => MockClient((request) async {
      if (request.method == 'GET') {
        reads.add(request);
        if (cashStatus != 200) {
          return http.Response(
            '{}',
            cashStatus,
            headers: {'content-type': 'application/json'},
          );
        }
        return reply(cashJson());
      }
      writes.add(request);
      if (pending != null) return pending!.future;
      if (refusal != null) {
        return http.Response(
          '{}',
          refusal!,
          headers: {'content-type': 'application/json'},
        );
      }
      if (malformed) {
        return http.Response(
          'not json',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.contains('/cash/events')) {
        final body = jsonDecode(request.body) as Map;
        final event = body['event'] as Map;
        cashRevision++;
        reader.rows = [
          row(
            firstId,
            event['date'] as String,
            num.parse(event['balance'] as String),
          ),
        ];
        reader.data['balance'] = num.parse(event['balance'] as String);
        afterWrite?.call();
        return reply(cashJson());
      }
      if (request.method == 'DELETE') {
        reader.rows.removeWhere(
          (r) => r['id'] == request.url.path.split('/').last,
        );
        afterWrite?.call();
        return http.Response('', 200);
      }
      final payload = jsonDecode(request.body) as Map;
      final day = payload['date'];
      final existing = reader.rows
          .where((r) => (r['date'] as String).substring(0, 10) == day)
          .toList();
      final saved = existing.isEmpty
          ? row(
              'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
              day as String,
              payload['balance'] as num,
            )
          : existing.single;
      saved['value'] = payload['balance'];
      saved['valueInBaseCurrency'] = payload['balance'];
      if (existing.isEmpty) reader.rows.add(saved);
      afterWrite?.call();
      return reply(alterAck?.call({...saved}) ?? saved);
    }),
  );
  late final cashService = CashService(reader: reader, client: transport);
  late final service = BalanceManagementService(
    reader: reader,
    transport: transport,
    cashService: cashService,
  );
}
