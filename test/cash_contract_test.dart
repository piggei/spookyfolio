import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/cash_models.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/cash_service.dart';
import 'package:spookyfolio/portfolio_client.dart';

const account = '11111111-2222-4333-8444-555555555555';
const eventId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
Map<String, dynamic> snapshotJson({
  int revision = 3,
  List<Map<String, dynamic>>? events,
  String currency = 'EUR',
}) => {
  'accountId': account,
  'currency': currency,
  'revision': revision,
  'defaultUpdateCash': true,
  'includeCashInPortfolio': true,
  'isAutomaticOpening': true,
  'openingBalance': {'date': '1900-01-01', 'balance': '0', 'sequence': 0},
  'balances': [
    {'date': '2026-01-02', 'value': '1745'},
  ],
  'events':
      events ??
      [
        {
          'id': eventId,
          'type': 'MOVEMENT',
          'amount': '100',
          'fee': '1',
          'date': '2026-01-02',
          'sequence': 1,
          'economicClassification': null,
        },
      ],
};

class Reader extends PortfolioClient {
  bool authorized = true, missing = false;
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => GhostfolioProfile(
    id: 'owner',
    baseCurrency: 'EUR',
    isRestrictedView: false,
    permissions: authorized ? ['updateAccount'] : [],
    scopes: ['account:read', 'account:update', 'portfolio:read:values'],
  );
  @override
  Future<PortfolioAccount> getAccountById({
    required String serverUrl,
    required String jwt,
    required String accountId,
  }) async {
    if (missing) {
      throw const PortfolioApiException('Not Found', statusCode: 404);
    }
    return const PortfolioAccount(id: account, name: 'Test', currency: 'EUR');
  }
}

void main() {
  for (final method in ['GET', 'POST']) {
    test('Cash accepts case-insensitive JSON media type: $method', () async {
      var calls = 0;
      final client = CashClient(
        clientFactory: () => MockClient((request) async {
          calls++;
          expect(request.method, method);
          return http.Response(
            '{"revision":4}',
            200,
            headers: {'content-type': 'Application/JSON; charset=utf-8'},
          );
        }),
      );
      expect(
        await client.send(
          serverUrl: 'https://example.test',
          jwt: 'jwt',
          method: method,
          path: '/api/v1/test',
        ),
        {'revision': 4},
      );
      expect(calls, 1);
    });
  }

  for (final value in [
    '0',
    '-0.25',
    '0.000000000000000000000000000001',
    '12345678901234567890123456789012345.123456789012345678901234567890',
  ]) {
    test('Cash exact decimal preserved: $value', () {
      expect(cashDecimal(value), value);
    });
  }
  for (final value in [
    '1e-10',
    'NaN',
    'Infinity',
    '1.0000000000000000000000000000001',
    '123456789012345678901234567890123456',
  ]) {
    test('Cash incompatible decimal rejected: $value', () {
      expect(() => cashDecimal(value), throwsFormatException);
    });
  }
  test('manual DTO keeps gross amount and separate fee and preserves classification', () {
    final s = CashSnapshot(snapshotJson());
    final event = {
      'type': 'MOVEMENT',
      'amount': '100',
      'fee': '1',
      'date': '2026-01-02',
      'economicClassification': 'INCOME',
    };
    final c = cashEventCommand(s, event, eventId: eventId);
    expect(c.payload['event'], event);
    expect(c.payload['expectedRevision'], 3);
    expect(c.method, 'PUT');
    expect(c.path, '/api/v1/account/$account/cash/events/$eventId');
    expect(
      () => (c.payload['event'] as Map)['fee'] = '2',
      throwsUnsupportedError,
    );
  });
  test('reconciliation rejects fee and classification', () {
    final s = CashSnapshot(snapshotJson());
    for (final invalid in [
      {'type': 'CHECKPOINT', 'balance': '10', 'date': '2026-01-02', 'fee': '1'},
      {
        'type': 'CHECKPOINT',
        'balance': '10',
        'date': '2026-01-02',
        'fee': '0',
        'economicClassification': 'INCOME',
      },
    ]) {
      expect(() => cashEventCommand(s, invalid), throwsFormatException);
    }
  });
  for (final field in ['orderId', 'transferId', 'transferCounterparty']) {
    test('linked $field is never an ordinary manual edit', () {
      final s = CashSnapshot(
        snapshotJson(
          events: [
            {
              'id': eventId,
              'type': 'MOVEMENT',
              'amount': '-99',
              'date': '2026-01-02',
              'sequence': 1,
              field: field == 'transferCounterparty'
                  ? <String, dynamic>{}
                  : 'linked',
            },
          ],
        ),
      );
      expect(
        () => cashEventCommand(s, {
          'type': 'MOVEMENT',
          'amount': '-99',
          'date': '2026-01-02',
        }, eventId: eventId),
        throwsFormatException,
      );
    });
  }
  test('synthetic prova 2 preserves separate journal and daily history without backfill', () {
    final s = CashSnapshot(
      snapshotJson(
        events: [
          {
            'id': eventId,
            'type': 'CHECKPOINT',
            'balance': '1844',
            'date': '2026-01-02',
            'sequence': 1,
          },
          {
            'id': 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee',
            'type': 'MOVEMENT',
            'amount': '-99',
            'date': '2026-01-02',
            'sequence': 2,
            'orderId': 'cccccccc-bbbb-4ccc-8ddd-eeeeeeeeeeee',
          },
        ],
      ),
    );
    expect(s.currentBalance, '1745');
    expect(s.events.length, 2);
    expect(s.balances.length, 1);
    expect(s.events.where((e) => e.orderId != null).length, 1);
    expect(s.automaticOpening, isTrue);
  });
  for (final status in [401, 403, 404, 500]) {
    test('capability probe distinguishes HTTP $status', () async {
      final reader = Reader();
      final api = CashService(
        reader: reader,
        client: CashClient(
          clientFactory: () => MockClient(
            (r) async => http.Response(
              '{}',
              status,
              headers: {'content-type': 'application/json'},
            ),
          ),
        ),
      );
      expect(
        api.load('https://example.test', 'jwt', account),
        status == 404
            ? throwsA(isA<CashUnsupported>())
            : throwsA(
                isA<CashFailure>().having((e) => e.status, 'status', status),
              ),
      );
    });
  }
  test(
    'missing account is not misclassified as unsupported endpoint',
    () async {
      final api = CashService(
        reader: Reader()..missing = true,
        client: CashClient(
          clientFactory: () => MockClient(
            (r) async => http.Response(
              '{}',
              404,
              headers: {'content-type': 'application/json'},
            ),
          ),
        ),
      );
      expect(
        api.load('https://example.test', 'jwt', account),
        throwsA(isA<PortfolioApiException>()),
      );
    },
  );
  for (final blocked in ['revision', 'permission', 'session', 'linked']) {
    test('$blocked prevents Cash writes', () async {
      var writes = 0;
      final reader = Reader()..authorized = blocked != 'permission';
      final api = CashService(
        reader: reader,
        client: CashClient(
          clientFactory: () => MockClient((r) async {
            if (r.method != 'GET') {
              writes++;
              return http.Response('{}', 200);
            }
            return http.Response(
              jsonEncode(
                snapshotJson(
                  revision: blocked == 'revision' ? 4 : 3,
                  events: blocked == 'linked'
                      ? [
                          {
                            'id': eventId,
                            'type': 'MOVEMENT',
                            'amount': '100',
                            'date': '2026-01-02',
                            'sequence': 1,
                            'orderId': 'linked',
                          },
                        ]
                      : null,
                ),
              ),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );
      final command = cashEventCommand(CashSnapshot(snapshotJson()), {
        'type': 'MOVEMENT',
        'amount': '100',
        'fee': '1',
        'date': '2026-01-02',
      }, eventId: eventId);
      expect(
        api.execute(
          'https://example.test',
          'jwt',
          command,
          () => blocked != 'session',
        ),
        throwsA(isA<CashFailure>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(writes, 0);
    });
  }
  test('mutation success uses one request and exact body, no supplemental Cash writes', () async {
    final sent = <http.Request>[];
    final api = CashService(
      reader: Reader(),
      client: CashClient(
        clientFactory: () => MockClient((r) async {
          sent.add(r);
          return http.Response(
            jsonEncode(snapshotJson(revision: r.method == 'GET' ? 3 : 4)),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    );
    final command = cashEventCommand(CashSnapshot(snapshotJson()), {
      'type': 'MOVEMENT',
      'amount': '0.000000000000000000000000000001',
      'fee': '0',
      'date': '2026-01-02',
    });
    await api.execute('https://example.test', 'jwt', command, () => true);
    expect(sent.map((r) => r.method), ['GET', 'POST']);
    final body = jsonDecode(sent.last.body) as Map;
    expect(
      (body['event'] as Map)['amount'],
      '0.000000000000000000000000000001',
    );
    expect(sent.last.followRedirects, isFalse);
  });
  test('timeout is uncertain and never automatically retried', () async {
    var calls = 0;
    final api = CashClient(
      timeout: const Duration(milliseconds: 5),
      clientFactory: () => MockClient((r) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return http.Response('{}', 200);
      }),
    );
    await expectLater(
      api.send(
        serverUrl: 'https://example.test',
        jwt: 'jwt',
        method: 'POST',
        path: '/api/v1/account/$account/cash/events',
        payload: {},
      ),
      throwsA(isA<CashFailure>().having((e) => e.uncertain, 'uncertain', true)),
    );
    expect(calls, 1);
  });
  for (final stale in [false, true]) {
    test(
      'transfer stays atomic across two accounts and guards target revision stale=$stale',
      () async {
        const target = 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee';
        final sent = <http.Request>[];
        final api = CashService(
          reader: Reader(),
          client: CashClient(
            clientFactory: () => MockClient((r) async {
              sent.add(r);
              if (r.method == 'POST') return http.Response('', 201);
              final isTarget = r.url.path.contains(target);
              return http.Response(
                jsonEncode({
                  ...snapshotJson(
                    revision: isTarget ? (stale ? 6 : 5) : 3,
                    currency: isTarget ? 'USD' : 'EUR',
                  ),
                  'accountId': isTarget ? target : account,
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          ),
        );
        final command = CashCommand(
          method: 'POST',
          path: '/api/v1/account/transfer-balance',
          payload: {
            'accountIdFrom': account,
            'accountIdTo': target,
            'balance': 100,
            'cashRevisions': {account: 3, target: 5},
          },
          label: 'Transfer balance',
          accounts: {account: 3, target: 5},
          currencies: {account: 'EUR', target: 'USD'},
          allowEmpty: true,
        );
        if (stale) {
          await expectLater(
            api.execute('https://example.test', 'jwt', command, () => true),
            throwsA(isA<CashFailure>()),
          );
          expect(sent.where((r) => r.method == 'POST'), isEmpty);
        } else {
          await api.execute('https://example.test', 'jwt', command, () => true);
          expect(sent.map((r) => r.method), ['GET', 'GET', 'POST']);
          final body = jsonDecode(sent.last.body) as Map;
          expect(body['balance'], 100);
          expect(body.containsKey('fee'), false);
          expect(body.containsKey('date'), false);
        }
      },
    );
  }
  test('unknown transport failures after a write remain uncertain', () async {
    final api = CashClient(
      clientFactory: () =>
          MockClient((r) async => throw StateError('interrupted')),
    );
    await expectLater(
      api.send(
        serverUrl: 'https://example.test',
        jwt: 'jwt',
        method: 'POST',
        path: '/api/v1/account/$account/cash/events',
        payload: {},
      ),
      throwsA(isA<CashFailure>().having((e) => e.uncertain, 'uncertain', true)),
    );
  });
  test('complete synthetic prova 2 retains all three activities but only post-activation linked Cash event', () {
    final fixture = jsonDecode(
      File('test/fixtures/legacy_cash_transition.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final snapshot = CashSnapshot(
      Map<String, dynamic>.from(fixture['cashSnapshot'] as Map),
    );
    expect((fixture['legacySequence'] as List).map((v) => v['balance']), [
      '2000',
      '1900',
      '1950',
      '1844',
    ]);
    final activities = fixture['activities'] as List;
    expect(activities.length, 3);
    expect(snapshot.currentBalance, '1745');
    expect(snapshot.events.length, 2);
    expect(snapshot.balances.length, 1);
    expect(
      snapshot.events.where((e) => e.orderId != null).single.orderId,
      activities.last['id'],
    );
    expect(
      snapshot.events.where((e) => e.orderId == activities.first['id']),
      isEmpty,
    );
  });
}
