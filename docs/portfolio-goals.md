# Portfolio Goals

Portfolio Goals is a read-only Spookyfolio feature available
when connected to Ghostfolio-NG.

## Availability and navigation

Since version 0.8.0, Goals appears as the final Portfolio
subsection:

- Holdings
- Accounts
- Activity
- Goals (Ghostfolio-NG only)

Standard Ghostfolio does not display Goals.

The local NG Goals visibility preference and existing display
restrictions remain applicable.

Goals data is loaded only when the page is first visited.

## Configuration

The active portfolio goal is configured in the Ghostfolio-NG
web application.

Spookyfolio reads the configured target allocations, profile
name and tolerance from the authenticated user profile.

Creating, editing, activating and deleting target profiles
are not supported by the mobile application.

Missing, invalid and unsupported target configurations are
handled separately without preventing other application
pages from loading.

## Portfolio comparison

The Goals page displays:

- Active target profile and allowed deviation.
- Total value of the selected portfolio.
- Total allocation drift.
- Maximum asset-class deviation.
- Number of asset classes outside tolerance.
- Actual and target allocations by asset class.
- Signed deviations expressed in percentage points.
- Unclassified asset values, when applicable.

Asset classes with both actual and target allocations equal
to zero are omitted from the comparison.

A deviation exactly equal to the configured tolerance is
considered within tolerance.

## Account selection

Goals uses an independent account selector.

The global account filter and Dashboard performance period
do not affect the Goals comparison.

Accounts excluded from portfolio analysis are omitted from
the selector.

The same configured portfolio target is used for the global
portfolio and individual account comparisons. Selecting an
account does not create an account-specific target.

If the selected account becomes unavailable or excluded,
the selection returns to All accounts.

## Financial calculation

The allocation comparison is calculated locally from the
Ghostfolio-NG portfolio snapshot and active target profile.

The Dart implementation follows the NG allocation calculation
and reconciliation approach.

Account cash is counted once. Synthetic account cash is
distinguished from ordinary cash instruments.

Cash excluded from portfolio analysis is not included in
the comparison.

Account cash is evaluated in the verified portfolio base
currency, rather than by adding native account balances.

Negative exposures, short positions and liabilities are
reported as unsupported where detected.

Missing holding quantities are treated conservatively as
unavailable instead of being interpreted as zero.

Incomplete or inconsistent financial data does not produce
a valid allocation comparison.

## Refresh and financial context

Goals supports pull-to-refresh and local retry.

The authenticated profile is observed before and after the
financial read. The comparison includes currency, performance
calculation method, target configuration and relevant read
permissions.

Observable context changes trigger a bounded retry.

Confirmed Activity and Account mutations invalidate Goals
when the page has already been visited.

Previously unvisited Goals pages retain lazy loading.

Session changes, edition changes and superseded requests
prevent obsolete results from being published.

Obsolete requests are checked between asynchronous stages.
An HTTP request already in progress is not forcibly cancelled.

## Permissions

Portfolio values require the portfolio:read:values scope
and an unrestricted view.

Account selection additionally requires account:read.

Missing permissions prevent the corresponding financial
or account catalog requests.

Goals does not perform financial mutations or modify server
settings.

## Known limitations

- Profile verification detects observable context changes
  but does not guarantee atomic backend snapshots.
- Numerical reconciliation does not establish the uniqueness
  of every holding identity.
- Missing holding quantities are handled more conservatively
  than in the original NG calculator.
- Only the active configured target profile is displayed.
- Target configuration remains web-only.
- Initial application loading still depends on the shared
  portfolio snapshot.

## Automated validation

Development regression coverage includes financial calculation,
configuration parsing, permissions, account selection,
currency changes, asynchronous request invalidation,
navigation, refresh behavior and confirmed mutation
notifications.

Android device acceptance is a separate qualification step.
