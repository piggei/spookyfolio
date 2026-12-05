# Account management

Account management is included in Spookyfolio 0.3.0. The project owner previously accepted account CRUD on standard Ghostfolio and Ghostfolio-NG. The final integrated debug candidate also passed the account performance, financial refresh and currency-context device checks.

## User flow

The Accounts list provides an **Add account** plus icon beside its title, using the Activity Feed header layout, when the current session can create accounts. Account Detail provides independent **Edit account** and **Delete account** actions. As with activities, forms collect the draft, a separate review presents the values, and only explicit Save or permanent-delete confirmation sends a mutation. All account reviews use one scrollable column: summary card, validation/warning messages, then adjacent full-width actions separated by 8 px. CREATE/EDIT place **Back to editor** immediately above **Save account**; DELETE places **Back to account** immediately above **Delete account**. There is no separate Save footer or message between the actions. Review and cancellation perform no writes. Back after a confirmed mutation returns its result and refreshes the list.

Fields are name, currency, optional platform, notes and an optional cash balance. Currencies and platforms come from the connected server. Derived currency codes such as `GBp` and `ZAc` retain their exact case and unit; no scaling to `GBP` or `ZAR` is performed. Existing platforms that are absent from the returned catalog are retained unless explicitly changed. Notes can be cleared; platform associations can be removed. Existing account tags are preserved, not edited by this form.

Initial cash balance is optional. EDIT preserves the current cash balance by default; selecting **Update current cash balance** records the entered value for today. This is not a conversion or a historical balance editor. Changing account currency does not convert balances or activities. For managed Ghostfolio-NG Cash accounts, currency is fixed and balance changes require reconciliation; name, notes and platform remain editable.

DELETE preview shows a clear warning and no confirmation button if activities exist or their count is unavailable. Fresh data is checked again after explicit confirmation. Empty accounts can be deleted, including their balance history, which is stated in the preview. Backend constraints may additionally block references such as NG Cash transfers. No activities are deleted or detached automatically.

## Authorization and safety

Each operation requires its own `createAccount` / `updateAccount` / `deleteAccount` permission, corresponding `account:create` / `account:update` / `account:delete` scope and a valid unrestricted application session. Profile permissions are fetched again before mutation. The backend enforces ownership, permissions and constraints.

Pending reads and writes stay bound to the originating server, token, session lease and account. A fresh metadata change blocks stale EDIT/DELETE; explicit cash updates also check for concurrent balance changes. Duplicate submissions and Back during a pending mutation are blocked. No network error, 5xx, malformed success or uncertain response causes an automatic retry.

After confirmed completion, Accounts and the shell reload server-owned data. The selector catalog is invalidated; renaming updates the active filter label and deleting the selected account clears its filter. Returning from an uncertain mutation reconciles the data and clears a potentially invalid target filter without displaying a success claim.

## Account Overview and performance

Account Overview displays Holdings value followed by Change incl. FX and Return incl. FX. Both performance indicators use the server-reported account performance for the maximum range, consistent with the inspected web client. Positive and negative performance use sign-based colors; unavailable values are not invented.

Cash balance remains denominated in the original account currency. Portfolio-converted holdings, dividends, interest and monetary performance use the verified portfolio base currency.

Account Detail actions remain restricted to Overview. Balances, Activity and the NG-only Cash journal remain separate subsections.

## Financial context and refresh

The account catalog, financial summary, performance and balance reads verify the applicable profile context. Data from incompatible contexts are not combined.

A detected change of base currency or performance calculation method invalidates affected loaded financial views. Ordinary refreshes preserve their local scope. Shared requests, lazy loading, selected accounts and performance range are retained.

Confirmed activity mutations also invalidate affected account and portfolio data. This refresh mechanism does not create additional financial writes or synthesize missing balance records.

Editors use the current verified opening context where applicable. Existing account and transaction currencies remain unchanged unless explicitly edited through a supported operation.

Profile observations before and after financial reads detect observable context changes, but cannot provide an atomic backend snapshot.

## Inspected API contracts

Primary sources were the local backend code, without modifying either server:

- Standard Ghostfolio: `2823510bf4930c974a7681ba8eb45584c190e775`.
- Ghostfolio-NG initial CRUD inspection: `40e2798ef1ba6835256b7f6e5ecde4ffec95933a`; Cash extension reverified at `73d64a5097a365a7301e052f50696f068b5c15c3`.
- `apps/api/src/app/endpoints/accounts/accounts.controller.ts`.
- `libs/common/src/lib/dtos/create-account.dto.ts` and `update-account.dto.ts`.
- `apps/api/src/services/account/account.service.ts`.
- `apps/api/src/app/portfolio/portfolio.service.ts` and `prisma/schema.prisma`.

Reads use GET `/api/v1/accounts/:id`, `/api/v1/info` and `/api/v1/platforms`. Writes use POST `/api/v1/accounts`, PUT `/api/v1/accounts/:id` (including matching body ID) and DELETE `/api/v1/accounts/:id`. Both inspected controllers return an account object, including its identity, after successful mutations. An unverifiable response is not treated as confirmed success.

## Validation

Regression coverage is in `account_management_test.dart`, `account_management_ui_test.dart` and `account_management_shell_test.dart`, alongside existing account/detail/refresh and activity regressions. The final P01 completion passed 448 distinct targeted automated tests, including 34 new regressions. Earlier standard Ghostfolio Android checks of account performance and refresh were reported successful. The integrated development candidate passed all 1,296 automated Flutter tests, static analysis and formatting checks. The project owner completed all 39 functional Android checks on the ARM64 debug candidate using standard Ghostfolio and Ghostfolio-NG, with no reported anomalies. The consolidated source tree was verified against all 312 qualified files and Git modes. Signed universal APK qualification and upgrade acceptance remain separate release requirements. See the [Changelog](../CHANGELOG.md).
