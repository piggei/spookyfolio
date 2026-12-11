# NG profit and loss calendar

Development feature for Ghostfolio NG only. It has a dedicated Dashboard
destination after Invested vs Earned, before Allocations. The standard
Ghostfolio and Cloud navigation remains unchanged.

## Financial contract

The calendar is portfolio-wide, independently of the global account filter
and performance range. It loads a separate authenticated
`GET /api/v2/portfolio/performance?range=max` history lazily.
Monetary PnL uses consecutive civil-day differences of
`chart[].netPerformanceWithCurrencyEffect`. Never substitute portfolio value,
investments, or cumulative percentage differences. Match NG web's stable
date sort and adjacent pairs, ignoring same-date pairs without suppressing valid
neighboring days. Missing days, invalid dates, missing amounts, and incomplete
observed periods are not zero.
The day before a period is the baseline. Before the first historical point,
there is no result; a missing day after inception invalidates the monetary total.
Future dates do not contribute.

For percentage mode, the read-only authenticated
`POST /api/v2/portfolio/performance/calendar` sends the visible elapsed periods
and the overall period, deduplicated and within the server limit of 55 periods
and 366 days. Values are already in percent units. NG currently implements
period returns for ROAI only. Older NG servers without this endpoint retain
monetary mode. The server owns financial calculations; no local ROI, ROAI, or
currency conversion is attempted.

## Presentation and state

Daily and rolling 30-day views use a Monday–Sunday grid; weekly periods are
clipped to the selected month; monthly view uses the selected calendar year.
Cells use the available width and scale formatted values instead of
ellipsis. Large monetary values use compact notation. Tap a cell for its
full formatted value. Missing values use a dash; measured zero remains zero.
Debug builds show finite/total point counts for the two dates of a missing
selected monetary day, without logging or exposing raw financial values.
Currency and regional formatting follow existing application conventions.
The navigation labels remain localized.

PnL does not read an account-filtered snapshot. It uses the shared verified
financial context and session guard. Restricted and ZEN profiles cannot load
calendar data. Session replacement, authorization, currency, performance-method
changes, mutations, and explicit portfolio refresh invalidate retained data.
Data is in memory only. Percentages are loaded for the visible window, with
superseded responses discarded. No persistent financial cache is introduced.

## Qualification

The source implementation and automated test cases are not evidence of
runtime or release qualification. Compare both units against NG on the
same portfolio, especially Cash ledger and hidden/excluded account cases.
The backend calendar-percentage endpoint does not accept an account filter;
support for filtered percentages is out of scope.
