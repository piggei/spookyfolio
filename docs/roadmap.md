# Roadmap

This roadmap separates implemented functionality from agreed development priorities and exploratory future work. It does not assign implementation dates or promise backend capabilities.

## Implemented navigation

```text
Dashboard
  Overview
  Allocations
  Invested vs Earned

Portfolio
  Holdings
  Accounts
  Activity

Settings
  Preferences
  About
```

The AppBar three-dot dropdown selects the main section and includes Refresh. A bottom Material 3 NavigationBar displays the active section's subsections with icons and labels. Dashboard has three implemented subsections. Horizontal swipes switch subsections, and Android Back restores previous sections and remembered subsections or returns from detail pages.

The foundations include server connectivity and authentication, shared portfolio data, an interactive return chart, holdings with an allocation chart, account details and balance history, paginated Activity, transaction details, account and temporary asset filters, appearance preferences and About. An allocation chart within Holdings is not a dedicated Allocations screen. See the [README](../README.md) for the current feature summary and [Architecture](architecture.md) for navigation and state ownership.

## Activity management

Activity creation is implemented for BUY, SELL, DIVIDEND, FEE and INTEREST. The client provides an editor, validated review, explicit Save action and authenticated REST submission.

The creation flow supports eligible account cash balance updates. Ghostfolio-NG can require an additional explicit confirmation before an operation that produces a negative Cash balance.

The following work remains:

- User-facing editing of existing activities.
- User-facing deletion with explicit confirmation.
- Integration and regression testing for update and delete operations.
- Additional account cash management workflows beyond activity creation.

The write service and DTO infrastructure already contain update and delete support. This does not mean that the corresponding user-facing workflows are complete.

## Dashboard Enhancement

| Dashboard subsection | Status |
|---|---|
| Overview | Implemented |
| Allocations | Implemented |
| Invested vs Earned | Implemented |

Initially, Dashboard Enhancement must use only information and REST capabilities available in **standard Ghostfolio**. Review the available data and semantics when extending these subsections; this roadmap does not claim that a specific endpoint or required metric already exists. Preserve server-owned financial calculations, currency distinctions and explicit unavailable values.

Further Ghostfolio-NG extensions will be evaluated separately. The existing activity creation integration already supports selected NG-specific capabilities, including tax fields and negative Cash balance confirmation. Additional NG extensions are not a prerequisite for Dashboard Enhancement. Additional subsections must not appear as empty navigation destinations before their functionality is implemented.

## Subsequent development directions

After the Dashboard Enhancement priority, further work should include the following areas. Their detailed scope and ordering remain to be defined:

- Advanced ROI / ROAI / PnL analysis, beyond displaying returns and the calculation method reported by the server.
- Additional Ghostfolio-NG-specific capabilities, beyond the implemented activity creation and Cash confirmation integration.
- Extended Cash Management, beyond account balances and the activity-linked cash update workflow.
- Further financial and allocation analysis beyond the initial Dashboard Enhancement scope.

These are future development directions, not implemented features or committed delivery milestones. Specific indicators, comparisons and workflows within them remain exploratory until their data requirements, financial semantics and backend support have been reviewed.

## Release qualification

Build numbers identify application revisions and must be distinguished from published GitHub Releases. Automated checks and Android device verification are recorded separately in the [Changelog](../CHANGELOG.md); they do not establish production qualification. Release signing, distribution and any artifact-publication workflow require separate review and qualification. No public release or automatic publication is implied by a development build number.
