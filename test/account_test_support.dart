import 'dart:async';

import 'package:spookyfolio/account_write_client.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/account_management_service.dart';
import 'package:spookyfolio/activity_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

const accountId = '11111111-2222-4333-8444-555555555555';
const newAccountId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
const platformId = 'test-platform';
const server = 'https://example.test';
GhostfolioProfile writeProfile({
  List<String> operations = const ['create', 'update', 'delete'],
  bool restricted = false,
}) => GhostfolioProfile(
  id: 'owner',
  baseCurrency: 'EUR',
  isRestrictedView: restricted,
  permissions: [for (final op in operations) '${op}Account'],
  scopes: [for (final op in operations) 'account:$op'],
);

class AccountReader extends PortfolioClient {
  PortfolioHistory accountPerformance = const PortfolioHistory([]);
  int accountPerformanceReads = 0;

  @override
  Future<PortfolioHistory> getAccountOverviewPerformance({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    accountPerformanceReads++;
    return accountPerformance;
  }

  Map<String, dynamic> data = {
    'id': accountId,
    'name': 'Brokerage',
    'currency': 'EUR',
    'platformId': null,
    'comment': 'Original notes',
    'balance': 0.000000001,
    'activitiesCount': 0,
  };
  GhostfolioProfile profile = writeProfile();
  int catalogCalls = 0, editableCalls = 0, profileCalls = 0, optionCalls = 0;
  bool exists = true;
  final created = <Map<String, dynamic>>[];
  Map<String, dynamic> lookup(String id) =>
      id == data['id'] ? data : created.firstWhere((a) => a['id'] == id);
  Completer<Map<String, dynamic>>? pendingAccount;
  Completer<GhostfolioProfile>? pendingProfile;
  Completer<AccountEditorOptions>? pendingOptions;
  Completer<PortfolioAccountsCatalog>? pendingCatalog;
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) {
    profileCalls++;
    return pendingProfile?.future ?? Future.value(profile);
  }

  @override
  Future<Map<String, dynamic>> getEditableAccountJson({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) {
    editableCalls++;
    return pendingAccount?.future ?? Future.value(Map.of(lookup(accountId)));
  }

  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async => PortfolioAccount.fromJson(lookup(accountId));
  @override
  Future<PortfolioAccountsCatalog> getAccountsCatalog({
    required String serverUrl,
    required String jwt,
  }) async {
    catalogCalls++;
    if (pendingCatalog != null) return pendingCatalog!.future;
    return PortfolioAccountsCatalog([
      if (exists) PortfolioAccount.fromJson(data),
      for (final a in created) PortfolioAccount.fromJson(a),
    ]);
  }

  @override
  Future<ActivityBatch> getActivitiesForAccount({
    required String serverUrl,
    required String jwt,
    required String accountId,
    int skip = 0,
    int take = 40,
  }) async => const ActivityBatch(activities: [], count: 0);
  @override
  Future<AccountEditorOptions> getAccountEditorOptions({
    required String serverUrl,
    required String jwt,
  }) {
    optionCalls++;
    return pendingOptions?.future ??
        Future.value(
          const AccountEditorOptions(
            ['EUR', 'USD'],
            [AccountPlatform(platformId, 'Test Broker')],
          ),
        );
  }
}

class AccountWriter extends AccountWriteClient {
  AccountWriter(this.reader);
  final AccountReader reader;
  int creates = 0, updates = 0, deletes = 0;
  Map<String, dynamic>? payload;
  Object? error;
  Completer<Map<String, dynamic>>? pending;
  String? responseId;
  int get writes => creates + updates + deletes;
  @override
  Future<Map<String, dynamic>> create({
    required String serverUrl,
    required String jwt,
    required Map<String, dynamic> payload,
  }) async {
    creates++;
    this.payload = payload;
    if (error != null) throw error!;
    if (pending != null) return pending!.future;
    reader.created.add({...payload, 'id': newAccountId, 'activitiesCount': 0});
    return {'id': responseId ?? newAccountId};
  }

  @override
  Future<Map<String, dynamic>> update({
    required String serverUrl,
    required String jwt,
    required String accountId,
    required Map<String, dynamic> payload,
  }) async {
    updates++;
    this.payload = payload;
    if (error != null) throw error!;
    if (pending != null) return pending!.future;
    reader.lookup(accountId).addAll(payload);
    return {'id': responseId ?? accountId};
  }

  @override
  Future<Map<String, dynamic>> delete({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    deletes++;
    if (error != null) throw error!;
    if (pending != null) return pending!.future;
    if (reader.data['id'] == accountId) {
      reader.exists = false;
    } else {
      reader.created.removeWhere((a) => a['id'] == accountId);
    }
    return {'id': responseId ?? accountId};
  }
}

AccountManagementService management(
  AccountReader reader,
  AccountWriter writer,
) => AccountManagementService(reader: reader, writer: writer);
const draft = AccountWriteRequest(
  name: 'New account',
  currency: 'EUR',
  platformId: null,
  comment: null,
);
EditableAccount original(AccountReader reader) =>
    EditableAccount.fromJson(reader.data);
