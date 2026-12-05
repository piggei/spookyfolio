# NG Cash management

NG Cash management is included in Spookyfolio 0.3.0. Imports, exports, broker synchronization and Google Play distribution are outside its scope.

## Sources and financial contract

The inspected NG API is commit `73d64a5097a365a7301e052f50696f068b5c15c3` (3.101.0 distribution). Standard Ghostfolio is inspected at `2823510bf4930c974a7681ba8eb45584c190e775`. No backend source changes are part of this candidate.

Cash snapshots use `/api/v1/account/:id/cash`; the singular `account` route differs from account CRUD `/api/v1/accounts`. The journal contains individually dated/sequenced events. `balances` is the server's daily projection, not a list of deposits and withdrawals. This API provides no event-level running balance, so the client does not calculate one. The current balance is taken from the server projection.

Amounts in Cash event DTOs are exact decimal strings, with server limits of 35 integer and 30 fractional digits. `MOVEMENT.amount` is relative and signed; `CHECKPOINT.balance` is absolute. Event amounts are gross of a separate fee: `toSnapshot` explicitly restores the stored gross amount after using the net amount for its calculator representation. Editing a note must preserve both original amount and fee. Economic classification is optional, never inferred, and applies only to manual MOVEMENTs.

Activity quantity is dimensionless. Raw unit price, fee and NG tax use the effective transaction currency (`activity.currency ?? assetProfile.currency`). Converted asset-profile and portfolio-base fields use their own declared units and are not inputs to writes or transaction summaries. GBp, ZAc, ILA and USX preserve their case and meaning; no client-side FX or subunit conversion is performed. BUY total cost is gross plus fee and tax; SELL net proceeds, dividends and interest subtract charges. Other activity types have no guessed formula. These original-unit summaries are not claims about a persisted Cash movement.

## Activity integration

The account catalog preserves optional Cash preferences and opening dates. Missing older NG properties remain unavailable rather than breaking all account views. CREATE uses the selected managed account preference as its initial checkbox value; untouched managed CREATE omits `updateAccountBalance`, allowing the backend default. Explicit choices survive subsequent form changes.

GET `/api/v1/activities/:id` provides the authoritative `updateAccountBalance` link state. EDIT preloads that state, independently of the current account default. An untouched EDIT omits the property; explicit true and false remain distinct. Unknown historical state is shown as unknown and preserved by omission. Moving a linked activity to an unactivated destination or invalid managed date requires correction or explicit detachment. Existing linked operations retain original units and values. The backend performs synchronization atomically with activity CREATE/PUT/DELETE; the client sends no supplementary Cash event.

Negative-cash EDIT can require separate explicit approvals for known source and destination accounts. Approved revisions accumulate without automatically retrying. Repeated challenges for an already-approved account require a fresh review rather than unbounded submissions. Standard Ghostfolio keeps its POST flag and receives no unsupported NG PUT Cash flag or tax fields.

For standard Ghostfolio, the CREATE cash-update option starts unchecked and follows the inspected web eligibility rules, including the selected account, current date and applicable activity exclusions. An ordinary activity does not necessarily create a Daily Balances record. The mobile client never synthesizes missing records.

Confirmed activity mutations refresh affected loaded financial views. This is a read-side invalidation mechanism, not a supplementary Cash or balance mutation.

## Account setup and partial success

New eligible NG account forms propose Enable Cash Management, Always update cash balance and Include cash in portfolio, all enabled; these are explicit mobile defaults authorized for this candidate, not claimed to be fields in the current web create-account DTO. The inspected web account dialog only saves account metadata; the separate web Cash component changes preferences.

Activation follows GET of the provisional Cash snapshot, followed by explicit PUT preferences with the reviewed revision. For a legacy account revision zero, the backend copies each historic balance to a dated CHECKPOINT in the same transaction. A GET never activates management. This preserves history and does not invent activity movements. POST `/cash/open` is a distinct explicit opening contract and is not used to overwrite legacy history.

Account CRUD and Cash configuration are separate requests. After the account mutation succeeds, its ID is retained immediately. A subsequent Cash error produces a partial-success message containing that ID. Recovery can resume only Cash configuration after fresh reads; it never repeats POST account or automatically deletes the account. Unknown outcomes are not retried automatically. Older NG responses lacking a requested preference cannot silently claim configuration success.

Managed account metadata can be edited; currency and direct balance updates stay locked. Cash preferences can be reviewed and saved, and balance changes use reconciliation. No switch claims to disable or erase an existing ledger.

DELETE account is blocked if activities exist or their count is unavailable. NG manual Cash events, reconciliations and daily balances cascade if the server allows account deletion; linked transfer references may cause HTTP 409. The preview explicitly describes these consequences. No client bypass is used; final concurrent ownership/FK checks belong to the backend.

## Cash UI and operations

The NG account detail retains Overview, Balances and Activity and adds Cash. The Cash title has the approved plus icon. Editors lead to read-only summary cards, Back precedes Save/Delete, pending mutations block navigation and duplicates, and Done refreshes the ledger and account/portfolio data while retaining the current section and filter. System Back after a verified result also propagates reconciliation. Pull-to-refresh reuses a pending load and avoids a second spinner.

Manual deposits and withdrawals use POST events; reconciliation uses CHECKPOINT. PUT/DELETE events recheck revision and manual-event identity before writing. Linked `orderId`, `transferId` and transfer-counterparty events are protected and remain consultable. Activity links open the source detail; transfer references and counterparties are displayed without offering unsupported edit/delete operations.

Transfers use one POST `/api/v1/account/transfer-balance`, never two independent movements. Its current DTO accepts numeric source amount and two account IDs, plus confirmation/revision data. Date is today on the server, fee is zero, FX belongs to the backend, and both managed and legacy destinations are supported by that backend. No arbitrary historical date, fee or estimated destination amount is offered. Numeric serialization is restricted to amounts that survive the API's JavaScript-number boundary exactly. Client preflight checks both snapshots; the backend serializes both accounts atomically. Its normal transfer DTO does not promise a general expected-revision CAS; `cashRevisions` participates in negative-balance confirmation, so preflight cannot replace backend transaction checks.

Reconciliation DELETE reviews identify CHECKPOINT events as Reconciliation and display Absolute balance, without nonapplicable fee or classification fields. The original event identity and DELETE contract remain unchanged.

Transfer reviews display the selected destination account name and its currency instead of the technical account ID. The ID remains authoritative internally, including for accounts with duplicate names. A mismatch between catalog and destination snapshot currencies blocks the review. Accounts with identical names and currencies remain visually indistinguishable in the existing selector.

## Capabilities and errors

Distribution identity alone does not establish endpoint support. A real authenticated Cash GET validates snapshot shape. A Cash 404/405 is classified as an unsupported route only after verifying that the account itself still exists. Authorization, network/server failures, missing accounts and incompatible responses remain distinct errors. Optional newer properties are not sent indiscriminately to older NG. Standard servers receive no Cash requests through this UI.

Cash writes require fresh `updateAccount` permission, `account:update` and `portfolio:read:values` scopes, unrestricted view and a live originating session. Reads require `account:read` and value-read scope. Server, token, lease, account, reviewed command and revision remain bound to the operation. Redirects are disabled, responses are bounded, and timeouts/network/5xx/unverifiable successes are uncertain outcomes rather than retry instructions.

## Synthetic historical regression

The permanent synthetic `prova 2` regression contains a CHECKPOINT at 1844 and an activity-linked MOVEMENT at -99 on the same day. The authoritative projection has one daily balance, 1745. Earlier synthetic activity history is not recreated as Cash events. No user export or portfolio data is embedded in the repository.

Automated qualification and Android acceptance are distinct. Standard and NG account CRUD plus prior UI alignment were reported accepted by the project owner. Later standard Ghostfolio checks also covered cash-update eligibility, Daily Balances and activity-driven refreshes.

The P03/P07 Cash UI qualification passed 16 tests, including five new regressions. Extended Cash qualification covered 210 distinct tests across the initial run and a targeted fixture-correction rerun. The integrated development candidate passed all 1,296 automated Flutter tests, static analysis and formatting checks. The project owner completed all 39 functional Android checks on the ARM64 debug candidate using standard Ghostfolio and Ghostfolio-NG, with no reported anomalies. The consolidated source tree was verified against all 312 qualified files and Git modes. Signed universal APK qualification and upgrade acceptance remain separate release requirements.

See the [Changelog](../CHANGELOG.md) for cumulative qualification status.

## Android review refinements

Account Cash balances use the theme error color only when negative; positive, zero and unavailable values retain ordinary text color. This policy does not recolor portfolio performance indicators.

Cash event amounts linked to activities already include the activity charges; the journal displays “Includes activity charges” instead of a misleading zero fee. Manual event fees remain separate according to the API. Event titles reflect explicit classifications and links; unclassified signs alone never imply deposits or withdrawals. Activity types come from lazy, session-bound source reads with at most two concurrent lookups, cached per refresh; unavailable or unauthorized source metadata keeps the neutral Cash movement label.

Cash reviews place the summary card, status, Back and confirmation in one scrollable column with an 8-pixel button gap. Account Edit/Delete actions are restricted to Overview. Daily Balances keeps the short Balances navigation label and distinguishes recorded traditional balances from managed daily projections; Cash Movements is the separate event journal. Reviewed historical balance CRUD for traditional/compatible legacy accounts and a managed-account reconciliation shortcut are implemented in Spookyfolio 0.3.0; see [historical balances](historical-balances.md).

The Cash journal header retains movement count and current balance. Automatic opening metadata and placeholder dates are hidden; explicit nonautomatic opening data remain visible. Cash preferences uses a settings icon next to Add, with the same authorization and tooltip. Cards render date — descriptive type in one row, amount (explicit absolute balance for a checkpoint), nonzero manual fee, available classification and nonempty notes. Sequences, identifiers, zero fees and absent classifications are not presented. Linked charges stay included in the server amount, and linked editing protections are unchanged. Account Detail uses section pull-to-refresh rather than an AppBar refresh action.
