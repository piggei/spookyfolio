import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/balance_management_service.dart';
import 'package:spookyfolio/balance_write_models.dart';
import 'package:spookyfolio/cash_client.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'balance_test_support.dart' as f;

Future<BalanceContext> context(
  f.Backend b, {
  bool ng = false,
  bool Function()? valid,
}) => b.service.load(
  server: 'https://example.test',
  jwt: 'jwt',
  accountId: f.id,
  isGhostfolioNg: ng,
  isCurrent: valid ?? () => true,
);
Future<void> save(
  f.Backend b,
  BalanceContext c, {
  String day = '2026-01-01',
  String value = '20',
  bool ng = false,
  bool Function()? valid,
  PortfolioAccountBalance? original,
}) => b.service.execute(
  server: 'https://example.test',
  jwt: 'jwt',
  reviewed: c,
  isGhostfolioNg: ng,
  isCurrent: valid ?? () => true,
  date: day,
  original: original ?? c.onDate(day),
  request: BalanceWriteRequest(
    date: day,
    balance: value,
    currency: c.account.currency,
  ),
);
void main() {
  for (final value in [
    '0',
    '-0',
    '12.50',
    '-12.5',
    '0.000000001',
    '-0.000000001',
    '9007199254740992',
  ]) {
    test('numeric balance preserves safe decimal $value', () {
      final p = BalanceWriteRequest(
        date: '2026-01-02',
        balance: value,
        currency: 'GBp',
      ).toJson(now: DateTime(2026, 1, 2));
      expect(p.keys.toSet(), {'date', 'balance'});
      expect(p['balance'], num.parse(value));
    });
  }
  for (final value in [
    '',
    'NaN',
    'Infinity',
    '1e-8',
    '01',
    '1,2',
    '0.10000000000000001',
    '9007199254740993',
    '0.${'0' * 330}1',
  ]) {
    test(
      'numeric balance rejects unavailable malformed or lossy $value',
      () => expect(
        () => BalanceWriteRequest(
          date: '2026-01-02',
          balance: value,
          currency: 'EUR',
        ).toJson(now: DateTime(2026, 1, 2)),
        throwsFormatException,
      ),
    );
  }
  test(
    'civil dates and UTC midnight round trip unchanged across time zones',
    () {
      expect(
        balanceDay(DateTime.parse('2026-03-29T00:00:00.000Z')),
        '2026-03-29',
      );
      expect(balanceDay(DateTime(2026, 3, 29)), '2026-03-29');
      expect(
        BalanceWriteRequest(
          date: '2026-03-29',
          balance: '0',
          currency: 'EUR',
        ).toJson(now: DateTime(2026, 3, 29, 0, 1))['date'],
        '2026-03-29',
      );
      expect(
        () => balanceDay(DateTime.parse('2026-03-29T00:00:00+02:00')),
        throwsFormatException,
      );
    },
  );
  for (final day in [
    '2025-02-29',
    '2026-13-01',
    '2026-01-32',
    '2026-1-2',
    '2026-01-02T00:00:00Z',
    '3000-01-01',
    '0099-01-01',
  ]) {
    test(
      'invalid future or unrepresentable balance day $day',
      () => expect(
        () => BalanceWriteRequest(
          date: day,
          balance: '0',
          currency: 'EUR',
        ).toJson(now: DateTime(2026, 1, 2)),
        throwsFormatException,
      ),
    );
  }
  for (final ng in [false, true]) {
    test(
      'CREATE and same-day EDIT preserve currency notes absolute value NG=$ng',
      () async {
        final b = f.Backend();
        b.reader.data['currency'] = 'GBp';
        final c = await context(b, ng: ng);
        await save(b, c, ng: ng);
        expect(b.writes.single.method, 'POST');
        expect(b.writes.single.url.path, '/api/v1/accounts/${f.id}/balances');
        expect(jsonDecode(b.writes.single.body), {
          'date': '2026-01-01',
          'balance': 20,
        });
        expect(b.reader.rows.first['comment'], 'Keep note');
        expect(
          b.reader.data['balance'],
          100,
        ); // Older record never becomes current by client arithmetic.
        final next = await context(b, ng: ng);
        await save(b, next, day: '2026-01-03', value: '-2.125', ng: ng);
        expect(b.reader.rows.length, 3);
        expect(b.writes.last.method, 'POST');
        if (!ng) expect(b.reads, isEmpty);
      },
    );
    test('DELETE is independent of save permission NG=$ng', () async {
      final b = f.Backend();
      b.reader.balanceProfile = f.profile(save: false);
      final c = await context(b, ng: ng);
      await b.service.execute(
        server: 'https://example.test',
        jwt: 'jwt',
        reviewed: c,
        isGhostfolioNg: ng,
        isCurrent: () => true,
        date: '2026-01-01',
        original: c.onDate('2026-01-01'),
        delete: true,
      );
      expect(b.writes.single.method, 'DELETE');
      expect(
        b.writes.single.url.path,
        '/api/v1/accounts/${f.id}/balances/${f.firstId}',
      );
      expect(b.writes.single.body, '');
    });
  }
  test('CREATE duplicate must be reviewed explicitly rather than passing null original', () async {
    final b = f.Backend();
    final c = await context(b);
    await expectLater(
      b.service.execute(
        server: 'https://example.test',
        jwt: 'jwt',
        reviewed: c,
        isGhostfolioNg: false,
        isCurrent: () => true,
        date: '2026-01-01',
        original: null,
        request: const BalanceWriteRequest(
          date: '2026-01-01',
          balance: '20',
          currency: 'EUR',
        ),
      ),
      throwsA(isA<BalanceFailure>()),
    );
    expect(b.writes, isEmpty);
  });
  for (final change in [
    'insert',
    'delete',
    'value',
    'comment',
    'currency',
    'managed',
    'permission',
    'identity',
  ]) {
    test(
      'fresh preflight blocks concurrent $change without mutation',
      () async {
        final b = f.Backend();
        final c = await context(b, ng: true);
        var day = '2026-01-01';
        switch (change) {
          case 'insert':
            day = '2026-01-03';
            b.reader.rows.add(
              f.row('bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee', day, 30),
            );
          case 'delete':
            b.reader.rows.removeAt(0);
          case 'value':
            b.reader.rows.first['value'] = 999;
          case 'comment':
            b.reader.rows.first['comment'] = 'Changed';
          case 'currency':
            b.reader.data['currency'] = 'USD';
          case 'managed':
            b.reader.managed = true;
            b.cashRevision = 3;
          case 'permission':
            b.reader.balanceProfile = f.profile(save: false);
          case 'identity':
            b.reader.balanceProfile = f.profile(owner: 'another');
        }
        await expectLater(
          save(b, c, day: day, ng: true),
          throwsA(isA<BalanceFailure>()),
        );
        expect(b.writes, isEmpty);
      },
    );
  }
  for (final scopes in [
    <String>[],
    ['account:read', 'portfolio:read:values'],
    ['account:update', 'portfolio:read:values'],
    ['account:read', 'account:update'],
  ]) {
    test(
      'write requires independent balance permission and all scopes $scopes',
      () async {
        final b = f.Backend();
        final c = await context(b);
        b.reader.balanceProfile = f.profile(scopes: scopes);
        await expectLater(save(b, c), throwsA(isA<BalanceFailure>()));
        expect(b.writes, isEmpty);
      },
    );
  }
  test(
    'restricted profile and unknown original values cannot mutate',
    () async {
      final b = f.Backend();
      final c = await context(b);
      b.reader.balanceProfile = f.profile(restricted: true);
      await expectLater(save(b, c), throwsA(isA<BalanceFailure>()));
      expect(b.writes, isEmpty);
      b.reader.balanceProfile = f.profile();
      b.reader.rows.first['value'] = null;
      final unreadable = await context(b);
      await expectLater(save(b, unreadable), throwsA(isA<BalanceFailure>()));
      expect(b.writes, isEmpty);
    },
  );
  for (final status in [403, 500]) {
    test('NG mode error $status is never assumed to be legacy', () async {
      final b = f.Backend()..cashStatus = status;
      await expectLater(context(b, ng: true), throwsA(isA<CashFailure>()));
      expect(b.writes, isEmpty);
    });
  }
  test('older NG missing Cash endpoint remains compatible for verified legacy accounts', () async {
    final b = f.Backend()..cashStatus = 404;
    final c = await context(b, ng: true);
    expect(c.managedCash, isFalse);
    await save(b, c, ng: true);
    expect(b.writes.length, 1);
  });
  test(
    'managed NG without metadata is detected through persisted revision',
    () async {
      final b = f.Backend()..cashRevision = 3;
      final c = await context(b, ng: true);
      expect(c.managedCash, isTrue);
      await expectLater(save(b, c, ng: true), throwsA(isA<BalanceFailure>()));
      expect(b.writes, isEmpty);
    },
  );
  for (final kind in [
    'duplicate-date',
    'other-account',
    'duplicate-id',
    'nonnormal-day',
  ]) {
    test('incompatible daily balance identity $kind blocks writes', () async {
      final b = f.Backend();
      switch (kind) {
        case 'duplicate-date':
          b.reader.rows.add(
            f.row('bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee', '2026-01-01', 2),
          );
        case 'other-account':
          b.reader.rows.first['accountId'] =
              'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee';
        case 'duplicate-id':
          b.reader.rows.last['id'] = f.firstId;
        case 'nonnormal-day':
          b.reader.rows.first['date'] = '2026-01-01T01:00:00Z';
      }
      await expectLater(
        context(b),
        throwsA(anyOf(isA<BalanceFailure>(), isA<FormatException>())),
      );
      expect(b.writes, isEmpty);
    });
  }
  test(
    'date cannot move and currency cannot be substituted in a reviewed request',
    () async {
      final b = f.Backend();
      final c = await context(b);
      await expectLater(
        b.service.execute(
          server: 'https://example.test',
          jwt: 'jwt',
          reviewed: c,
          isGhostfolioNg: false,
          isCurrent: () => true,
          date: '2026-01-01',
          original: c.onDate('2026-01-01'),
          request: const BalanceWriteRequest(
            date: '2026-01-02',
            balance: '1',
            currency: 'USD',
          ),
        ),
        throwsA(isA<BalanceFailure>()),
      );
      expect(b.writes, isEmpty);
    },
  );
  for (final status in [403, 409, 500]) {
    test('server refusal status $status is never retried', () async {
      final b = f.Backend()..refusal = status;
      final c = await context(b);
      await expectLater(
        save(b, c),
        throwsA(
          isA<BalanceFailure>().having(
            (e) => e.uncertain,
            'uncertain',
            status >= 500,
          ),
        ),
      );
      expect(b.writes.length, 1);
    });
  }
  test(
    'unverifiable success and mutated response identity are uncertain',
    () async {
      for (final alter in <Map<String, dynamic> Function(Map<String, dynamic>)>[
        (r) => {...r, 'id': 'wrong'},
        (r) => {...r, 'date': '2026-01-02T00:00:00Z'},
        (r) => {...r, 'value': 999},
        (r) => {...r, 'comment': 'Changed unexpectedly'},
      ]) {
        final b = f.Backend()..alterAck = alter;
        final c = await context(b);
        await expectLater(
          save(b, c),
          throwsA(
            isA<BalanceFailure>().having((e) => e.uncertain, 'uncertain', true),
          ),
        );
        expect(b.writes.length, 1);
      }
    },
  );
  test('timeout after POST remains uncertain with one request', () async {
    final b = f.Backend();
    final c = await context(b);
    var calls = 0;
    final transport = CashClient(
      timeout: const Duration(milliseconds: 5),
      clientFactory: () => MockClient((r) {
        calls++;
        return Completer<http.Response>().future;
      }),
    );
    final service = BalanceManagementService(
      reader: b.reader,
      transport: transport,
      cashService: b.cashService,
    );
    await expectLater(
      service.execute(
        server: 'https://example.test',
        jwt: 'jwt',
        reviewed: c,
        isGhostfolioNg: false,
        isCurrent: () => true,
        date: '2026-01-01',
        original: c.onDate('2026-01-01'),
        request: const BalanceWriteRequest(
          date: '2026-01-01',
          balance: '20',
          currency: 'EUR',
        ),
      ),
      throwsA(
        isA<BalanceFailure>().having((e) => e.uncertain, 'uncertain', true),
      ),
    );
    expect(calls, 1);
  });
  test(
    'session change during a preflight read sends no financial request',
    () async {
      final b = f.Backend();
      final c = await context(b);
      var valid = true;
      b.reader.pendingBalances = Completer<PortfolioAccountBalances>();
      final result = save(b, c, valid: () => valid);
      await Future<void>.delayed(Duration.zero);
      valid = false;
      b.reader.pendingBalances!.complete(const PortfolioAccountBalances([]));
      await expectLater(result, throwsA(isA<BalanceFailure>()));
      expect(b.writes, isEmpty);
    },
  );
}
