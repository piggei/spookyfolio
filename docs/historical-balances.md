# Historical account balances

Traditional Ghostfolio and compatible NG legacy accounts support reviewed creation, editing and deletion in Daily Balances. The account currency is fixed; EDIT keeps the original date. Existing comments are displayed and preserved, without adding a comment editor.

## Verified API

Read `GET /api/v1/accounts/:id/balances`; save `POST` to that collection with `{date: "YYYY-MM-DD", balance: number}`; delete `DELETE /api/v1/accounts/:id/balances/:balanceId`. There is no date-changing PUT or PATCH. POST is an upsert: an existing day is explicitly reviewed as a replacement with its old and new values. The client never simulates moving a date through DELETE/CREATE. Omitted comments preserve existing backend comments.

Writes require unrestricted account/value read access, `account:update` and `createAccountBalance` or independently `deleteAccountBalance`. Each review and submission reloads permissions, account currency, Cash mode and the selected record. Changed or newly duplicated records stop the operation. Backend ownership and deletion constraints remain authoritative.

## Financial boundaries

Amounts are absolute balances, not movements. Decimal inputs must survive the backend JSON-number boundary without changing their canonical decimal representation; tiny values remain visible. Zero and negative balances are allowed. Only negative balances use the theme error color. Civil dates are sent unchanged and backend UTC-midnight records are not shifted to local time. Future dates and years before 0100 are rejected: the verified backend's Date.UTC year handling cannot preserve years 0000–0099.

Legacy APIs provide no compare-and-swap or idempotency key. A final fresh read reduces conflicts but cannot make the read/write interval atomic. Even new-day reviews explain that saving sets or replaces that day's balance. A timeout, server failure or unverifiable success is treated as uncertain, never automatically retried; return and refresh before deciding what happened.

## Managed NG Cash

Daily Balances are projections of the Cash journal. There are no direct projection Edit/Delete actions. The plus button opens the existing Cash editor in CHECKPOINT mode, sharing its service, review, revision checks and confirmations. The page explains the projection source; Cash event changes remain in Cash. Read-only Cash detection uses persisted revision and account metadata; forbidden, unavailable or inconsistent mode checks never grant legacy write access.

## Refresh and session isolation

Confirmed changes and reconciliation after uncertain outcomes reload Daily Balances and authoritative Account Overview, refresh the mounted Cash journal when relevant, and invalidate account catalogs and the shared portfolio/allocation snapshot. Account filter and active section remain selected. Editing an older checkpoint never substitutes that value for current balance; removing the last record displays the backend's resulting zero or unavailable value. Pending requests block duplicate submissions and navigation; changed sessions cannot submit or publish stale results.

This functionality is included in Spookyfolio 0.3.0. It requires no backend changes. The integrated debug candidate passed the reported Daily Balances and Cash reconciliation device checks. The legacy concurrency limitations described above remain applicable.
