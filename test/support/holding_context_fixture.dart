import 'package:spookyfolio/portfolio_client.dart';

/// Stable financial context for isolated read-only holding layout fixtures.
class HoldingContextClient extends PortfolioClient {
  @override
  Future<GhostfolioProfile> getProfile({
    required String serverUrl,
    required String jwt,
  }) async => const GhostfolioProfile(id: 'test-user', baseCurrency: 'EUR');
}
