import 'markets_models.dart';
import 'portfolio_client.dart';

/// A disabled feature is distinct from an enabled but unavailable observation.
class MarketSentimentRead {
  const MarketSentimentRead.hidden() : visible = false, data = null;
  const MarketSentimentRead.enabled(this.data) : visible = true;

  final bool visible;
  final MarketSentiment? data;
}

/// Public market information is independent of portfolio account and range.
class MarketsService {
  MarketsService(this.client);
  final PortfolioClient client;

  Future<List<MarketBenchmark>> loadBenchmarks({
    required String serverUrl,
    required String jwt,
    void Function()? ensureCurrent,
  }) async {
    ensureCurrent?.call();
    final result = await client.getMarketBenchmarks(
      serverUrl: serverUrl, jwt: jwt,
    );
    ensureCurrent?.call();
    return result;
  }

  Future<MarketSentimentRead> loadSentiment({
    required String serverUrl,
    required String jwt,
    required bool zen,
    required bool isGhostfolioNg,
    void Function()? ensureCurrent,
  }) async {
    ensureCurrent?.call();
    if (zen) return const MarketSentimentRead.hidden();
    final info = await client.getMarketCapabilities(
      serverUrl: serverUrl, jwt: jwt,
    );
    ensureCurrent?.call();
    if (info.mode != 'CNN' && info.mode != 'LEGACY') {
      return const MarketSentimentRead.hidden();
    }
    final profile = await client.getProfile(serverUrl: serverUrl, jwt: jwt);
    ensureCurrent?.call();
    if (profile.isZenView || (isGhostfolioNg && profile.hideFearAndGreedIndex)) {
      return const MarketSentimentRead.hidden();
    }
    if (info.mode == 'CNN') {
      final result = await client.getMarketSentiment(
        serverUrl: serverUrl, jwt: jwt,
      );
      ensureCurrent?.call();
      return MarketSentimentRead.enabled(result);
    }
    if (!profile.permissions.contains('readMarketDataOfMarkets')) {
      return MarketSentimentRead.enabled(info.legacyScore);
    }
    final result = await client.getLegacyMarketSentiment(
      serverUrl: serverUrl, jwt: jwt,
    );
    ensureCurrent?.call();
    return MarketSentimentRead.enabled(result);
  }
}
