import 'markets_models.dart';
import 'portfolio_client.dart';

/// Public market information is independent of portfolio account and range.
class MarketsService {
  MarketsService(this.client);
  final PortfolioClient client;

  Future<List<MarketBenchmark>> loadBenchmarks({
    required String serverUrl,
    required String jwt,
  }) => client.getMarketBenchmarks(serverUrl: serverUrl, jwt: jwt);

  Future<MarketSentiment?> loadSentiment({
    required String serverUrl,
    required String jwt,
    required bool zen,
    required bool isGhostfolioNg,
  }) async {
    if (zen) return null;
    final info = await client.getMarketCapabilities(serverUrl: serverUrl, jwt: jwt);
    if (info.mode != 'CNN' && info.mode != 'LEGACY') return null;
    final profile = await client.getProfile(serverUrl: serverUrl, jwt: jwt);
    if (profile.isZenView || (isGhostfolioNg && profile.hideFearAndGreedIndex)) {
      return null;
    }
    if (info.mode == 'CNN') {
      return client.getMarketSentiment(serverUrl: serverUrl, jwt: jwt);
    }
    if (!profile.permissions.contains('readMarketDataOfMarkets')) {
      return info.legacyScore;
    }
    return client.getLegacyMarketSentiment(serverUrl: serverUrl, jwt: jwt);
  }
}
