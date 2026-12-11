# NG profit and loss calendar

Read-only feature for Ghostfolio NG only, introduced in Spookyfolio 0.6.0. It has a dedicated Dashboard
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

The development candidate passed 1,627 Flutter tests, static analysis,
Dart formatting, localization catalog checks and disposable-key Android
release compilation. The maintainer confirmed the Daily NAV monetary
calendar correction on the ARM64 debug candidate. This does not establish
exhaustive parity across all portfolios, Cash ledger and hidden/excluded
account configurations or percentage methods. Official signed qualification
and device acceptance remain separate release gates.
The backend calendar-percentage endpoint does not accept an account filter;
support for filtered percentages is out of scope.
