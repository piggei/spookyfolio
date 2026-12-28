# Architecture

## Scope

Spookyfolio is a Flutter client that talks directly to Ghostfolio REST endpoints. It does not embed the Ghostfolio web UI or calculate financial performance independently of the server. This document describes the Spookyfolio 0.8.0 source, including security hardening, integrated account management, historical balances, NG Cash, verified financial contexts, read-only NG Portfolio Goals, the NG PnL calendar, application localization and interactive market data.

## Main responsibilities

- **Startup and session:** server selection, authentication, credential storage, session restoration and theme preference.
- **REST client:** authenticated requests, constrained response sizes and timeouts, DTO parsing and explicit errors.
- **Mobile shell:** section navigation, shared portfolio snapshot, selected performance range and account filter.
- **Activity feed:** lazy paginated loading, transaction details and temporary asset filtering; stale result protection after account or session changes.
- **Activity creation:** validated editor, read-only review, explicit authenticated Save action and session-aware write coordination.
- **Cash integration:** optional activity-linked account balance updates and explicit Ghostfolio-NG negative Cash confirmation when required by the backend.
- **Holdings:** positions and an allocation chart from server-provided portfolio data; holding details and transactions.
- **Accounts:** catalog, account details and authorized account mutations, recorded balance history, account-specific Activity and NG Cash, preserving currency distinctions.

## Navigation

[lib/mobile_shell.dart](../lib/mobile_shell.dart) defines two levels:

| Main section | Subsections |
|---|---|
| Dashboard | Overview, Earnings, PnL (NG only), Allocations, Markets |
| Portfolio | Holdings, Accounts, Activity, Goals (NG only) |
| Settings | Preferences, About |

The AppBar uses `AppVersionTitle` as its title and a compact `Icons.more_vert` IconButton to open a Material 3 `MenuAnchor`. The menu lists the three main sections, highlights the selected section without a Refresh action. Each section with multiple destinations has a bottom `NavigationBar` with icons and labels. Dashboard normally renders four subsections for standard Ghostfolio and five for Ghostfolio-NG. Destination visibility also depends on display restrictions and local NG navigation preferences. There is no top TabBar or swipe between main sections.

### Definitions and state

- **`_Section` and `_Destination`** declare section membership, labels and icons. The shell's `pageBuilder` switch registers the existing page widgets. New destinations need localized configuration, page registration and an explicit Refresh policy; the general navigation machinery remains unchanged.
- **`_ShellNavigation`** owns the selected main section, a remembered subsection index per section and a stack of previous sections. Account selection and performance range are separate shell state, not navigation state.
- **`IndexedStack`** holds the section containers and displays only the selected section. Its session-specific key allows retained section state to be discarded when the server or JWT changes.
- **`_SectionPages`** renders a section's destinations. For multiple destinations, it places a `TabBarView` above a bottom `NavigationBar`; for one destination it renders the page directly. It does not load portfolio data.
- **`TabController` and `TabBarView`** coordinate subsection transitions. Each section container owns and disposes its controller. Bottom-bar taps animate the controller; controller changes report the subsection index to `_ShellNavigation`, keeping swipe gestures and the selected bottom-bar item synchronized.
- **`_RetainedPage`** defers building a destination's page until its first activation. Its visited flag is initialized in `initState()` and updated in `didUpdateWidget()`. `AutomaticKeepAliveClientMixin` retains visited pages inside the subsection view; `build()` reads the flag without changing it.

### History and Android Back

Changing to a different section pushes the previous section onto history, except that explicitly selecting Dashboard clears history. Selecting the current section is a no-op. Subsection changes update that section's remembered index without adding history entries.

The shell's `PopScope` closes an open main menu first. Otherwise, when section history exists, Android Back restores its last entry and that section's latest remembered subsection. Repeated section visits can create repeated history entries; subsection selections are remembered per section rather than copied into each history entry. With no menu or section history, the shell allows the route's normal Back handling.

Holding Detail, Account Detail, transaction details and benchmark details use separate Navigator routes. Back returns to the retained shell underneath. Holding Detail keeps its Analysis, Asset and Activity tabs; Account Detail keeps Overview, Balances and Activity. Their internal navigation is separate from `_ShellNavigation`.

## Data lifetime, filtering and Refresh

The shell loads one shared portfolio snapshot containing profile, details and history. Section and subsection selection do not refresh it. Accounts and Activity mount lazily when first selected; visited pages stay mounted, preserving loaded account data, Activity pagination and page state. Navigation also preserves the selected account and performance range.

The account selector is independent of navigation. Changing the account or performance range refreshes the relevant portfolio snapshot without dismantling the section containers. Activity resets pagination when its account changes. Its temporary asset filter can be combined with the account filter, but is cleared when leaving Activity or changing the account or session; ordinary unfiltered pagination survives navigation. See [lib/activity_feed.dart](../lib/activity_feed.dart).

Pull-to-refresh and mutation callbacks update the relevant data source; there is no general menu Refresh action:

| Destination | Refresh behavior |
|---|---|
| Overview, Invested vs Earned or Holdings | Reload the shared profile, portfolio details and performance history |
| Allocations | Reload enriched portfolio details; preserve the current account and share compatible details with the shell |
| PnL (NG only) | Reload the independently verified, unfiltered MAX history and the current Daily NAV monetary interval or calendar percentage request |
| Goals (NG only) | Reload the verified target profile, eligible account catalog and independently filtered portfolio details; no performance history request |
| Markets | Reload benchmarks and eligible sentiment data independently of portfolio values and filters |
| Accounts | Reload the account catalog through its retained page's pull-to-refresh |
| Activity | Refresh the retained feed using its current filters |
| Preferences or About | Local preferences/static app information; no remote refresh is needed |

The snapshot view retains existing page containers during subsequent loading, errors and retries. A server or JWT change resets navigation, account selection, performance range, catalog cache and snapshot state, rebuilds the session-keyed page tree and closes old detail routes and account sheets. Each snapshot request captures its server, JWT, account and range before awaiting, and a session-keyed `FutureBuilder` prevents old results from replacing the new session's data.

## Relevant Ghostfolio REST endpoints

These are requests made by [lib/portfolio_client.dart](../lib/portfolio_client.dart); availability and returned fields depend on the connected server and permissions.

| Purpose | Request |
|---|---|
| User profile | `GET /api/v1/user` |
| Accounts | `GET /api/v1/accounts` |
| Account details | `GET /api/v1/accounts/:id` |
| Account balance history | `GET /api/v1/accounts/:id/balances` |
| Portfolio details | `GET /api/v1/portfolio/details` |
| Performance | `GET /api/v2/portfolio/performance` |
| Activity | `GET /api/v1/activities` |
| Transaction details | `GET /api/v1/activities/:id` |
| Asset lookup | `GET /api/v1/symbols/lookup` |
| Market benchmarks | `GET /api/v1/benchmarks` |
| Benchmark quotations | `GET /api/v1/asset/:dataSource/:symbol` |
| Market capabilities | `GET /api/v1/info` |
| Standard market sentiment | `GET /api/v1/market-data/markets?includeHistoricalData=365` |
| Compatible NG sentiment | `GET /api/v1/market-data/sentiment` |
| Holding detail | `GET /api/v1/portfolio/holding/:dataSource/:symbol` |

The client uses the `accounts` query parameter for portfolio details, performance and Activity filtering. Holding details are portfolio-wide; the Holdings page disables entry to them when an account filter is active rather than displaying global metrics as account-specific metrics. The Accounts catalog itself is not narrowed by the global account filter.

## Detail refresh coordination

Account Overview gestures await account detail, the global account catalog and the complete account activity summary before publishing the refreshed view. Catalog allocation takes precedence over a possibly normalized account-detail allocation. A missing catalog identity or failed required source produces a local error with Retry rather than a partial refresh. The initial route continues to use the account passed by the catalog. Account Balances refreshes only recorded balances; Account Activity reuses its existing feed indicator.

Holding Analysis and Asset share a single pending refresh of portfolio details and instrument detail. The route publishes the matching position and detail together, retains the previous pair only within the same context and explicitly handles a removed position, including a holding-detail 404. Cash requests only portfolio details. No performance formula is synthesized and no independent history request is introduced.

HoldingTransactions owns its scroll view and refresh indicator. Refresh starts at offset zero, preserves exact symbol/dataSource filters, replaces the prior page set on success and invalidates pending pagination via a generation. Session/instrument changes reset both data and indicator context. Refresh errors have an explicit first-page Retry; ordinary pagination errors retry the existing offset. All detail refreshes ignore late responses after context change or disposal.

## Activity write architecture

Activity creation is implemented as a separate mutation workflow. The read-only activity presentation models are not reused as write DTOs.

The main components are:

- `ActivityEditorPage`: collects and validates the activity draft without performing HTTP mutations.
- `ActivityWriteRequest`: validates financial fields and serializes the CREATE payload.
- `ActivityCreateReviewPage`: displays the validated payload, including the gross transaction amount, account name and cash balance selection.
- `ActivityCreateFlow`: owns the validated request, session lease, coordinator and explicit Save action.
- `ActivityCreateCoordinator`: manages the mutation lifecycle and any required Cash confirmation.
- `ActivityManagementService`: checks current write permissions before calling the authenticated HTTP writer.
- `ActivityWriteClient`: performs the actual backend mutation.

The review computes its displayed gross amount from quantity and unit price using decimal arithmetic. This is a presentation calculation, not an independent portfolio performance calculation. Fees and taxes remain separate.

### Backend compatibility

`ActivityBackendCapabilities` distinguishes standard Ghostfolio from Ghostfolio-NG.

Standard Ghostfolio activity creation does not assume Ghostfolio-NG-specific tax or Cash confirmation capabilities. Unsupported fields are rejected rather than silently discarded.

Ghostfolio-NG can return a negative Cash balance confirmation challenge. The client validates that challenge and requires a separate explicit user action before sending the confirmation. The backend remains authoritative for authorization and financial state.

The optional `updateAccountBalance` flag is preserved in the serialized request. Its availability in the editor depends on the activity date, type and account selection.

### Session and mutation safety

- The current authenticated profile is checked before a mutation.
- Session validity is checked after asynchronous authorization.
- The flow prevents duplicate submissions and does not automatically retry uncertain writes.
- A completed mutation is not inferred solely from navigation.
- Cash confirmation is a separate user-authorized operation.

### Editing and deletion

The write DTOs, REST client and management service already provide update and delete infrastructure.

The main Activity feed opens session-aware EDIT and DELETE flows. Confirmed completion returns a typed result and reloads the feed. HTTP 5xx and other ambiguous UPDATE/DELETE outcomes remain distinct from success and trigger read reconciliation when returning to the feed, without resending the mutation. Review and DELETE preview reuse validated/original data without performing mutations. DELETE blocks Back while a mutation is pending. Other activity entry points remain read-only unless supplied a write profile and session lease.

Edit uses the shared editor type definition both for action availability and after loading the fresh activity. Unsupported types, including LIABILITY, remain readable; DELETE is authorized independently. Direct entry into an unsupported editor is handled without an exception or a catalog request.

EDIT preserves the effective transaction currency separately from the instrument currency. If the transaction currency is absent, the read DTO resolves the asset-currency fallback. Numeric prefill expands the shortest round-trip double representation into ordinary decimal notation without monetary rounding. CREATE retains its existing precision bound; EDIT additionally accepts exact round-trip backend doubles.

Update payload intent is explicit: retained accounts are sent by ID, removal sends `accountId: null`, and removed notes send an empty comment. Both inspected backend controllers disconnect a falsy/omitted account; both services normalize empty comments to null. NG tax is a non-null numeric field: retaining or changing tax sends its value, while clearing a previously present tax sends zero. Standard Ghostfolio receives no NG tax field. Omission is not treated as an interchangeable representation for every field.

## Account management

Account writes use separate DTOs and transport in `account_write_models.dart` and `account_write_client.dart`. `AccountManagementService` fetches fresh role permissions and account scopes before every mutation and checks the session again after asynchronous reads. Editor and review routes retain their original server/JWT/account context. A typed result refreshes the account list and shell snapshot, invalidates the account selector cache, and updates or clears the selected account. Confirmed outcomes survive AppBar/system Back through `AccountReviewRoute`.

Deletion reads fresh, unfiltered account detail before preview and again immediately before DELETE. A positive or unavailable activity count blocks submission. The count includes draft activities in both inspected backends. The backend remains authoritative for concurrent activity insertion and other references; GET plus DELETE is not an atomic client operation. A generic 403 is not reported as proof of linked activities; NG conflict explanations are preserved.

Account EDIT explicitly preserves platform ID and notes from a complete detail response. Clearing sends `platformId: null` and `comment: null`; omission of tags preserves them. Balance is omitted unless explicitly selected, so metadata edits do not create a cash-history checkpoint. Numeric input is validated without arbitrary rounding. Managed NG Cash currency and balance changes require backend reconciliation and are not offered by this editor. No Cash-management settings are overwritten.

Transport timeouts, interrupted connections, unverifiable success responses, unexpected IDs and server failures are uncertain outcomes. They never trigger an automatic mutation retry. Returning from an uncertain result reloads the relevant data without claiming that the mutation succeeded. See [Account management](account-management.md) for the UI and contract details.

## Verified financial context

Financial reads associate server-owned values with the observed profile identity, restriction state, authorizing permissions, scopes, base currency and performance calculation method. The shared FinancialRead helper observes the profile before and after the data request, discards incompatible results and permits bounded retries. The subscription-dialog presentation hint is excluded from authorization comparison; actual grants and unknown permissions remain included.

MobileShell coordinates incompatible financial contexts across the shared portfolio snapshot, account catalog, Allocations and visited NG Goals. Already verified compatible responses are reused. Ordinary refreshes remain local; unvisited sections are not eagerly loaded. Context invalidation is separate from activity mutation invalidation.

Account Overview, Daily Balances, Holding Detail and Activity Detail preserve the distinction between portfolio-base values and original account or transaction units. Initial Holding Detail loading verifies the inherited context before combining financial information. Editor opening uses current context where applicable without silently changing existing transaction currencies.

Session, request and context checks prevent obsolete asynchronous responses from replacing current data. No polling or client-side financial conversion is introduced.

This design detects observable profile changes. It cannot guarantee atomic backend reads or detect every possible intervening context change.

## Android session navigation

The authenticated session navigator receives system Back through NavigatorPopHandler. The inner navigator handles detail routes and protected review flows before the outer route can exit the application. Confirmed mutation results are preserved when returning through Back.

The main Android manifest enables OnBackInvokedCallback. The debug and profile manifests do not override that setting.

The project owner confirmed Android Back behavior on the final integrated debug candidate, including detail routes, editors, reviews and propagation of confirmed mutation results.

## Localization and regional formatting

`AppLocaleController` persists interface-language and regional-format preferences independently. `MaterialApp` uses the language preference with application and framework localization delegates; `RegionalFormatScope` exposes the formatting preference to `DisplayFormat`. Both settings may follow the device. Unsupported interface languages fall back to English.

Application-owned labels and messages are resolved from the current `AppLocalizations` during rendering. Retained error and review state stores semantic kinds or original data, so visible validation, errors and confirmations can change language without clearing editors, refetching loaded views or resubmitting writes. Known backend taxonomy codes are translated at the presentation boundary; unknown codes, custom names and notes retain their original content.

The shared display formatting layer uses the direct intl dependency for locale-aware monetary values, quantities, percentages and dates, independently of interface language. Display rounding does not alter original transaction values, input controllers or write precision. Existing currency subunits retain their case and meaning. Changing language or regional format does not perform currency conversion.

## Financial data invariants

1. Display server-provided performance values and calculation method; do not calculate ROI, ROAI or PnL independently in the client. The NG PnL calendar aggregates authoritative Daily NAV monetary amounts and requests period returns from NG. Only older NG servers without the Daily NAV endpoint use consecutive cumulative differences; unavailable values never trigger fallback.
2. Preserve absent or restricted numbers as unavailable, not zero.
3. Distinguish account cash in its own currency from holdings value in the portfolio base currency; never sum unlike currencies without a documented conversion.
4. Use server-side account filtering for portfolio details, performance and Activity.
5. Reset Activity pagination and reject stale responses after an account or session change.

Standard Ghostfolio capabilities remain separate from Ghostfolio-NG extensions. Additional financial features require review of the applicable backend contracts and financial semantics. See the [Roadmap](roadmap.md).

## Native resources

Android has its own startup splash, selected before Flutter initialization. Separate icon resources serve system light and dark themes. Native selection follows Android system appearance, independently of the user-selected Flutter theme.

## Verification

Navigation regression coverage is in [test/mobile_shell_test.dart](../test/mobile_shell_test.dart), with theme and Refresh integration in [test/theme_refresh_test.dart](../test/theme_refresh_test.dart). Validation history and development build status are recorded in the [Changelog](../CHANGELOG.md).

Use `flutter analyze`, sequential `flutter test --concurrency=1`, then a device build and functional tests. A passing unit/widget suite does not prove Android lifecycle, authentication or financial API behavior on a device.


## NG Cash management

`cash_models`, `cash_client` and `cash_service` separate exact string DTOs, bounded authenticated transport and fresh revision/permission checks. `cash_review_page` owns explicit confirmation and uncertain outcomes; `cash_page` renders the server journal and daily projection without an accounting engine. Account setup retains a successful account identity across partial Cash configuration. `activity_financial_summary` performs only exact original-unit presentation arithmetic, with no FX or invented persisted Cash effect. Contracts and capability limitations are documented in [NG Cash](ng-cash-management.md).

## Historical balances

Reviewed legacy balance mutations and the managed Cash reconciliation shortcut are implemented as a separate contribution. API contracts, precision, date handling, concurrency limits and refresh coordination are documented in [historical balances](historical-balances.md). The integrated debug candidate passed the reported Daily Balances and managed Cash reconciliation checks. Signed release qualification remains separate.

## Review and operation-card layout

Activity and Cash operation cards keep date and type in a single Row; long type labels ellipsize without moving to a second line. Activity Feed and Account Activity share ActivityCard with HoldingTransactions. Holding Cash is a position summary, not an operation list. Reviews place summary and messages before adjacent Back/confirmation controls with an 8 px gap, within the same scrollable content. Geometry regressions measure actual positions at Android-sized viewports, rather than assuming footer placement or checking widget existence alone.


## NG PnL calendar

PnL is NG-only and portfolio-wide, independent of global range and account filters. Monetary calendar aggregation uses the read-only `POST /api/v2/portfolio/performance/daily` endpoint, with the MAX chart serving as an inception/navigation reference. A legacy cumulative-difference fallback is restricted to unsupported endpoint status codes. Percentage mode uses the read-only NG calendar POST. Shared verified financial context, session and request revisions prevent obsolete results from being committed. The calendar retains state only in memory. See [NG PnL](portfolio-pnl.md) for limitations and qualification requirements.

## NG Portfolio Goals

The Goals destination is registered in the Portfolio section only for Ghostfolio-NG, subject to its local visibility preference and existing display restrictions.
The shell owns its lazy request lifecycle, independent account
selection and request revisions.

- `portfolio_targets_models.dart` parses the configured target profile.
- `portfolio_targets_calculator.dart` calculates and reconciles
  allocation comparisons from server-provided valuations.
- `portfolio_targets_service.dart` coordinates verified profile,
  eligible account catalog and portfolio detail reads.
- `portfolio_targets_page.dart` renders read-only comparisons,
  account selection, local retry and pull-to-refresh.

Goals uses the active global target even when comparing a
single account. It is independent of the global Dashboard
account filter and performance range.

Confirmed financial mutations invalidate previously visited
Goals. Session, edition and request revisions prevent obsolete
results from being published. Obsolete reads are checked
between asynchronous stages.

Shared snapshot loading and error overlays are restricted to affected
financial views. Settings and sign-out remain available even before the
initial remote snapshot completes. Observed authorization changes invalidate
incompatible retained data and request revisions.

Portfolio performance remains server-calculated. The local
Goals calculation is an allocation comparison, not a new
ROI, ROAI, PnL or FX calculation engine.

See [Portfolio Goals](portfolio-goals.md) for permissions,
financial semantics and known limitations.

## Security and session boundaries

Logout invalidates the session lease and removes authenticated UI before
persistent credential cleanup completes. The store attempts two independent
logout markers, then verifies removal of the stored credential; an unconfirmed
cleanup blocks silent restoration when a marker survives. Simultaneous failure
of both guards and credential deletion cannot be guaranteed to survive restart.

The connection inspection result is bound to the selected address and request
generation. HTTP remains limited to literal private/loopback IPv4 hosts; this
is not an encrypted transport or an authenticated server identity. See
[connection security](connection-security.md) and [native privacy](native-privacy.md).


## Markets and benchmark details

The retained Markets page owns independently loaded benchmark
and sentiment state. Its lifetime does not depend on the
portfolio snapshot or account selector.

The read-only market service selects the applicable sentiment
contract using the connected server's capabilities and observed
permissions. Restricted history is not presented as a failed
network request.

Benchmark details load authenticated asset history on demand.
The shared HoldingPriceChart supports a market-only mode
without average-cost series or portfolio metrics.

Historical range selection and observed price extrema are
computed locally from the returned quotations. No independent
financial performance calculation or FX conversion is applied.

Session leases and request revisions prevent obsolete responses
from replacing current market data.

See [Markets](markets.md) for the applicable API contracts,
visibility rules and limitations.
