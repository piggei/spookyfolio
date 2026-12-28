import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/markets_models.dart';

void main() {
  test('benchmark preserves fractional performance and unknown trend', () {
    final result = MarketBenchmark.parseResponse({
      'benchmarks': [
        {
          'symbol': '^GSPC',
          'dataSource': 'YAHOO',
          'trend50d': 'UP',
          'trend200d': 'UNKNOWN',
          'performances': {
            'allTimeHigh': {'performancePercent': -0.0142},
          },
        },
      ],
    }).single;
    expect(result.name, '^GSPC');
    expect(result.distanceFromHigh, -0.0142);
    expect(result.trend50d, MarketTrend.up);
    expect(result.trend200d, MarketTrend.unknown);
  });

  test('sentiment preserves fractional score, source and staleness', () {
    final result = MarketSentiment.parseResponse({
      'sentiment': {
        'score': 55.01,
        'source': 'FEAR_GREED_FLOW',
        'updatedAt': '2026-12-28T12:00:00Z',
        'stale': true,
        'historicalData': [
          {'date': '2026-12-28', 'value': 55.01},
          {'date': '2026-12-27T00:00:00Z', 'value': 0},
          {'date': 'bad', 'value': 99},
          {'date': '2026-12-26', 'value': 101},
        ],
      },
    })!;
    expect(result.score, 55.01);
    expect(result.band, MarketSentimentBand.greed);
    expect(result.source, 'FEAR_GREED_FLOW');
    expect(result.stale, isTrue);
    expect(result.history.map((point) => point.score), [0, 55.01]);
    expect(result.history.last.date, DateTime.utc(2026, 12, 28));
  });

  test('missing sentiment differs from zero and invalid values', () {
    expect(MarketSentiment.parseResponse({'sentiment': null}), isNull);
    expect(MarketSentiment.fromLegacyInfo(0)!.score, 0);
    expect(MarketSentiment.fromLegacyInfo(-1), isNull);
    expect(() => MarketSentiment.parseResponse({}), throwsFormatException);
  });

  test('legacy capability is gated by global permission', () {
    expect(MarketCapabilities.fromJson({}).mode, 'OFF');
    expect(
      MarketCapabilities.fromJson({
        'globalPermissions': ['enableFearAndGreedIndex'],
      }).mode,
      'LEGACY',
    );
    expect(
      MarketCapabilities.fromJson({'fearAndGreedMode': 'CNN'}).mode,
      'CNN',
    );
  });
}
