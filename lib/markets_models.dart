enum MarketTrend {
  up,
  down,
  neutral,
  unknown;

  static MarketTrend parse(Object? value) => switch (value) {
    'UP' => up,
    'DOWN' => down,
    'NEUTRAL' => neutral,
    _ => unknown,
  };
}

enum MarketSentimentBand { extremeFear, fear, neutral, greed, extremeGreed }

double? _number(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

double? _score(Object? value) {
  final number = _number(value);
  return number != null && number >= 0 && number <= 100 ? number : null;
}

Map<String, dynamic> _object(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid market data object');
  }
  return value;
}

class MarketBenchmark {
  const MarketBenchmark({
    required this.symbol,
    required this.name,
    required this.dataSource,
    required this.trend50d,
    required this.trend200d,
    this.distanceFromHigh,
    this.highDate,
    this.condition,
  });

  final String symbol;
  final String name;
  final String dataSource;
  final MarketTrend trend50d;
  final MarketTrend trend200d;
  final double? distanceFromHigh;
  final DateTime? highDate;
  final String? condition;

  factory MarketBenchmark.fromJson(Object? value) {
    final json = _object(value);
    final symbol = json['symbol'];
    final source = json['dataSource'];
    if (symbol is! String ||
        symbol.isEmpty ||
        source is! String ||
        source.isEmpty) {
      throw const FormatException('Invalid benchmark identity');
    }
    final name = json['name'];
    final performances = json['performances'];
    final high = performances is Map ? performances['allTimeHigh'] : null;
    final date = high is Map ? high['date'] : null;
    final condition = json['marketCondition'];
    return MarketBenchmark(
      symbol: symbol,
      name: name is String && name.isNotEmpty ? name : symbol,
      dataSource: source,
      trend50d: MarketTrend.parse(json['trend50d']),
      trend200d: MarketTrend.parse(json['trend200d']),
      distanceFromHigh: high is Map
          ? _number(high['performancePercent'])
          : null,
      highDate: date is String ? DateTime.tryParse(date) : null,
      condition: condition is String ? condition : null,
    );
  }

  static List<MarketBenchmark> parseResponse(Map<String, dynamic> json) {
    final rows = json['benchmarks'];
    if (rows is! List) {
      throw const FormatException('Invalid benchmarks response');
    }
    return List.unmodifiable(rows.map(MarketBenchmark.fromJson));
  }
}

class MarketSentimentPoint {
  const MarketSentimentPoint(this.date, this.score);
  final DateTime date;
  final double score;
}

class MarketSentiment {
  const MarketSentiment({
    required this.score,
    required this.history,
    this.source,
    this.updatedAt,
    this.stale = false,
  });

  final double score;
  final List<MarketSentimentPoint> history;
  final String? source;
  final DateTime? updatedAt;
  final bool stale;

  MarketSentimentBand get band {
    if (score <= 25) return MarketSentimentBand.extremeFear;
    if (score <= 45) return MarketSentimentBand.fear;
    if (score <= 55) return MarketSentimentBand.neutral;
    if (score < 75) return MarketSentimentBand.greed;
    return MarketSentimentBand.extremeGreed;
  }

  static List<MarketSentimentPoint> _history(Object? value) {
    if (value is! List) return const [];
    final points = <DateTime, double>{};
    for (final item in value) {
      if (item is! Map) continue;
      final rawDate = item['date'];
      final date = rawDate is String
          ? DateTime.tryParse(
              RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(rawDate)
                  ? '${rawDate}T00:00:00Z'
                  : rawDate,
            )
          : null;
      final score = _score(item['value']);
      if (date != null && score != null) points[date.toUtc()] = score;
    }
    final dates = points.keys.toList()..sort();
    return List.unmodifiable(
      dates.map((date) => MarketSentimentPoint(date, points[date]!)),
    );
  }

  static MarketSentiment? parseResponse(Map<String, dynamic> json) {
    if (!json.containsKey('sentiment')) {
      throw const FormatException('Invalid sentiment response');
    }
    if (json['sentiment'] == null) return null;
    final data = _object(json['sentiment']);
    final score = _score(data['score']);
    final rawDate = data['updatedAt'];
    final date = rawDate is String ? DateTime.tryParse(rawDate) : null;
    if (score == null || date == null || data['stale'] is! bool) {
      throw const FormatException('Invalid sentiment observation');
    }
    return MarketSentiment(
      score: score,
      history: _history(data['historicalData']),
      updatedAt: date,
      source: data['source'] is String ? data['source'] as String : null,
      stale: data['stale'] as bool,
    );
  }

  static MarketSentiment? parseLegacy(
    Map<String, dynamic> json, {
    String category = 'STOCKS',
  }) {
    final indices = _object(json['fearAndGreedIndex']);
    final raw = indices[category];
    if (raw == null) return null;
    final data = _object(raw);
    final score = _score(data['marketPrice']);
    if (score == null) return null;
    return MarketSentiment(
      score: score,
      history: _history(data['historicalData']),
    );
  }

  static MarketSentiment? fromLegacyInfo(Object? value) {
    final score = _score(value);
    return score == null
        ? null
        : MarketSentiment(score: score, history: const []);
  }
}

class MarketCapabilities {
  const MarketCapabilities(this.mode, this.legacyScore);
  final String mode;
  final MarketSentiment? legacyScore;

  factory MarketCapabilities.fromJson(Map<String, dynamic> json) {
    final mode = json['fearAndGreedMode'];
    final permissions = json['globalPermissions'];
    return MarketCapabilities(
      mode is String
          ? mode
          : permissions is List &&
                permissions.contains('enableFearAndGreedIndex')
          ? 'LEGACY'
          : 'OFF',
      MarketSentiment.fromLegacyInfo(json['fearAndGreedStocksMarketPrice']),
    );
  }
}

/// A benchmark quotation is independent of portfolio holdings and cost basis.
class MarketBenchmarkQuote {
  const MarketBenchmarkQuote({required this.date, required this.price});

  final DateTime date;
  final double price;
}

/// Public asset history returned by the authenticated asset endpoint.
class MarketBenchmarkDetail {
  const MarketBenchmarkDetail({
    required this.symbol,
    required this.dataSource,
    required this.name,
    required this.quotes,
    this.currency,
  });

  final String symbol;
  final String dataSource;
  final String name;
  final String? currency;
  final List<MarketBenchmarkQuote> quotes;

  MarketBenchmarkQuote? get latest => quotes.isEmpty ? null : quotes.last;

  double? get minimum => _extreme((a, b) => a < b);

  double? get maximum => _extreme((a, b) => a > b);

  double? _extreme(bool Function(double, double) compare) {
    double? result;

    for (final quote in quotes) {
      if (result == null || compare(quote.price, result)) {
        result = quote.price;
      }
    }

    return result;
  }

  static DateTime _civilDate(Object? value) {
    if (value is! String) {
      throw const FormatException('Invalid benchmark quote date');
    }

    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:$|T| )')
        .firstMatch(value);

    if (match == null || DateTime.tryParse(value) == null) {
      throw const FormatException('Invalid benchmark quote date');
    }

    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);

    final date = DateTime.utc(year, month, day);

    if (date.year != year || date.month != month || date.day != day) {
      throw const FormatException('Invalid benchmark quote date');
    }

    return date;
  }

  factory MarketBenchmarkDetail.fromJson(
    Map<String, dynamic> json, {
    required String expectedDataSource,
    required String expectedSymbol,
  }) {
    final profile = _object(json['assetProfile']);

    final symbol = profile['symbol'];
    final dataSource = profile['dataSource'];

    if (symbol != expectedSymbol || dataSource != expectedDataSource) {
      throw const FormatException('Unexpected benchmark identity');
    }

    final rawCurrency = profile['currency'];

    if (rawCurrency != null &&
        (rawCurrency is! String || rawCurrency.trim().isEmpty)) {
      throw const FormatException('Invalid benchmark currency');
    }

    final rawQuotes = json['marketData'];

    if (rawQuotes is! List) {
      throw const FormatException('Invalid benchmark price history');
    }

    final byDate = <DateTime, double>{};

    for (final entry in rawQuotes) {
      final item = _object(entry);
      final date = _civilDate(item['date']);
      final price = _number(item['marketPrice']);

      if (price == null) {
        throw const FormatException('Invalid benchmark price');
      }

      if (byDate.containsKey(date) && byDate[date] != price) {
        throw const FormatException('Conflicting benchmark quotes');
      }

      byDate[date] = price;
    }

    final dates = byDate.keys.toList()..sort();
    final name = profile['name'];

    return MarketBenchmarkDetail(
      symbol: expectedSymbol,
      dataSource: expectedDataSource,
      name: name is String && name.isNotEmpty ? name : expectedSymbol,
      currency: rawCurrency as String?,
      quotes: List.unmodifiable([
        for (final date in dates)
          MarketBenchmarkQuote(date: date, price: byDate[date]!),
      ]),
    );
  }
}
