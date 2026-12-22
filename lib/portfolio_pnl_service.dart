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
    if (!profile.canReadPnlPercentages) return null;
    final history = await client.getHistory(
      serverUrl: serverUrl,
      jwt: jwt,
      range: 'max',
    );
    if (!profile.isRestrictedView) return history;
    return PortfolioHistory(
      [
        for (final point in history.points)
          PortfolioPoint(date: point.date, calendarDate: point.calendarDate),
      ],
      dateOfFirstActivity: history.dateOfFirstActivity,
      hasErrors: history.hasErrors,
    );
  }

  Future<Map<DateTime, double?>?> daily({
    required GhostfolioProfile profile,
    required String serverUrl,
    required String jwt,
    required PnlPeriod period,
  }) async {
    if (!profile.canReadPnl) return null;
    return client.getDailyPnl(
      serverUrl: serverUrl,
      jwt: jwt,
      period: period,
      userId: profile.id,
      currency: profile.baseCurrency!,
    );
  }

  Future<Map<PnlPeriod, double?>?> percentages({
    required GhostfolioProfile profile,
    required String serverUrl,
    required String jwt,
    required List<PnlPeriod> periods,
  }) async {
    if (!profile.canReadPnlPercentages) return null;
    if (periods.isEmpty) return const {};
    return client.getCalendarPercentages(
      serverUrl: serverUrl,
      jwt: jwt,
      periods: periods,
    );
  }
}
