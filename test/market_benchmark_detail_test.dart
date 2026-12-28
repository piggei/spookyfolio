import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/markets_models.dart';
import 'package:spookyfolio/portfolio_client.dart';

Map<String, dynamic> asset({
  String? currency,
  List<Map<String, Object?>>? quotes,
}) => {
  'assetProfile': {
    'name': 'S&P 500',
    'symbol': '^GSPC',
    'dataSource': 'YAHOO',
    'currency': ?currency,
  },
  'marketData':
      quotes ??
      [
        {'date': '2026-12-28T00:00:00.000Z', 'marketPrice': 6234.56789},
        {'date': '2026-12-24T00:00:00.000Z', 'marketPrice': 6100.12345},
        {'date': '2026-12-25T00:00:00.000Z', 'marketPrice': 6300.25},
      ],
  'splits': [],
};

MarketBenchmarkDetail parse(Map<String, dynamic> json) =>
    MarketBenchmarkDetail.fromJson(
      json,
      expectedDataSource: 'YAHOO',
      expectedSymbol: '^GSPC',
    );

void main() {
  test('quotes are sorted without losing numeric precision', () {
    final detail = parse(asset());

    expect(detail.quotes, hasLength(3));
    expect(detail.quotes.first.date, DateTime.utc(2026, 12, 24));
    expect(detail.latest!.date, DateTime.utc(2026, 12, 28));
    expect(detail.latest!.price, 6234.56789);
    expect(detail.minimum, 6100.12345);
    expect(detail.maximum, 6300.25);
  });

  test('index has no invented currency', () {
    expect(parse(asset()).currency, isNull);
    expect(parse(asset(currency: 'EUR')).currency, 'EUR');
  });

  test('civil quote dates retain the reported day', () {
    final detail = parse(
      asset(
        quotes: [
          {'date': '2026-12-28T23:00:00-05:00', 'marketPrice': 120},
        ],
      ),
    );

    expect(detail.latest!.date, DateTime.utc(2026, 12, 28));
  });

  test('empty history does not invent quotations', () {
    final detail = parse(asset(quotes: []));

    expect(detail.quotes, isEmpty);
    expect(detail.latest, isNull);
    expect(detail.minimum, isNull);
    expect(detail.maximum, isNull);
  });

  test('zero and negative quotations are preserved', () {
    final detail = parse(
      asset(
        quotes: [
          {'date': '2026-12-24', 'marketPrice': -5.25},
          {'date': '2026-12-25', 'marketPrice': 0},
        ],
      ),
    );

    expect(detail.minimum, -5.25);
    expect(detail.maximum, 0);
    expect(detail.latest!.price, 0);
  });

  test('identical duplicate observations are deduplicated', () {
    final detail = parse(
      asset(
        quotes: [
          {'date': '2026-12-24', 'marketPrice': 100},
          {'date': '2026-12-24', 'marketPrice': 100},
        ],
      ),
    );

    expect(detail.quotes, hasLength(1));
  });

  test('conflicting duplicate observations are rejected', () {
    expect(
      () => parse(
        asset(
          quotes: [
            {'date': '2026-12-24', 'marketPrice': 100},
            {'date': '2026-12-24', 'marketPrice': 101},
          ],
        ),
      ),
      throwsFormatException,
    );
  });

  test('invalid dates are rejected rather than normalized', () {
    expect(
      () => parse(
        asset(
          quotes: [
            {'date': '2026-02-30', 'marketPrice': 100},
          ],
        ),
      ),
      throwsFormatException,
    );
  });

  test('missing and nonfinite prices are rejected', () {
    for (final value in [null, '123', double.nan, double.infinity]) {
      expect(
        () => parse(
          asset(
            quotes: [
              {'date': '2026-12-24', 'marketPrice': value},
            ],
          ),
        ),
        throwsFormatException,
      );
    }
  });

  test('unexpected benchmark identity is rejected', () {
    final json = asset();

    json['assetProfile']['symbol'] = 'OTHER';

    expect(() => parse(json), throwsFormatException);
  });

  test('missing history is distinct from an empty history', () {
    final json = asset()..remove('marketData');

    expect(() => parse(json), throwsFormatException);
  });

  test('detail uses authenticated asset endpoint without filters', () async {
    final requests = <http.Request>[];

    final client = PortfolioClient(
      clientFactory: () => MockClient((request) async {
        requests.add(request);

        return http.Response(
          jsonEncode(asset()),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final detail = await client.getMarketBenchmarkDetail(
      serverUrl: 'https://example.test',
      jwt: 'jwt',
      dataSource: 'YAHOO',
      symbol: '^GSPC',
    );

    expect(detail.symbol, '^GSPC');
    expect(requests, hasLength(1));

    final request = requests.single;

    expect(request.method, 'GET');
    expect(request.url.host, 'example.test');
    expect(request.url.pathSegments, ['api', 'v1', 'asset', 'YAHOO', '^GSPC']);
    expect(request.url.queryParameters, isEmpty);
    expect(request.headers['authorization'], 'Bearer jwt');
  });

  for (final status in [401, 403, 404, 503]) {
    test('detail preserves HTTP failure $status', () async {
      final client = PortfolioClient(
        clientFactory: () => MockClient((_) async => http.Response('', status)),
      );

      await expectLater(
        client.getMarketBenchmarkDetail(
          serverUrl: 'https://example.test',
          jwt: 'jwt',
          dataSource: 'YAHOO',
          symbol: '^GSPC',
        ),
        throwsA(
          isA<PortfolioApiException>().having(
            (error) => error.statusCode,
            'statusCode',
            status,
          ),
        ),
      );
    });
  }

  test('invalid identifiers cannot escape the asset endpoint', () async {
    var requests = 0;

    final client = PortfolioClient(
      clientFactory: () => MockClient((_) async {
        requests++;
        return http.Response('', 500);
      }),
    );

    for (final symbol in ['', '.', '..', 'a/b', 'a?b', 'a#b', '%2F']) {
      await expectLater(
        client.getMarketBenchmarkDetail(
          serverUrl: 'https://example.test',
          jwt: 'jwt',
          dataSource: 'YAHOO',
          symbol: symbol,
        ),
        throwsFormatException,
      );
    }

    expect(requests, 0);
  });
}
