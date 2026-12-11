import 'portfolio_client.dart';
import 'portfolio_pnl_models.dart';

/// No client-side financial return calculation, FX conversion or account filter.
class PortfolioPnlService {
  const PortfolioPnlService(this.client);

  final PortfolioClient client;

  Future<PortfolioHistory?> history({
    required GhostfolioProfile profile,
    required String serverUrl,
    required String jwt,
  }) async {
    if (!profile.canReadPnl) return null;
    return client.getHistory(serverUrl: serverUrl, jwt: jwt, range: 'max');
  }

  Future<Map<PnlPeriod, double?>?> percentages({
    required GhostfolioProfile profile,
    required String serverUrl,
    required String jwt,
    required List<PnlPeriod> periods,
  }) async {
    if (!profile.canReadPnl) return null;
    if (periods.isEmpty) return const {};
    return client.getCalendarPercentages(
      serverUrl: serverUrl, jwt: jwt, periods: periods,
    );
  }
}
