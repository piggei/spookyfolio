import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/activity_write_models.dart';

void main() {
  const account = '11111111-2222-4333-8444-555555555555';
  test('standard balance read preserves authoritative sparse dates and never invents activity days', () async {
    final requests = <http.Request>[];
    final client = PortfolioClient(
      clientFactory: () => MockClient((request) async {
        requests.add(request);
        expect(request.url.path, '/api/v1/accounts/$account/balances');
        return http.Response(
          jsonEncode({
            'balances': [
              {
                'id': 'record',
                'accountId': account,
                'date': '2026-11-21T00:00:00.000Z',
                'value': 123.456789,
                'valueInBaseCurrency': 123.456789,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final result = await client.getAccountBalances(
      serverUrl: 'https://example.test',
      jwt: 'jwt',
      accountId: account,
    );
    expect(result.balances, hasLength(1));
    expect(result.balances.single.date, DateTime.utc(2026, 11, 21));
    expect(result.balances.single.value, 123.456789);
    expect(requests.map((r) => r.method), ['GET']);
  });
  for (final flag in [null, false, true]) {
    test(
      'standard CREATE sends only the selected balance-update flag $flag without rounding financial input',
      () {
        final request = ActivityWriteRequest(
          type: 'BUY',
          date: '2026-12-03',
          currency: 'EUR',
          symbol: 'ETF',
          dataSource: 'YAHOO',
          quantity: '3.123456789',
          unitPrice: '99.123456789',
          fee: '1.123456789',
          accountId: account,
          updateAccountBalance: flag,
        );
        final payload = request.toCreateJson();
        expect(payload.containsKey('updateAccountBalance'), flag != null);
        if (flag != null) expect(payload['updateAccountBalance'], flag);
        expect(payload['quantity'], 3.123456789);
        expect(payload['unitPrice'], 99.123456789);
        expect(payload['fee'], 1.123456789);
      },
    );
  }
}
