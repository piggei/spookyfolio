# Architecture

## Scope

Spookyfolio is a Flutter client that talks directly to Ghostfolio REST endpoints. It does not embed the Ghostfolio web UI or calculate financial performance independently of the server. The navigation and activity creation workflows described here are implemented in the `0.1.1+35` development candidate.

## Main responsibilities

- **Startup and session:** server selection, authentication, credential storage, session restoration and theme preference.
- **REST client:** authenticated requests, constrained response sizes and timeouts, DTO parsing and explicit errors.
- **Mobile shell:** section navigation, shared portfolio snapshot, selected performance range and account filter.
- **Activity feed:** lazy paginated loading, transaction details and temporary asset filtering; stale result protection after account or session changes.
- **Activity creation:** validated editor, read-only review, explicit authenticated Save action and session-aware write coordination.
- **Cash integration:** optional activity-linked account balance updates and explicit Ghostfolio-NG negative Cash confirmation when required by the backend.
- **Holdings:** positions and an allocation chart from server-provided portfolio data; holding details and transactions.
- **Accounts:** catalog and read-only details, recorded balance history and account-specific Activity, preserving currency distinctions.

## Navigation

[lib/mobile_shell.dart](../lib/mobile_shell.dart) defines two levels:

| Main section | Subsections |
|---|---|
| Dashboard | Overview, Allocations, Invested vs Earned |
| Portfolio | Holdings, Accounts, Activity |
| Settings | Preferences, About |

The AppBar uses `AppVersionTitle` as its title and a compact `Icons.more_vert` IconButton to open a Material 3 `MenuAnchor`. The menu lists the three main sections, highlights the selected section and offers Refresh. Each section with multiple destinations has a bottom `NavigationBar` with icons and labels. Dashboard renders its three subsections with the same retained navigation mechanism. There is no top TabBar or swipe between main sections.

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

Holding Detail, Account Detail and transaction details remain separate Navigator routes. Back returns to the retained shell underneath. Holding Detail keeps its Analysis, Asset and Activity tabs; Account Detail keeps Overview, Balances and Activity. Their internal navigation is separate from `_ShellNavigation`.

## Data lifetime, filtering and Refresh

The shell loads one shared portfolio snapshot containing profile, details and history. Section and subsection selection do not refresh it. Accounts and Activity mount lazily when first selected; visited pages stay mounted, preserving loaded account data, Activity pagination and page state. Navigation also preserves the selected account and performance range.

The account selector is independent of navigation. Changing the account or performance range refreshes the relevant portfolio snapshot without dismantling the section containers. Activity resets pagination when its account changes. Its temporary asset filter can be combined with the account filter, but is cleared when leaving Activity or changing the account or session; ordinary unfiltered pagination survives navigation. See [lib/activity_feed.dart](../lib/activity_feed.dart).

Refresh dispatches according to the active destination:

| Destination | Refresh behavior |
|---|---|
| Overview, Invested vs Earned or Holdings | Reload the shared profile, portfolio details and performance history |
| Allocations | Reload enriched portfolio details; preserve the current account and share compatible details with the shell |
| Accounts | Increment the embedded Accounts page's refresh revision to reload its catalog |
| Activity | Refresh the retained feed using its current filters |
| Preferences or About | Refresh is disabled |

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

The main Activity feed opens session-aware EDIT and DELETE flows. Confirmed completion returns a typed result and reloads the feed. Review and DELETE preview reuse validated/original data without performing mutations. DELETE blocks Back while a mutation is pending. Other activity entry points remain read-only unless supplied a write profile and session lease.

Edit uses the shared editor type definition both for action availability and after loading the fresh activity. Unsupported types, including LIABILITY, remain readable; DELETE is authorized independently. Direct entry into an unsupported editor is handled without an exception or a catalog request.

EDIT preserves the effective transaction currency separately from the instrument currency. If the transaction currency is absent, the read DTO resolves the asset-currency fallback. Numeric prefill expands the shortest round-trip double representation into ordinary decimal notation without monetary rounding. CREATE retains its existing precision bound; EDIT additionally accepts exact round-trip backend doubles.

Update payload intent is explicit: retained accounts are sent by ID, removal sends `accountId: null`, and removed notes send an empty comment. Both inspected backend controllers disconnect a falsy/omitted account; both services normalize empty comments to null. NG tax is a non-null numeric field: retaining or changing tax sends its value, while clearing a previously present tax sends zero. Standard Ghostfolio receives no NG tax field. Omission is not treated as an interchangeable representation for every field.

## Financial data invariants

1. Display server-provided performance values and calculation method; do not calculate ROI, ROAI or PnL independently in the client. Dedicated advanced analysis screens are future work.
2. Preserve absent or restricted numbers as unavailable, not zero.
3. Distinguish account cash in its own currency from holdings value in the portfolio base currency; never sum unlike currencies without a documented conversion.
4. Use server-side account filtering for portfolio details, performance and Activity.
5. Reset Activity pagination and reject stale responses after an account or session change.

The next functional phase uses only information and REST capabilities available in standard Ghostfolio. Additional Ghostfolio-NG extensions require separate evaluation. Activity creation already includes the supported NG-specific tax and Cash confirmation integration. See the [Roadmap](roadmap.md).

## Native resources

Android has its own startup splash, selected before Flutter initialization. Separate icon resources serve system light and dark themes. Native selection follows Android system appearance, independently of the user-selected Flutter theme.

## Verification

Navigation regression coverage is in [test/mobile_shell_test.dart](../test/mobile_shell_test.dart), with theme and Refresh integration in [test/theme_refresh_test.dart](../test/theme_refresh_test.dart). Validation history and development build status are recorded in the [Changelog](../CHANGELOG.md).

Use `flutter analyze`, sequential `flutter test --concurrency=1`, then a device build and functional tests. A passing unit/widget suite does not prove Android lifecycle, authentication or financial API behavior on a device.
