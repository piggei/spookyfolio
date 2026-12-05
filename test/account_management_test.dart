import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/account_write_client.dart';
import 'package:spookyfolio/account_write_models.dart';
import 'package:spookyfolio/account_management_service.dart';
import 'package:spookyfolio/activity_session_lease.dart';
import 'package:spookyfolio/portfolio_client.dart';

import 'account_test_support.dart';

void main() {
  test('account payload preserves tags and balance by omission, clears optional fields explicitly', () {
    final json = draft.toJson(id: accountId);
    expect(json, {
      'id': accountId,
      'name': 'New account',
      'currency': 'EUR',
      'platformId': null,
      'comment': null,
    });
    expect(json.containsKey('balance'), isFalse);
    expect(json.containsKey('tags'), isFalse);
  });
  for (final value in [
    '-1250.75',
    '0',
    '0.0000000000000000001',
    '1.2345678901234567',
  ]) {
    test('cash balance retains exact representable input $value', () {
      final request = AccountWriteRequest(
        name: 'Account',
        currency: 'EUR',
        platformId: platformId,
        comment: ' note ',
        balance: value,
      );
      expect(request.toJson()['balance'], num.parse(value));
      expect(request.toJson()['comment'], 'note');
    });
  }
  for (final value in [
    'NaN',
    'Infinity',
    '1e-8',
    '1,25',
    '9007199254740993',
    "0.${'0' * 400}1",
  ]) {
    test('invalid or lossy cash input rejected $value', () {
      expect(
        () => AccountWriteRequest(
          name: 'Account',
          currency: 'EUR',
          platformId: null,
          comment: null,
          balance: value,
        ).toJson(),
        throwsFormatException,
      );
    });
  }
  test(
    'malformed or incomplete editable account is never silently cleared',
    () {
      final reader = AccountReader();
      for (final key in ['platformId', 'comment']) {
        final json = Map<String, dynamic>.of(reader.data)..remove(key);
        expect(() => EditableAccount.fromJson(json), throwsFormatException);
      }
      expect(
        () => EditableAccount.fromJson({...reader.data, 'activitiesCount': -1}),
        throwsFormatException,
      );
      expect(
        () => EditableAccount.fromJson({...reader.data, 'balance': double.nan}),
        throwsFormatException,
      );
    },
  );
  test('platform names and currency list are validated and deduplicated', () {
    final options = AccountEditorOptions.fromJson(
      {
        'currencies': ['USD', 'EUR', 'EUR'],
      },
      {
        'platforms': [
          {'id': 'p', 'name': 'Broker'},
        ],
      },
    );
    expect(options.currencies, ['EUR', 'USD']);
    expect(options.platforms.single.name, 'Broker');
    expect(
      () => AccountEditorOptions.fromJson(
        {
          'currencies': ['EUR'],
        },
        {
          'platforms': [
            {'id': 'p', 'name': 'A'},
            {'id': 'p', 'name': 'B'},
          ],
        },
      ),
      throwsFormatException,
    );
  });
  for (final op in ['create', 'update', 'delete']) {
    test('$op needs its own permission, scope and unrestricted view', () {
      expect(writeProfile(operations: [op]).canWriteAccount(op), isTrue);
      expect(writeProfile(operations: []).canWriteAccount(op), isFalse);
      expect(writeProfile(restricted: true).canWriteAccount(op), isFalse);
      expect(
        GhostfolioProfile(
          id: 'u',
          isRestrictedView: false,
          permissions: ['${op}Account'],
        ).canWriteAccount(op),
        isFalse,
      );
      expect(
        GhostfolioProfile(
          id: 'u',
          isRestrictedView: false,
          scopes: ['account:$op'],
        ).canWriteAccount(op),
        isFalse,
      );
    });
  }
  test(
    'service checks fresh permissions and never writes when revoked',
    () async {
      final reader = AccountReader()..profile = writeProfile(operations: []);
      final writer = AccountWriter(reader);
      final service = management(reader, writer);
      await expectLater(
        service.create(
          serverUrl: server,
          jwt: 'jwt',
          request: draft,
          isSessionValid: () => true,
        ),
        throwsA(isA<AccountWriteException>()),
      );
      expect(writer.writes, 0);
    },
  );
  test('invalidated session during authorization cannot mutate', () async {
    final reader = AccountReader()..pendingProfile = Completer();
    final writer = AccountWriter(reader);
    final lease = ActivitySessionLease();
    final future = management(reader, writer).create(
      serverUrl: server,
      jwt: 'jwt',
      request: draft,
      isSessionValid: () => lease.isValid,
    );
    lease.invalidate();
    reader.pendingProfile!.complete(writeProfile());
    await expectLater(future, throwsA(isA<AccountSessionExpiredException>()));
    expect(writer.writes, 0);
  });
  test('invalidated session during fresh detail check cannot mutate', () async {
    final reader = AccountReader();
    final base = original(reader);
    reader.pendingAccount = Completer();
    final writer = AccountWriter(reader);
    final lease = ActivitySessionLease();
    final future = management(reader, writer).update(
      serverUrl: server,
      jwt: 'jwt',
      original: base,
      request: draft,
      isSessionValid: () => lease.isValid,
    );
    await Future<void>.delayed(Duration.zero);
    lease.invalidate();
    reader.pendingAccount!.complete(reader.data);
    await expectLater(future, throwsA(isA<AccountSessionExpiredException>()));
    expect(writer.writes, 0);
  });
  test(
    'update sends explicit clears and no implicit cash checkpoint or tags',
    () async {
      final reader = AccountReader()..data['platformId'] = platformId;
      final writer = AccountWriter(reader);
      final base = original(reader);
      await management(reader, writer).update(
        serverUrl: server,
        jwt: 'jwt',
        original: base,
        request: draft,
        isSessionValid: () => true,
      );
      expect(writer.updates, 1);
      expect(writer.payload!['platformId'], isNull);
      expect(writer.payload!['comment'], isNull);
      expect(writer.payload!.containsKey('balance'), isFalse);
      expect(writer.payload!.containsKey('tags'), isFalse);
    },
  );
  test('concurrent metadata change blocks stale account update', () async {
    final reader = AccountReader();
    final base = original(reader);
    reader.data['name'] = 'Changed elsewhere';
    final writer = AccountWriter(reader);
    await expectLater(
      management(reader, writer).update(
        serverUrl: server,
        jwt: 'jwt',
        original: base,
        request: draft,
        isSessionValid: () => true,
      ),
      throwsA(isA<AccountWriteException>()),
    );
    expect(writer.writes, 0);
  });
  test(
    'explicit cash change cannot overwrite a concurrently changed balance',
    () async {
      final reader = AccountReader();
      final base = original(reader);
      reader.data['balance'] = 42;
      final writer = AccountWriter(reader);
      await expectLater(
        management(reader, writer).update(
          serverUrl: server,
          jwt: 'jwt',
          original: base,
          request: const AccountWriteRequest(
            name: 'Brokerage',
            currency: 'EUR',
            platformId: null,
            comment: 'Original notes',
            balance: '1',
          ),
          isSessionValid: () => true,
        ),
        throwsA(isA<AccountWriteException>()),
      );
      expect(writer.writes, 0);
    },
  );
  for (final count in [1, 3, null]) {
    test('fresh linked activity count $count prevents DELETE', () async {
      final reader = AccountReader();
      final base = original(reader);
      reader.data['activitiesCount'] = count;
      final writer = AccountWriter(reader);
      await expectLater(
        management(reader, writer).delete(
          serverUrl: server,
          jwt: 'jwt',
          original: base,
          isSessionValid: () => true,
        ),
        throwsA(
          count == null
              ? isA<AccountWriteException>()
              : isA<AccountHasActivitiesException>(),
        ),
      );
      expect(writer.deletes, 0);
    });
  }
  test('empty account DELETE is independent of UPDATE authorization', () async {
    final reader = AccountReader()
      ..profile = writeProfile(operations: ['delete']);
    final writer = AccountWriter(reader);
    expect(
      await management(reader, writer).delete(
        serverUrl: server,
        jwt: 'jwt',
        original: original(reader),
        isSessionValid: () => true,
      ),
      accountId,
    );
    expect(writer.deletes, 1);
  });
  test('403 deletion refusal is not falsely labelled as confirmed linked activities', () async {
    final reader = AccountReader();
    final writer = AccountWriter(reader)
      ..error = const AccountWriteException('Forbidden', statusCode: 403);
    await expectLater(
      management(reader, writer).delete(
        serverUrl: server,
        jwt: 'jwt',
        original: original(reader),
        isSessionValid: () => true,
      ),
      throwsA(
        isA<AccountWriteException>().having(
          (e) => e.message,
          'message',
          contains('permissions'),
        ),
      ),
    );
    expect(writer.deletes, 1);
  });
  test(
    'unexpected returned identity is an uncertain outcome, never retried',
    () async {
      final reader = AccountReader();
      final writer = AccountWriter(reader)..responseId = newAccountId;
      await expectLater(
        management(reader, writer).update(
          serverUrl: server,
          jwt: 'jwt',
          original: original(reader),
          request: draft,
          isSessionValid: () => true,
        ),
        throwsA(isA<AccountWriteOutcomeUnknownException>()),
      );
      expect(writer.updates, 1);
    },
  );
  test('POST PUT DELETE use account endpoints and one bearer authenticated request each', () async {
    final seen = <http.Request>[];
    final writer = AccountWriteClient(
      clientFactory: () => MockClient((request) async {
        seen.add(request);
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer jwt');
        return http.Response(
          jsonEncode({'id': accountId}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await writer.create(serverUrl: server, jwt: 'jwt', payload: draft.toJson());
    await writer.update(
      serverUrl: server,
      jwt: 'jwt',
      accountId: accountId,
      payload: draft.toJson(id: accountId),
    );
    await writer.delete(serverUrl: server, jwt: 'jwt', accountId: accountId);
    expect(seen.map((r) => r.method), ['POST', 'PUT', 'DELETE']);
    expect(seen.first.url.path, '/api/v1/accounts');
    expect(seen.last.url.path, '/api/v1/accounts/$accountId');
    expect(jsonDecode(seen.last.body), isEmpty);
  });
  for (final response in [
    http.Response('bad', 200, headers: {'content-type': 'application/json'}),
    http.Response('', 204),
    http.Response('{}', 500, headers: {'content-type': 'application/json'}),
  ]) {
    test(
      'unverifiable or server-failed response ${response.statusCode} is uncertain without retry',
      () async {
        var calls = 0;
        final writer = AccountWriteClient(
          clientFactory: () => MockClient((r) async {
            calls++;
            return response;
          }),
        );
        await expectLater(
          writer.create(serverUrl: server, jwt: 'jwt', payload: draft.toJson()),
          throwsA(isA<AccountWriteOutcomeUnknownException>()),
        );
        expect(calls, 1);
      },
    );
  }
  test('timeout is uncertain and cannot automatically resubmit', () async {
    var calls = 0;
    final pending = Completer<http.Response>();
    final writer = AccountWriteClient(
      timeout: const Duration(milliseconds: 2),
      clientFactory: () => MockClient((r) {
        calls++;
        return pending.future;
      }),
    );
    await expectLater(
      writer.create(serverUrl: server, jwt: 'jwt', payload: draft.toJson()),
      throwsA(isA<AccountWriteOutcomeUnknownException>()),
    );
    expect(calls, 1);
    pending.complete(http.Response('{}', 200));
  });
  test('invalid identifiers and token cannot initiate a mutation', () async {
    var calls = 0;
    final writer = AccountWriteClient(
      clientFactory: () => MockClient((r) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    await expectLater(
      writer.delete(serverUrl: server, jwt: 'jwt', accountId: '../wrong'),
      throwsFormatException,
    );
    await expectLater(
      writer.create(
        serverUrl: server,
        jwt: 'jwt\nother',
        payload: draft.toJson(),
      ),
      throwsFormatException,
    );
    expect(calls, 0);
  });
  test(
    'reader fetches complete account fields and server-owned options',
    () async {
      final paths = <String>[];
      final client = PortfolioClient(
        clientFactory: () => MockClient((r) async {
          paths.add(r.url.path);
          final Object body = r.url.path.endsWith('/info')
              ? {
                  'currencies': ['EUR'],
                }
              : r.url.path.endsWith('/platforms')
              ? {'platforms': []}
              : AccountReader().data;
          return http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      expect(
        (await client.getAccountEditorOptions(
          serverUrl: server,
          jwt: 'jwt',
        )).currencies,
        ['EUR'],
      );
      expect(
        (await client.getEditableAccountJson(
          serverUrl: server,
          jwt: 'jwt',
          accountId: accountId,
        ))['comment'],
        'Original notes',
      );
      expect(
        paths,
        containsAll([
          '/api/v1/info',
          '/api/v1/platforms',
          '/api/v1/accounts/$accountId',
        ]),
      );
    },
  );
  test('concurrent balance change blocks deletion of cash history', () async {
    final reader = AccountReader();
    final base = original(reader);
    reader.data['balance'] = 42;
    final writer = AccountWriter(reader);
    await expectLater(
      management(reader, writer).delete(
        serverUrl: server,
        jwt: 'jwt',
        original: base,
        isSessionValid: () => true,
      ),
      throwsA(isA<AccountWriteException>()),
    );
    expect(writer.writes, 0);
  });
  for (final balanceChange in [false, true]) {
    test(
      'managed NG Cash rejects unsupported currency/balance change balance=$balanceChange',
      () async {
        final reader = AccountReader()
          ..data['cashManagement'] = {
            'defaultUpdateCash': true,
            'includeCashInPortfolio': true,
            'openingDate': '2026-01-01',
          };
        final writer = AccountWriter(reader);
        final request = AccountWriteRequest(
          name: 'Brokerage',
          currency: balanceChange ? 'EUR' : 'USD',
          platformId: null,
          comment: 'Original notes',
          balance: balanceChange ? '42' : null,
        );
        await expectLater(
          management(reader, writer).update(
            serverUrl: server,
            jwt: 'jwt',
            original: original(reader),
            request: request,
            isSessionValid: () => true,
          ),
          throwsA(
            isA<AccountWriteException>().having(
              (e) => e.message,
              'message',
              contains('reconciliation'),
            ),
          ),
        );
        expect(writer.writes, 0);
      },
    );
  }
  test(
    'managed NG account metadata update preserves Cash settings and balance',
    () async {
      final reader = AccountReader()
        ..data['cashManagement'] = {'defaultUpdateCash': true};
      final writer = AccountWriter(reader);
      await management(reader, writer).update(
        serverUrl: server,
        jwt: 'jwt',
        original: original(reader),
        request: draft,
        isSessionValid: () => true,
      );
      expect(writer.updates, 1);
      expect(writer.payload!.containsKey('cashManagement'), isFalse);
      expect(writer.payload!.containsKey('balance'), isFalse);
    },
  );
  test(
    'NG referenced-account conflict preserves backend explanation',
    () async {
      final reader = AccountReader();
      final writer = AccountWriter(reader)
        ..error = const AccountWriteException(
          'Account is still referenced by a cash transfer',
          statusCode: 409,
        );
      await expectLater(
        management(reader, writer).delete(
          serverUrl: server,
          jwt: 'jwt',
          original: original(reader),
          isSessionValid: () => true,
        ),
        throwsA(
          isA<AccountWriteException>().having(
            (e) => e.message,
            'message',
            contains('cash transfer'),
          ),
        ),
      );
      expect(writer.deletes, 1);
    },
  );
  test(
    'empty platform ID cannot reach an incompatible dropdown or clear a link',
    () {
      final reader = AccountReader();
      expect(
        () => EditableAccount.fromJson({...reader.data, 'platformId': ''}),
        throwsFormatException,
      );
    },
  );
  for (final currency in ['GBp', 'ZAc', 'ILA', 'USX']) {
    test(
      'derived account currency $currency retains its exact unit and case',
      () {
        final request = AccountWriteRequest(
          name: 'Account',
          currency: currency,
          platformId: null,
          comment: null,
          balance: '100',
        );
        expect(request.toJson()['currency'], currency);
        expect(request.toJson()['balance'], 100);
      },
    );
  }
  test('realistic info currencies preserve derived units without rejecting the catalog', () {
    final options = AccountEditorOptions.fromJson(
      {
        'currencies': [
          'EUR',
          'GBP',
          'GBp',
          'ILS',
          'ILA',
          'ZAR',
          'ZAc',
          'USD',
          'USX',
          'CUSTOM',
        ],
      },
      {'platforms': []},
    );
    expect(
      options.currencies,
      containsAll(['GBP', 'GBp', 'ZAR', 'ZAc', 'ILA', 'USX']),
    );
    expect(options.currencies, isNot(contains('CUSTOM')));
  });
}
