# Markets

Spookyfolio 0.8.0 introduces a read-only Markets dashboard
for standard Ghostfolio and Ghostfolio-NG.

## Navigation and visibility

Markets is the final Dashboard subsection.

It is independent of the selected portfolio account and
performance range. Market data is loaded when the destination
is first visited.

Markets is hidden in Zen mode. NG sentiment visibility
settings and applicable server permissions are respected.

Portfolio Goals is now a separate Portfolio destination.

## Market benchmarks

The benchmark list displays:

- Instrument name and symbol.
- Market condition when available.
- Distance from the reported all-time high.
- 50-day and 200-day trends.

Unknown trend values remain unknown. Server-provided
performance percentages are not recalculated by the client.

The list uses:

`GET /api/v1/benchmarks`

## Fear & Greed Index

The current sentiment value is displayed using a gauge.

Where historical sentiment data is available and authorized,
a 365-day chart appears below the gauge.

Tap or horizontal dragging selects the closest real
observation, showing its date and value. The current gauge
does not change when a historical observation is selected.

Unavailable observations are not replaced with invented
values. Restricted history is omitted rather than shown
as a failed data request.

Depending on server capabilities, the client uses:

- `GET /api/v1/info`
- `GET /api/v1/user`
- `GET /api/v1/market-data/markets?includeHistoricalData=365`
- `GET /api/v1/market-data/sentiment`

The compatible NG sentiment contract can report its actual
source, update time and stale-data status.

The client does not contact third-party sentiment providers
directly.

## Benchmark details

Selecting a benchmark opens its authenticated asset history:

`GET /api/v1/asset/:dataSource/:symbol`

The detail page includes:

- Instrument identity and provider.
- Latest available quotation and its date.
- Benchmark distance from the reported all-time high.
- 50-day and 200-day trends.
- Interactive historical price chart.
- Minimum and maximum observed prices for the selected period.

The supported periods are 1M, 3M, 6M, 1Y and MAX.
The initial selection is 1Y.

Calendar-month subtraction preserves civil dates and clamps
to valid month boundaries. Periods end at the latest
available quotation.

Changing the period filters the received observations locally
without additional HTTP requests.

The shared price chart operates in market-only mode.
No average-cost, personal position or portfolio performance
series is displayed.

## Precision and currency

Quotation values retain their parsed numeric precision.
Formatting affects presentation only.

The asset currency is retained when provided by the server.
Currencyless indices are not assigned an artificial currency.

Civil quotation dates retain their reported calendar day.
Identical duplicate observations are deduplicated.
Conflicting duplicate observations or invalid quotation
values cause the detail response to be rejected.

The maximum observed price is not necessarily the
instrument's actual all-time high. The reported benchmark
ATH indicator remains separate.

## Authorization and errors

Benchmark quotations require an authenticated server request.
The inspected Ghostfolio and NG asset controllers do not
require the separate market-sentiment history permission.

Actual server authorization remains authoritative.

The application distinguishes:

- Restricted sentiment history.
- Unavailable historical observations.
- Session expiration.
- Denied quotation access.
- Temporary loading failures.

Session leases and request revisions prevent obsolete
responses from publishing data after invalidation.

Closing a detail page discards any outstanding result.

## Limitations

- Market quotations can be delayed.
- Available historical coverage depends on the server.
- MAX means all returned observations, not necessarily
  the instrument's entire trading history.
- No client-side FX conversion is performed.
- No real-time market feed or financial mutation is introduced.

## Qualification

The integrated 0.8.0 development candidate passed 1,788
automated Flutter tests, including 77 market-related tests.

Static analysis, localization consistency, Android debug
compilation and maintainer device acceptance passed.

Signed Android and experimental iOS release qualification
remain separate requirements.

See [release notes](releases/0.8.0.md).
