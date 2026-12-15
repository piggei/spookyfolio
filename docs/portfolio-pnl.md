# NG profit and loss dashboard

Read-only feature for Ghostfolio NG only, introduced in Spookyfolio 0.6.0 and extended with monetary charts in 0.7.0. It has a dedicated Dashboard
destination after Earnings, before Allocations. The Earnings navigation label
is shortened in all locales; the Invested vs Earned page title is unchanged.
Standard Ghostfolio and Cloud retain the same destinations, with the shorter
Earnings label as well.

## Financial contract

The calendar is portfolio-wide, independently of the global account filter
and performance range. It loads a separate authenticated
`GET /api/v2/portfolio/performance?range=max` history lazily.
Current NG releases use authenticated read-only
`POST /api/v2/portfolio/performance/daily` with bounded startDate/endDate.
The MAX chart is only an inception/navigation reference, not the monetary
source. Use the server's available dailyPnl decimal strings; validate identity,
base currency, requested dates and status. Missing/unavailable days are not zero.
Only unsupported endpoint status (404/405/501) permits legacy consecutive
cumulative differences; other failures must not trigger fallback. Period
totals require complete elapsed days after known inception. Future dates
do not contribute.

For percentage mode, the read-only authenticated
`POST /api/v2/portfolio/performance/calendar` sends the visible elapsed periods
and the overall period, deduplicated and within the server limit of 55 periods
and 366 days. Values are already in percent units. NG currently implements
period returns for ROAI only. Older NG servers without this endpoint retain
monetary mode. The server owns financial calculations; no local ROI, ROAI, or
currency conversion is attempted.

## Daily and cumulative charts

Spookyfolio 0.7.0 adds two monetary charts below the existing calendar:

- Daily PnL bars represent the authoritative Daily NAV amount for each day.
- Cumulative PnL represents the sum of daily amounts within the selected
  chart interval, not lifetime investment performance.

Both charts share the same interval and base currency. Calendar percentage
mode does not change the charts into percentage charts.

Supported chart periods are Calendar, 1M, 3M, 6M, YTD, 1Y, MAX and
a custom date interval. Calendar mode follows the displayed calendar
period; independently selected chart periods do not follow calendar
navigation.

Extended intervals use bounded sequential Daily NAV requests.
Compatible calendar observations can be reused. Missing observations
remain distinct from measured zero. A missing required daily amount
interrupts the cumulative series rather than producing an estimated total.

The new charts require authoritative Daily NAV data. Legacy calendar
fallback does not establish an equivalent authoritative chart series.

Both sections cover the entire portfolio. Neither the global account
filter nor the general Dashboard performance range changes their scope.
Account-filtered PnL requires future backend support.

Chart data remains subject to existing financial-context and session
guards. Superseded responses must not replace the current chart state.
Separate requests for extended intervals do not establish an atomic
backend snapshot.

No new REST endpoints, local currency conversion or percentage-return
calculation are introduced.

## Presentation and state

Daily and rolling 30-day views use a Monday–Sunday grid; weekly periods
cover full ISO weeks (legacy fallback retains clipped weeks); the total
remains the selected month. Monthly view uses the selected calendar year.
Cells use the available width and scale formatted values instead of
ellipsis. Large monetary values use compact notation. Tap a cell for its
full formatted value. Missing values use a dash; measured zero remains zero.
Currency and regional formatting follow existing application conventions.
The navigation labels remain localized.

PnL does not read an account-filtered snapshot. It uses the shared verified
financial context and session guard. Restricted and ZEN profiles cannot load
calendar data. Session replacement, authorization, currency, performance-method
changes, mutations, and explicit portfolio refresh invalidate retained data.
Data is in memory only. Percentages are loaded for the visible window, with
superseded responses discarded. No persistent financial cache is introduced.

## Qualification

The 0.7.0 development candidate passed all 1,661 Flutter tests,
static analysis, formatting checks and Android debug compilation.
The maintainer accepted the complete feature candidate on a physical
Android device.

This does not establish exhaustive parity across all portfolios,
Cash ledger configurations, hidden or excluded accounts, or
percentage calculation methods.

Official signed Android qualification and experimental iOS
qualification remain separate release gates.

The backend Daily NAV and calendar-percentage endpoints do not
currently support account-filtered PnL. This is outside the scope
of Spookyfolio 0.7.0.
