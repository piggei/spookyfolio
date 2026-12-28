# Roadmap

This roadmap separates implemented functionality from agreed development priorities and exploratory future work. It does not assign implementation dates or promise backend capabilities.

## Implemented navigation

```text
Dashboard
  Overview
  Earnings
  PnL (Ghostfolio-NG only)
  Allocations
  Markets

Portfolio
  Holdings
  Accounts
  Activity
  Goals (Ghostfolio-NG only)

Settings
  Preferences
  About
```

The AppBar three-dot dropdown selects the main section without a Refresh action. A bottom Material 3 NavigationBar displays the active section's subsections with icons and labels. Dashboard normally has four subsections for standard Ghostfolio and five for Ghostfolio-NG. Markets is excluded in Zen mode, and local preferences and display restrictions may hide NG-specific destinations. Horizontal swipes switch subsections, and Android Back restores previous sections and remembered subsections or returns from detail pages.

The foundations include server connectivity and authentication, shared portfolio data, an interactive return chart, holdings with an allocation chart, account details and balance history, paginated Activity, transaction details, account and temporary asset filters, appearance preferences and About. The Holdings allocation chart remains distinct from the implemented Dashboard Allocations screen. See the [README](../README.md) for the current feature summary and [Architecture](architecture.md) for navigation and state ownership.

## Activity management

Activity creation is implemented for BUY, SELL, DIVIDEND, FEE and INTEREST. The client provides an editor, validated review, explicit Save action and authenticated REST submission.

The creation flow supports eligible account cash balance updates. Ghostfolio-NG can require an additional explicit confirmation before an operation that produces a negative Cash balance.

Spookyfolio 0.3.0 includes account CRUD, historical balances, account performance, NG Cash journals, reviewed manual operations, preferences, reconciliations and atomic transfers. It distinguishes preserved/enabled/disabled activity Cash links and original-unit financial summaries.

Version 0.3.0 also implements standard cash-update eligibility, activity-driven refresh, verified financial contexts, regional formatting and corrected Android Back routing. The integrated development candidate passed all 1,296 automated Flutter tests, static analysis and formatting checks. The project owner completed all 39 functional Android checks on the ARM64 debug candidate using standard Ghostfolio and Ghostfolio-NG, with no reported anomalies. The consolidated source tree was verified against all 312 qualified files and Git modes. Signed universal APK qualification and upgrade acceptance remain separate release requirements.

See [Account management](account-management.md) and [NG Cash](ng-cash-management.md).

Editing and explicitly confirmed deletion from the main feed are implemented and covered by integration and regression tests. Final device qualification of newly added detail refreshes is recorded separately from automated coverage.

## Dashboard Enhancement

| Dashboard subsection | Status |
|---|---|
| Overview | Implemented |
| Allocations | Implemented |
| Earnings (Invested vs Earned) | Implemented |
| PnL (Ghostfolio-NG only) | Implemented, read-only; Daily NAV device comparison completed; signed release qualification pending |
| Markets | Implemented, read-only; interactive sentiment and benchmark details |

The four standard Dashboard subsections use information and REST capabilities available in **standard Ghostfolio**. Portfolio Goals and the PnL calendar remain separate Ghostfolio-NG extensions. Review the available data and semantics when extending these subsections; this roadmap does not claim that a specific endpoint or required metric already exists. Preserve server-owned financial calculations, currency distinctions and explicit unavailable values.

Further Ghostfolio-NG extensions will be evaluated separately. The existing activity creation integration already supports selected NG-specific capabilities, including tax fields and negative Cash balance confirmation. Additional NG extensions are not a prerequisite for Dashboard Enhancement. Additional subsections must not appear as empty navigation destinations before their functionality is implemented.

## Markets

Version 0.8.0 introduces a dedicated read-only Markets
dashboard for standard Ghostfolio and Ghostfolio-NG.

It includes permission-aware sentiment data, interactive
historical observations, benchmark trends and interactive
instrument price details.

Market data remains independent of portfolio account filters.
The page is not available in Zen mode.

See [Markets](markets.md).

## Portfolio Goals

Version 0.4.0 introduces read-only Ghostfolio-NG Goals,
including target allocation comparisons, drift, tolerance
and independent account selection.

Version 0.8.0 moves Goals to the final Portfolio subsection, while preserving its local visibility preference.

The development candidate passed 1,464 automated tests.
The project owner accepted the Android debug implementation
and reported agreement with the NG web application.

Creating and modifying target profiles remains web-only.
See [Portfolio Goals](portfolio-goals.md).

## Application localization

Version 0.5.0 adds application localization in 14 languages, including account, activity, balance, Ghostfolio-NG Cash, Goals and allocation workflows. Interface language and regional number/date formatting are independent persisted preferences, available before login and in Settings.

Language changes retain the current session, navigation, loaded data, filters, editor input and confirmation safeguards. The initial connection screen also brings verification results and Continue into view on smaller displays. See the [0.5.0 release notes](releases/0.5.0.md).

## Subsequent development directions

Beyond the implemented Dashboard and account/Cash functionality, future work may include the following areas. Their detailed scope and ordering remain to be defined:

- Further advanced ROI / ROAI analysis beyond the portfolio-wide NG PnL calendar.
- Additional Ghostfolio-NG-specific capabilities, beyond the implemented activity creation and Cash confirmation integration.
- Cash capabilities beyond the reviewed journal/manual-operation/transfer workflows in version 0.3.0; additional features remain subject to API review.
- Further financial and allocation analysis beyond the initial Dashboard Enhancement scope.
- Adaptive presentation of very small nonzero percentages, subject to an agreed formatting convention.
- Stronger concurrency guarantees for legacy historical balance mutations, subject to backend API support.

These are future development directions, not implemented features or committed delivery milestones. Specific indicators, comparisons and workflows within them remain exploratory until their data requirements, financial semantics and backend support have been reviewed.

## Release qualification

Build numbers identify application revisions and must be distinguished from published GitHub Releases. Automated checks and Android device verification are recorded separately in the [Changelog](../CHANGELOG.md); they do not establish production qualification. Release signing, distribution and any artifact-publication workflow require separate review and qualification. No public release or automatic publication is implied by a development build number.

## Historical balances

Reviewed legacy balance mutations and the managed Cash reconciliation shortcut are implemented as a separate contribution. API contracts, precision, date handling, concurrency limits and refresh coordination are documented in [historical balances](historical-balances.md). The integrated debug candidate passed the reported Daily Balances and managed Cash reconciliation checks.
