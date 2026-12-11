import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spookyfolio/financial_read_context.dart';
import 'package:spookyfolio/portfolio_client.dart';
import 'package:spookyfolio/portfolio_pnl_models.dart';
import 'package:spookyfolio/portfolio_pnl_service.dart';

void main() {
  final date = DateTime.utc(2024, 3, 15);
  final period = PnlPeriod(date, date);

  test('calendar POST is an unfiltered authenticated read with server percent units', () async {
    final client = PortfolioClient(
      clientFactory: () => MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v2/portfolio/performance/calendar');
        expect(request.url.queryParameters, isEmpty);
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer test-jwt');
        expect(jsonDecode(request.body), {
          'periods': [period.toJson()],
        });
        return http.Response(
          jsonEncode([
            {...period.toJson(), 'percentage': 0.75},
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final result = await client.getCalendarPercentages(
      serverUrl: 'https://example.test',
      jwt: 'test-jwt',
      periods: [period],
    );
    expect(result[period], 0.75);
  });

  test(
    'daily NAV POST uses exact range and validates currency and identity',
    () async {
      final body = {
        ...period.toJson(),
        'userId': 'user',
        'baseCurrency': 'EUR',
        'days': [
          {
            'date': pnlKey(date),
            'pnl': {'status': 'available', 'dailyPnl': '18.05'},
          },
        ],
      };
      final client = PortfolioClient(
        clientFactory: () => MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v2/portfolio/performance/daily');
          expect(request.url.queryParameters, isEmpty);
          expect(request.followRedirects, isFalse);
          expect(request.headers['authorization'], 'Bearer test-jwt');
          expect(jsonDecode(request.body), period.toJson());
          return http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      expect(
        (await client.getDailyPnl(
          serverUrl: 'https://example.test',
          jwt: 'test-jwt',
          period: period,
          userId: 'user',
          currency: 'EUR',
        ))?[date],
        18.05,
      );
      expect(
        () => parseDailyPnl(
          {
            ...body,
            'days': [...(body['days'] as List), ...(body['days'] as List)],
          },
          period,
          userId: 'user',
          currency: 'EUR',
        ),
        throwsFormatException,
      );
      expect(
        () => parseDailyPnl(
          {
            ...body,
            'days': [
              {
                'date': '2024-03-16',
                'pnl': {'status': 'available', 'dailyPnl': '1'},
              },
            ],
          },
          period,
          userId: 'user',
          currency: 'EUR',
        ),
        throwsFormatException,
      );
      expect(
        () => parseDailyPnl(body, period, userId: 'other', currency: 'EUR'),
        throwsFormatException,
      );
      expect(
        () => parseDailyPnl(body, period, userId: 'user', currency: 'USD'),
        throwsFormatException,
      );
      expect(
        parseDailyPnl(
          {
            ...body,
            'days': [
              {
                'date': pnlKey(date),
                'pnl': {'status': 'unavailable', 'dailyPnl': null},
              },
            ],
          },
          period,
          userId: 'user',
          currency: 'EUR',
        )?[date],
        isNull,
      );
      expect(
        () => parseDailyPnl(
          {
            ...body,
            'days': [
              {
                'date': pnlKey(date),
                'pnl': {'status': 'available', 'dailyPnl': 'NaN'},
              },
            ],
          },
          period,
          userId: 'user',
          currency: 'EUR',
        ),
        throwsFormatException,
      );
    },
  );

  test('unexpected or duplicate calendar periods are rejected', () {
    final next = PnlPeriod(
      date.add(const Duration(days: 1)),
      date.add(const Duration(days: 1)),
    );
    expect(
      () => parsePnlPercentages([next.toJson()], [period]),
      throwsFormatException,
    );
    expect(
      () => parsePnlPercentages(
        [period.toJson(), period.toJson()],
        [period, next],
      ),
      throwsFormatException,
    );
    expect(
      () => parsePnlPercentages(
        [
          {...period.toJson(), 'percentage': '0.75'},
        ],
        [period],
      ),
      throwsFormatException,
    );
  });

  test('calendar request rejects oversized or duplicate period batches', () {
    expect(() => validatePnlPeriods([period, period]), throwsFormatException);
    expect(
      () => validatePnlPeriods([
        for (var i = 0; i < 56; i++)
          PnlPeriod(date.add(Duration(days: i)), date.add(Duration(days: i))),
      ]),
      throwsFormatException,
    );
  });

  test(
    'restricted and ZEN profiles do not request monetary or percentage data',
    () async {
      var requests = 0;
      final service = PortfolioPnlService(
        PortfolioClient(
          clientFactory: () => MockClient((_) async {
            requests++;
            return http.Response('', 500);
          }),
        ),
      );
      final zen = GhostfolioProfile.fromJson({
        'id': 'user',
        'scopes': ['portfolio:read:values'],
        'settings': {'baseCurrency': 'EUR', 'viewMode': 'ZEN'},
      });
      const normal = GhostfolioProfile(
        id: 'user',
        baseCurrency: 'EUR',
        isRestrictedView: false,
        scopes: ['portfolio:read:values'],
      );
      expect(zen.canReadPnl, isFalse);
      expect(sameReadAuthorization(normal, zen), isFalse);
      for (final profile in [zen, const GhostfolioProfile(id: 'user')]) {
        expect(
          await service.history(
            profile: profile,
            serverUrl: 'https://example.test',
            jwt: 'test-jwt',
          ),
          isNull,
        );
        expect(
          await service.daily(
            profile: profile,
            serverUrl: 'https://example.test',
            jwt: 'test-jwt',
            period: period,
          ),
          isNull,
        );
        expect(
          await service.percentages(
            profile: profile,
            serverUrl: 'https://example.test',
            jwt: 'test-jwt',
            periods: [period],
          ),
          isNull,
        );
      }
      expect(requests, 0);
    },
  );
}
