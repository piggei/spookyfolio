# Changelog

## 0.8.0

### Markets and market insights

- Add a dedicated Markets dashboard for standard Ghostfolio
  and Ghostfolio-NG.
- Display market benchmarks, distance from all-time highs,
  market conditions and 50-day and 200-day trends.
- Add a permission-aware Fear & Greed Index gauge and
  an interactive 365-day historical chart.
- Allow historical observations to be inspected by tapping
  or dragging without changing the current sentiment gauge.
- Open individual benchmark details with latest quotations,
  interactive price charts and period-specific price extrema.
- Support 1M, 3M, 6M, 1Y and MAX historical periods without
  additional HTTP requests when changing the selected period.
- Preserve original instrument currency and currencyless indices.
- Distinguish missing history, authorization failures and
  temporary market-data errors.

### Navigation and compatibility

- Move NG Portfolio Goals from Dashboard to Portfolio.
- Preserve independent local NG navigation preferences.
- Hide Markets in Zen mode.
- Respect NG sentiment visibility settings and applicable
  server permissions.
- Keep market data independent of account and portfolio filters.
- Discard superseded market responses after session invalidation.
- Localize the new interface across all 14 supported languages.

### Development validation

- All 1,788 Flutter tests passed on the integrated candidate.
- All 77 dedicated market-related tests passed.
- Static analysis and localization catalog checks passed.
- All 14 application catalogs contain the same 1,005 message keys.
- Android debug compilation and maintainer device acceptance passed.
- The accepted source tree was verified before and after the
  full regression suite.
- Application dependencies and native release infrastructure
  remain unchanged.

Signed Android qualification and experimental iOS qualification
remain separate release gates.

See the [0.8.0 release notes](docs/releases/0.8.0.md).

## 0.7.2

### Independent mobile navigation preferences

- Manage Ghostfolio-NG PnL and portfolio Goals tab visibility entirely
  within Spookyfolio.
- Persist both preferences locally and independently of server settings,
  account changes and remote settings write permissions.
- Enable both tabs by default, without migrating legacy server preferences.
- Ignore legacy mobile visibility settings returned by Ghostfolio-NG.
- Preserve Presentation, Zen, financial performance settings and existing
  authorization restrictions.
- Preserve navigation selection and discard superseded financial responses
  when a destination is hidden.

### Development validation

- All 1,710 Flutter tests passed across 162 test files.
- Complete static analysis and modified-source formatting checks passed.
- Dependency lockfile, native configuration, signing identity and release
  workflows remain unchanged.
- Signed Android build 55 passed physical device acceptance.
- Experimental iOS packages passed technical qualification.
- Functional acceptance on an iOS simulator passed.
- Coordinated Android and iOS artifact verification passed.
- Physical iOS device installation remains unqualified.

See the [0.7.2 release notes](docs/releases/0.7.2.md).

## 0.7.1

### Mobile display preferences

- Follow Ghostfolio Presentation and Zen settings, with independent local enable options.
- Mask personal financial amounts and notes in Presentation and provide simplified read-only details.
- Hide monetary PnL content in Presentation and simplify navigation and performance range selection in Zen.
- Preserve the previous normal performance range and invalidate retained financial views when display restrictions change.
- Respect independent PnL and portfolio targets tab preferences from compatible Ghostfolio-NG servers.
- Preserve compatibility with standard Ghostfolio and older NG servers.
- Localize the new display controls across all 14 supported languages.

### Development validation

- All 1,685 Flutter tests and static analysis passed on the feature candidate.
- Signed Android qualification, device acceptance and experimental iOS qualification remain separate release gates.

See the [0.7.1 release notes](docs/releases/0.7.1.md).

## 0.7.0

### Ghostfolio-NG PnL dashboard

- Add daily monetary PnL bars and a cumulative monetary PnL chart.
- Provide calendar-linked, 1M, 3M, 6M, YTD, 1Y, MAX and custom
  chart periods.
- Support extended historical intervals through bounded sequential
  Daily NAV requests.
- Preserve missing observations and interrupt cumulative values
  when a required daily observation is unavailable.
- Keep chart amounts monetary independently of calendar percentage mode.
- Reuse compatible calendar data and discard superseded responses.
- Clearly identify both sections as portfolio-wide and improve
  their vertical separation.

### Charts and application interface

- Extend the shared allocation palette from eight to ten colors.
- Prevent identical colors on adjacent donut slices, including
  the closing edge between the last and first slices.
- Balance palette reuse and favor visually distinct neighboring colors.
- Preserve neutral Cash colors and chart-to-legend correspondence.
- Remove redundant ready-to-save messages from financial review
  screens while preserving meaningful warnings and write safeguards.

### Build and distribution security

- Upgrade Flutter to 3.50.3 and Dart to 3.14.3.
- Align all five Flutter, Android and iOS workflows.
- Update 24 SHA-256 pins for the 12 Flutter Engine components.
- Preserve strict Gradle dependency verification and the existing
  application dependency lockfile.

### Development validation

- All 1,661 Flutter tests, static analysis and formatting checks passed.
- The Gradle verification policy retains 845 components and
  1,531 registered artifacts.
- Android debug compilation and APK signature verification passed.
- The maintainer accepted the complete feature candidate on a
  physical Android device.
- Official signed release qualification and experimental iOS
  qualification remain separate release gates.

See the [0.7.0 release notes](docs/releases/0.7.0.md).

## 0.6.0

### Ghostfolio-NG PnL calendar

- Add a dedicated, read-only portfolio-wide Dashboard calendar with daily,
  weekly, monthly and rolling 30-day views.
- Use authoritative Daily NAV monetary amounts from compatible NG servers.
- Request period returns from NG; current percentage support is ROAI only.
- Keep missing observations distinct from measured zero and reject incomplete
  monetary totals. Use legacy cumulative differences only when the Daily NAV
  endpoint is unsupported.
- Load bounded monetary intervals, preserve independent Dashboard filters and
  invalidate retained data on financial-context or session changes.
- Scale cell values for narrow displays and show full amounts on selection.

### Navigation and localization

- Shorten the Invested vs Earned navigation label to Earnings across all 14
  languages while retaining the page title and existing chart functionality.
- Align the five NG Dashboard icons; standard Ghostfolio retains three tabs.

### Development validation

- All 1,627 Flutter tests, static analysis, formatting and localization checks
  passed on the integrated feature candidate.
- Android native CI with disposable signing passed.
- The maintainer accepted the corrected monetary calendar on a physical Android
  device using the Daily NAV debug candidate.
- Official signed APK qualification and device acceptance remain separate steps.

See the [0.6.0 release notes](docs/releases/0.6.0.md).

## 0.5.3

### Security and session management

- Harden logout, credential removal and automatic session restoration.
- Keep Settings and logout accessible when portfolio data is unavailable.
- Invalidate stale financial data when authorization context changes.
- Handle uncertain financial write outcomes without unsafe retries.
- Bind connection verification results to the inspected server URL.
- Accept valid JSON media types independently of capitalization.

### Native privacy

- Exclude application data from Android backup and device transfer.
- Protect credential screens and re-obscure sensitive information
  when the application becomes inactive.
- Provide localized iOS local network permission descriptions.
- Derive the About build-mode indicator from the actual Flutter build mode.

### Build and distribution security

- Upgrade Gradle and enforce SHA-256 dependency verification.
- Harden Maven repository scope and build-time dependency resolution.
- Remediate vulnerable Android Lint and Gradle classpath dependencies.
- Update build-time Bouncy Castle to 1.87.
- Strengthen iOS archive structure and platform validation.
- Update pinned GitHub Actions to Node.js 24 compatible versions.
- Disable release caches and enforce artifact digest verification.
- Qualify artifact transport using disposable test fixtures.
- Strengthen repository protection and private vulnerability reporting.

### Development validation

- All 1,605 Flutter tests passed on the integrated security baseline.
- Android release compilation with a disposable signing key passed.
- Android Lint execution and Java 17 / Java 21 graph equivalence passed.
- Experimental iOS device and simulator compilation and archive checks passed.
- All 1,531 registered Maven artifact checksums have provenance evidence.
- The final OSV assessment returned no matches for the 309 assessed
  Maven and Pub package/version coordinates.

Official signed release qualification and physical device acceptance
remain separate release steps.

See the [0.5.3 release notes](docs/releases/0.5.3.md).

## 0.5.2

### Charts and application interface

- Unify line chart widths, grid widths and selection cursors.
- Display the selected monetary history date without a time, beside a shorter interaction prompt.
- Match allocation donut geometry and transparent separators to Holdings.
- Share chart styling and collision-aware palette assignment.
- Use one transparent mascot on the About and connection pages in both themes, fitted without cropping.
- Update the native Android splash artwork with transparent, version-specific resources and preserve the launcher icon.
- Separate the monetary history selection header from the amounts with additional vertical spacing.
- Remove the redundant manual refresh action from transaction details while retaining error recovery and context reloads.

### Allocations and localization

- Hide breakdowns without meaningful classified numeric data while retaining useful partial distributions and acquisition-error disclosures.
- Evaluate geographic map and regional classification availability independently.
- Retain an explicitly reported zero net-worth proportion and hide missing proportions.
- Standardize classification capitalization and shorten the chart prompt in all 14 supported languages.

### Experimental iOS support

- Add unsigned iOS release builds for experimental sideloading.
- Provide separate debug packages for compatible iOS simulators.
- Introduce an independent macOS qualification workflow.
- Verify source commit, version, artifact identity and package checksums
  before coordinated Android and iOS publication.
- Preserve the existing Android signing and build-number infrastructure.
- Document experimental iOS installation and current limitations.

### Development validation

- All 38 targeted tests and all 1,551 Flutter tests passed before formatting-only corrections.
- Formatting passed for all 260 Dart files and static analysis reported no issues after those corrections.
- Subsequent branding and chart refinements passed 22 targeted tests; the connection layout correction was accepted on a real device.
- The transaction detail refresh removal passed all 10 targeted tests, formatting and static analysis.
- Final debug acceptance and signed APK qualification remain separate release steps.
- Experimental iOS builds and simulator builds compiled successfully.
- Connection to Ghostfolio and portfolio navigation were tested on Revyl.
- Unsigned IPA packaging and structural verification passed.
- Both release workflows passed actionlint and ShellCheck.
- All ten synthetic iOS artifact verification tests passed.
- Final tagged release qualification and physical iOS installation
  remain separate validation steps.
- See the [0.5.2 release notes](docs/releases/0.5.2.md).

## 0.5.1

### Application interface

- Simplify the connection screen and application title by displaying
  the semantic version without the Android build number.
- Retain the installed version and build number on the About page.
- Identify debug packages explicitly on the About page.

### Android build and release infrastructure

- Allocate monotonically increasing Android build numbers through
  a shared, protected Git counter.
- Provide controlled local Android builds with bounded Gradle resources.
- Separate signed APK qualification from release publication.
- Promote the exact device-tested APK without recompiling or signing again.
- Support independent artifact verification without publication.

### Validation

- Local debug build 40 and signed qualification build 41 passed
  device acceptance during infrastructure development.
- Counter, promotion and version-display regression tests passed.
- Cross-run verification of the signed build 41 succeeded without
  allocating another build number or publishing a release.
- Signed qualification and device acceptance of version 0.5.1
  remain separate release steps.
- See the [0.5.1 release notes](docs/releases/0.5.1.md).

## 0.5.0+39

### Application localization

- Complete application-owned text in 14 languages, including account, holding, balance, activity, Ghostfolio-NG Cash, Goals and allocation workflows.
- Persist interface-language and regional-format preferences independently, available before login and in Settings.
- Translate visible validation, errors, confirmations and known taxonomy/geographic labels in the current language.
- Preserve session and navigation state, loaded data, filters, editor input, write locks and confirmation safeguards during language changes.
- Preserve financial calculations, currency units, original write precision, API values and user-authored names and notes.

### Connection screen

- Move the centered logo and form higher on smaller screens and bring verification progress, results and Continue into view automatically.
- Dismiss the keyboard when verification starts; retain manual scrolling, entered data and the current inspection across language changes.

### Development validation

- Localization generation, catalog checks, static analysis, formatting and automated regressions passed; the final connection-screen adjustment passed targeted regressions.
- Android debug builds succeeded and the project owner accepted the final candidate on a handset, including layout, scrolling and translations.
- Signed universal APK qualification and upgrade acceptance are separate release steps.
- See the [0.5.0 release notes](docs/releases/0.5.0.md).

## 0.4.0+38 — published

### Ghostfolio-NG Portfolio Goals

- Add a read-only Goals destination after Allocations, exclusively
  for Ghostfolio-NG.
- Display the active target profile, tolerance, portfolio value,
  actual and target allocations, allocation drift and signed deviations.
- Compare the entire portfolio or an individual eligible account
  independently of the global Dashboard filter.
- Reconcile account cash and holdings without double-counting
  synthetic cash.
- Report missing, inconsistent and unsupported financial data explicitly.
- Preserve lazy loading, verified financial contexts and session isolation.
- Refresh visited Goals after confirmed Activity and Account mutations.
- Observe target configuration changes through verified profile reads.

### Navigation

- Keep subsection navigation accessible after shared snapshot refresh
  failures by restricting overlays to section content.
- Preserve standard Ghostfolio navigation without adding NG destinations.

### Validation

- All 1,464 automated Flutter tests passed, including 168 new tests.
- Static analysis, formatting and diff checks passed.
- All 323 development candidate source files were verified before
  release preparation.
- The project owner accepted the Android ARM64 debug candidate on
  standard Ghostfolio and Ghostfolio-NG, including financial
  correspondence with the NG web application.
- Signed universal APK qualification and upgrade acceptance remain
  separate release requirements.
- No dependency, signing configuration or publication workflow changes.
- See the [0.4.0 release notes](docs/releases/0.4.0.md) and
  [Portfolio Goals](docs/portfolio-goals.md).

## 0.3.0+37 — published

### Account management and historical balances

- Add authorized account creation, editing and explicitly confirmed deletion, with validated forms, server-provided currencies and platforms, and read-only reviews.
- Preserve existing balances and tags unless explicitly changed. Managed NG Cash accounts protect their original currency and require reconciliation for balance changes.
- Block account deletion when linked activities exist or their count is unavailable. Recheck permissions and account state before submission.
- Add reviewed historical balance creation, fixed-date editing and deletion for traditional and compatible NG legacy accounts, including explicit same-day replacement.
- Reuse the existing Cash reconciliation workflow for managed daily balance projections.
- Display server-reported Change incl. FX and Return incl. FX after Holdings value in Account Overview, using the maximum performance range and verified portfolio base currency.

### Ghostfolio-NG Cash management

- Add account Cash journals, reviewed manual movements, reconciliations, preferences and atomic server-side transfers.
- Support explicit negative-balance confirmations and revision-aware Cash operations.
- Preserve NG account Cash defaults and distinguish retained, enabled and disabled activity links.
- Support partial account-configuration recovery without duplicate account creation.
- Keep Cash Movements separate from Daily Balances; never reconstruct historical activity movements or invent running balances.
- Preserve GBp and other supported currency subunits in activity CREATE/EDIT and original-unit financial summaries.
- Present reconciliation deletion as an absolute balance rather than a relative movement.
- Show the destination account name and currency in transfer reviews while preserving its internal identity and the original API payload.

### Activity management and financial consistency

- Align standard Ghostfolio CREATE cash-update eligibility with the web client, including account and date restrictions and applicable activity exclusions.
- Keep the standard cash-update checkbox initially unchecked; preserve NG-specific preference behavior.
- Invalidate affected financial views after confirmed activity CREATE, EDIT and DELETE, without additional balance mutations.
- Associate financial responses with a verified profile context, including base currency and performance calculation method.
- Discard incompatible responses and coordinate invalidation across loaded financial views when the context changes.
- Preserve lazy loading, shared requests, account filters, performance range and session isolation.
- Verify initial Holding Detail context and use fresh financial context when opening editors without changing existing transaction currencies.

### Interface and navigation

- Use consistent regional number and date formatting, including Activity Detail totals.
- Limit ordinary displayed price precision to four decimal places while preserving significant small values and original write precision.
- Align Holding Analysis prices by their decimal separator.
- Display quantities without unnecessary trailing fractional zeros.
- Present transaction charges before the final total, with Tax before the total where applicable.
- Simplify Cash cards and use descriptive event labels based on verified source semantics.
- Keep account Edit/Delete actions in Overview and retain short subsection navigation labels.
- Remove the general menu Refresh action while preserving pull-to-refresh and mutation refreshes.
- Correct Android system Back routing through the authenticated session navigator, including propagation of confirmed mutation results.
- Use the theme error color for negative account balances and sign-based colors for performance indicators.

### Dependencies and Android configuration

- Declare intl ^0.20.3 as a direct dependency for regional formatting.
- Enable Android OnBackInvokedCallback in the main application manifest.
- Prepare application version 0.3.0+37 for signed Android distribution.
- Preserve the permanent release certificate, application ID and existing publication workflow.
- See the [0.3.0 release notes](docs/releases/0.3.0.md).

### Validation and known limitations

- The project owner previously reported successful Android checks of account CRUD on standard Ghostfolio and NG.
- Subsequent standard Ghostfolio device checks covered Cash-update eligibility, Daily Balances, activity mutation refreshes, Android Back and account performance.
- P01 passed 448 distinct targeted automated tests, including 34 new regressions in its final completion stage.
- P03/P07 passed 16 Cash UI tests, including five new regressions. Extended Cash qualification covered 210 distinct tests across the initial run and a targeted fixture-correction rerun.
- All 1,296 automated Flutter tests passed, including 72 additional cases compared with the original 1,224-test audit.
- Static analysis, formatting and complete diff checks passed.
- All 39 functional Android checks passed on the ARM64 debug candidate, covering standard Ghostfolio, Ghostfolio-NG, financial context consistency and interface/navigation behavior.
- The consolidated 14-commit source tree exactly matches all 312 qualified files and Git modes.
- Signed universal APK qualification and upgrade acceptance remain separate release requirements.
- Financial context verification observes the profile before and after reads; it does not guarantee an atomic backend snapshot.
- Legacy historical balance upserts have no atomic compare-and-swap or idempotency guarantee.
- Adaptive formatting for very small percentages remains future work.
- Historical LIABILITY device-test limitations remain unchanged.

## 0.2.0+36 — published

- Prepared version 0.2.0+36 for signed Android qualification; no dependency, SDK, signing configuration or publication workflow changes.
- Includes activity EDIT/DELETE, uniform activity reviews and Cash handling, and pull-to-refresh across all 13 financial views. See the [official release notes](docs/releases/0.2.0.md).
- The integrated 0.1.1+35 source passed 598 tests and functional Android checks. Three LIABILITY-specific device cases remain untested because no matching activities were available; automated regression coverage is accepted. LIABILITY editing remains unsupported.
- The project owner completed signed-APK device acceptance and authorized the published 0.2.0 release. Unreleased functionality requires separate acceptance.

## 0.1.1+35 — qualified development candidate (not published)

### Completion of activity management and detail refresh

- Preserved transaction currency through EDIT, including nullable-currency fallback, and made account/note/NG-tax removal explicit according to the inspected API contracts.
- Expanded all numeric prefill without scientific notation or arbitrary rounding; retained exact round-trip backend double values for EDIT.
- Added pull-to-refresh to Account Overview and Balances and Holding Analysis, Asset, Activity and Cash, completing all 13 data views.
- Coordinated account catalog allocation, account detail and financial summary; published holding snapshot and instrument detail together and handled removed positions.
- Reset transaction pagination on refresh and rejected stale session, instrument and pagination responses.
- Removed the unused activity-detail callback and temporary EDIT diagnostic logging; corrected misleading integration-test names.
- Edit availability and the fresh GET response use the shared editor type definition. LIABILITY and unknown types do not enable editing; their display and DELETE authorization remain unchanged.
- The project owner reported successful Android checks of BUY Edit availability, editor operation, DELETE cancellation without mutations and return to the feed in the combined candidate containing this contribution. The three LIABILITY-specific device checks were not run because no such activity was available; their automated regression coverage is accepted for this phase.
- The project owner reported successful Android verification of all 13 pull-to-refresh views in the combined candidate. The feed gesture was also confirmed during the later type-guard smoke check. Standalone automated qualification of this refresh contribution is recorded separately.
- The debug variant uses the separate `io.github.piggei.spookyfolio.debug` application ID. No release publication is implied.

### Added

- Optional Update Cash Balance during activity creation, subject to date and account eligibility.
- A transaction-style activity review with account names instead of internal identifiers.
- Financial review presentation for BUY, SELL, DIVIDEND, FEE and INTEREST.
- Exact decimal multiplication for the displayed gross transaction amount.

### Changed

- Removed unnecessary datasource and account identifier details from the review.
- Removed the obsolete preview-only notice.
- Moved the activity creation status panel immediately above the bottom action area.
- Preserved the existing authenticated save and Ghostfolio-NG Cash confirmation workflows.

### Validation

- Relevant Flutter widget, model, flow and HTTP integration tests passed.
- Flutter static analysis and formatting checks passed.
- Android development builds 0.1.1+33 and 0.1.1+34 were signed with the permanent release certificate and tested on a device. Build 34 includes the relocated status panel.
- At the earlier status-panel milestone, automated tests passed and final device qualification was pending. Subsequent combined-candidate device results and the accepted automated-only LIABILITY checks are recorded in the completion notes above.

This development candidate is not yet a published GitHub Release.

## 0.1.0+31 — 2026-11-29 (integrated development build)

### Added

- Authenticated activity creation with explicit user confirmation.
- Dedicated activity write models, backend capability checks and session-aware coordination.
- Ghostfolio-NG negative Cash balance confirmation handling.
- Android release signing configuration and a controlled GitHub Actions qualification and publication pipeline.

### Validation

- Activity creation and Cash confirmation were covered by automated tests.
- A signed Android 0.1.0 APK was qualified and installed successfully on a device.
- GitHub Actions qualification was performed. No GitHub Release publication is established by this validation.

Spookyfolio is in early development. Entries refer to development Android build numbers, not stable releases. Validation reports distinguish automated checks from on-device checks.

## 0.1.0+29 — 2026-11-23

### Changed

- Replaced the four main destinations with hierarchical navigation: Dashboard (Overview), Portfolio (Holdings, Accounts, Activity), and Settings (Preferences, About).
- Restored the original AppBar version title and its typography, with no section subtitle.
- Added a compact three-dot AppBar menu for section selection and Refresh, with the selected section highlighted.
- Restored the section-specific bottom NavigationBar with subsection icons and labels; Dashboard has no redundant single-item bar.
- Kept horizontal subsection swipes synchronized with the bottom NavigationBar and preserved Android Back and return from detail pages.
- Preserved loaded portfolio data, Activity pagination, account filtering, performance range and remembered subsections across navigation, with isolation when the server or JWT changes.
- Kept Refresh specific to the active data source and disabled it in Settings.
- Updated the application build number to `0.1.0+29`.

### Validation

- Flutter analyze: no issues.
- Flutter tests: 155 passed.
- Formatting and diff checks passed.
- Android device verification completed.

## 0.1.0+28 — 2026-11-22

### Added
- Added read-only transaction detail pages accessible from Activity, account details and holding transactions.
- Added extended transaction information, including account, asset identifiers, comments and converted monetary values.
- Added remote asset lookup and a temporary asset filter in the main Activity section.
- Combined asset filtering with the global account filter.
- Preserved Activity state when opening transaction details and reset temporary asset filters when leaving Activity or changing accounts.
- Updated the application description to "Alternative native mobile client for Ghostfolio."

### Validation
- Flutter analysis completed without issues.
- All 141 automated tests passed.
- Android debug APK compiled successfully.
- Transaction details, asset filtering, account filtering and navigation verified on an Android device.

## 0.1.0+27 — 2026-11-22

### Added
- Added a read-only account detail screen with Overview, Balances and Activity sections.
- Added account balance history with recorded dates, values and optional comments.
- Added account-specific financial activities with lazy loading and pagination.
- Added native swipe navigation between account detail sections.
- Added account detail and balance REST endpoints with response validation.

### Fixed
- Preserved the current navigation destination when changing the global account filter.
- Preserved contextual navigation during portfolio refresh, API errors and retries.
- Prevented stale portfolio snapshots from being reused across server or session changes.

### Validation
- Flutter analysis completed without issues.
- All 101 automated tests passed.
- Account detail navigation, balances, activity and account filtering verified on Android.

## 0.1.0+26 — 2026-11-22

### Changed
- Added native horizontal swipe navigation across Overview, Portfolio, Activity and More.
- Added swipe navigation within Holdings / Accounts and Settings / About.
- Unified hierarchical navigation without duplicate contextual routes or screen transitions.
- Restored the originating main destination when leaving Portfolio or More with Android Back.
- Preserved Activity pagination and cached data across navigation.
- Kept the interactive performance chart's horizontal gestures independent of page navigation.

### Validation
- Flutter navigation, gesture, chart and Activity pagination regression tests passed.
- Flutter analysis completed without issues; all 82 automated tests passed.
- Final navigation behavior confirmed on an Android device.

## 0.1.0+25 — 2026-11-22

### Changed
- Replaced the three holding-analysis metric cards with one compact summary strip.
- Added a responsive stacked layout for narrow displays and enlarged text.
- Preserved server-provided value, allocation and return figures.

### Validation
- Flutter analysis completed without issues.
- All 75 automated tests passed.
- Compact summary layout visually approved during Android testing.

## 0.1.0+24 — 2026-11-21

### Changed
- Reorganized mobile navigation into Overview, Portfolio, Activity and More.
- Introduced contextual bottom navigation for Holdings / Accounts and Settings / About.
- Added hierarchical back navigation to return to the main destinations.
- Made Accounts a read-only overview, retaining account filtering in the global AppBar.
- Added a refresh action for account information.
- Added an About screen with theme-aware branding, app version, repository and license.
- Shortened the application title to display version and build number.

### Validation
- Flutter analysis completed without issues.
- All 73 automated tests passed.
- Navigation and account views verified on an Android device.
- The final abbreviated title still requires verification on the device.

## 0.1.0+23 — 2026-11-21

### Changed
- Made the native Android splash icon theme-aware: distinct light and dark assets, with the dark logo retained.
- Preserved the native Android splash; no secondary branded Flutter startup screen is shown.

### Validation
- Light and dark splash appearance confirmed on an Android device.
- The Android app was checked on a device after the build 23 consolidation.
- The baseline source tree was validated by GitHub Flutter CI (analyze and tests) at infrastructure commit `2d2a194`, which adds only `LICENSE` and the CI workflow to the application baseline `95582ce`. This does not constitute an Android release qualification.

## 0.1.0+22 — 2026-11-21

### Added
- Account overview: account name and platform, original account currency and cash balance, base-currency holdings value, allocation, activity count and dividends where available.
- Account selection from the account overview.

### Validation
- 73 Flutter tests passed on the development machine following the build 22 changes.
- Account overview inspected on an Android device.
- `flutter analyze` reported six informational suggestions, including two in an unused legacy startup component.

## 0.1.0+21 — 2026-11-21

### Added
- Server-side account filtering for portfolio details, performance and activity.
- Shared account selection across financial screens and pagination reset on account change.

### Validation
- Multiple-account filtering confirmed on a device.
- Display of the ROI method set on the Ghostfolio server confirmed.

## 0.1.0+20

### Changed
- Removed the secondary branded Flutter splash from the active startup flow.
- Added a dedicated Android splash icon sized to respect Android 12+ circular masking.

## 0.1.0+19 — experimental, superseded

- Trial of a branded Flutter startup screen; subsequently replaced by the native-only design.

## 0.1.0+18

- Moved holding detail tabs to the bottom and customized the native Android splash.

## 0.1.0+17

- Refined holding performance colors, Analysis content layout and Asset presentation.

## Earlier development

The first development increments established server connectivity, authentication, portfolio overview, historical performance, interactive charts, holdings, account-independent asset details, paginated transactions and theme support. Exact per-build history remains to be reconstructed from verified artifacts.
