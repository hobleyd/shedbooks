# Project Context

## Overview
This solution implements a **Flutter Clean Architecture API** with a **Flutter web frontend**.
The backend follows a **Contract-First** design using **OpenAPI** (for REST endpoints).

Authentication is handled through **Microsoft Entra ID**.

## Technology Stack
- Flutter (web frontend + Dart/Shelf backend server)
- PostgreSQL database (postgres Dart package v3.3.0 — use `Pool`, `Sql.named()`, `TxSession`, `runTx`)
- Docker Compose for local dev and production deployment
- nginx for TLS termination — proxies `/api/` → Dart server on port 8080; client uses `API_URL=/api`
- Microsoft Entra ID for authentication (JWT validation via `dart_jsonwebtoken`; client login via `msal-browser`, wrapped in `client/lib/auth/msal_web.dart`)

## Coding Standards
- **Principles**:SOLID, DRY (Don't Repeat Yourself), KISS (Keep It Simple, Stupid), YAGNI (You Aren't Gonna Need It), SoC (Separation of Concerns)
- Use explicit types rather than var for clarity
- All public methods must have XML documentation
- SQL files must include parameter documentation
- Unit tests follow Arrange-Act-Assert pattern
- Integration tests use real database in Docker container

## Unit Testing
1. Create Unit tests when new Appplication & Infrastructure methods are created.
2. Following AAA practice
3. Only proceed to next step when unit tests are passed.

## Secure Development Guide - OWASP Top 10
1. SQL injection prevention
2. A01:2021-Broken Access Control
3. A03:2021-Injection 
4. A04:2021-Insecure Design
5. A05:2021-Security Misconfiguration
6. A06:2021-Vulnerable and Outdated Components 
7. A07:2021-Identification and Authentication Failures 
8. A08:2021-Software and Data Integrity Failures 
9. A09:2021-Security Logging and Monitoring Failures 
10. A10:2021-Server-Side Request Forgery 

## Architecture Layers
- Entities, Value Objects, Domain Events, Aggregates
- Interfaces for Repositories, Services, and Unit of Work

## Multi-tenancy
- Every table has an `entity_id` column. All queries must be scoped to the authenticated entity.
- The server never trusts a raw Entra claim directly — `EntraJwtVerifier`
  (`server/lib/infrastructure/auth/multi_issuer_jwt.dart`) verifies the token,
  resolves `entity_id` from the token's `tid` claim via
  `entity_details.entra_tenant_id` (migration 059), and normalises everything
  into this app's canonical claim keys before it reaches
  `request.context['auth.claims']`: `https://shedbooks.com/entity_id`, `sub`
  (Entra's `oid`, not its per-app pairwise `sub`), `email`, and
  `https://shedbooks.com/roles`. Handlers/middleware read those canonical
  keys via `server/lib/presentation/request_identity.dart` — never Entra's
  own claim names directly.
- Entra access tokens don't always carry an `email` claim — `resolveEntraEmail`
  falls back through `preferred_username` then `upn`.
- The client (`AuthState.role` in `client/lib/auth/auth_state.dart`) reads the
  raw token straight from MSAL, so it sees Entra's *native* unnamespaced
  `roles` claim directly — no normalisation happens client-side.

## Database Migrations
- Migration files live in `server/lib/infrastructure/database/migrations/` named `NNN_description.sql`.
- Applied automatically at server startup by `DatabaseMigrator` — tracked in the `schema_migrations` table.
- Legacy databases (pre-migrator) that have 001–012 already applied via initdb.d are detected by the presence of `general_ledger` with an empty `schema_migrations`; those versions are seeded automatically so they are never re-executed.
- **SQL gotcha**: strip single-line comments (`--…`) from migration SQL *before* splitting on `;`. Comments containing semicolons (e.g. `-- null; otherwise`) will break statement splitting if you split first.

## Shelf Middleware Pipeline
- Auth middleware must run **before** audit middleware so `auth.claims` is populated for audit logging.
- Audit middleware injects an `AuditChanges` holder into the request context (`'audit.changes'`).  
  Handlers read it to attach field-level change details (diff for UPDATE, snapshot for CREATE/DELETE).
- Pipeline order in router: `authMiddleware → auditMiddleware → handler`.

## Audit Logging — Required for Every Handler That Writes to the DB
Every handler that creates, updates, or deletes data **must** call `_auditChanges(request)?.set(...)` with meaningful change details after the write succeeds. Read-only endpoints (GET) and pure-parse endpoints (no DB write) must **not** set audit changes.

**Checklist when adding or modifying a handler:**
1. Add `static AuditChanges? _auditChanges(Request r) => r.context['audit.changes'] as AuditChanges?;` to the handler class if not already present.
2. Call `_auditChanges(request)?.set({...})` immediately after every successful write, with a map describing what changed (e.g. `{'year': year, 'lineCount': n}` for budget save; diff map for updates; snapshot map for creates/deletes).
3. If the endpoint's path uses a non-UUID trailing segment (e.g. `confirm-import`, `gl-mappings`), add it to `nonIdSegments` in `audit_middleware.dart → _recordId()`.
4. If the resource is not yet in `_tableMap` in `audit_middleware.dart`, add it.
5. If the endpoint is a POST that performs no DB write (e.g. a parse/preview endpoint), exclude it in `_shouldAudit()` by path suffix.

## Flutter Widget Notes
- **Never use `DropdownButtonFormField`** — its `value` parameter is deprecated (as of Flutter 3.33) and triggers a lint error. Use `DropdownButton` directly instead, managing state with a local field and `setState`.

## Receipt Format Notation
Stored in `entity_details.money_in_receipt_format` / `money_out_receipt_format`. Parsed by `client/lib/utils/receipt_format.dart` (`ReceiptFormat` class).

| Token | Meaning |
|-------|---------|
| `YYYY` | 4-digit year (e.g. 2026) |
| `YY` | 2-digit year (e.g. 26) |
| `#` | any digit |
| `@` | any letter |
| `*` | any alphanumeric |
| `{S}` | dynamically-resolved letter (used by Asset No format's Section letter; literal elsewhere) |
| `x?` | literal character x is optional |
| other | required literal |

Example: `P-?YY###` matches `P-26062` or `P26062` (dash optional); `example()` returns `P-26000`.

Asset numbers use a separate but token-compatible format: `entity_details.asset_no_format` (default `YYYY-{S}-####`), where `{S}` resolves to the first letter (upper-cased) of the asset's selected Section. Generated server-side by `GetNextAssetNoUseCase` (mirrors `GetNextInvoiceNumberUseCase`'s stateless max-scan approach, scoped by the resolved prefix via `IAssetRepository.findAssetNosLike`).

## Split Transactions (one payment, several GL codes)
A Money-Out payment coded to several GL accounts is stored as **one ordinary `transactions` row per GL line**, tied together by `split_group_id` (+ `split_line_no` for order; migration 063). The lines share contact, date, receipt number, payment reference, bank account and cash flag.

- **Reports work per row** — P&L, BAS, monthly report, dashboard and exports group on each row's `general_ledger_id`, so split lines need no special handling there.
- **Anything about money actually moving works per payment** — ABA export, bank reconciliation / CBA import matching and the manual-match dialog must treat a split as a single amount (the sum of its lines). Use `client/lib/utils/split_payments.dart` (`groupIntoPayments`, `splitLinesOf`, `TransactionPayment`) rather than iterating rows.
- **API**: `POST /transactions` and `PUT /transactions/:id` accept a `lines[]` array (and then return an array of rows). A PUT with `lines` replaces every line of the split atomically (soft-delete + re-insert, so row ids change); one line collapses it back to an ordinary transaction. A plain PUT on one line of a split is rejected, DELETE removes the whole split, and `bankMatch` / `stampAbaBatch` extend to sibling lines server-side.

## Money-Out GST
The transaction form works out GST only when the GL account is `gstApplicable` **and** the contact is GST registered (a Person never can be). Ticking **Reimbursement** drops the contact condition, since the shop charged the GST. The tick is not stored: editing a payment that has GST but an unregistered contact opens with it ticked. GST can always be typed over.

The BAS Report lists the quarter's Money-Out rows with no GST on a `gstApplicable` account (`client/lib/utils/missing_gst.dart`) when the contact is GST registered or a person. Companies that aren't registered are never queried, because registration comes from the ABN lookup. Each links to `/transactions` with a `ContactGlFilter` (`moneyOut: true`).

Ticking a row confirms that no GST is right (`transactions.gst_confirmed`, migration 076; `PUT /transactions/gst-confirmation`, Transactions write, allowed in locked months, per row rather than per split). It lapses when the row's contact, account, amount, GST or direction is edited, but not on other edits or when contacts are merged. Confirmed rows are included in backups and can be unticked from the report.

## Bank Upload Files (ABA / BPAY)
Each Money-Out transaction carries `payment_method` (migration 067): `directDebit` (default) or `bpay`, values matching the `PaymentMethod` enum names on both server and client. It is shared by every line of a split, like `isCash`. The form defaults it from the contact's `isBpay` when a contact is picked; editing keeps the saved value.

- **Transactions screen** shows one upload button per method for the selected payments: **Bank Upload** builds the ABA file (`WMSyymmddNNN.aba`) and **BPAY Upload** builds the CommBiz BPAY CSV (`BPYyymmddNNN.csv`, built by `client/lib/utils/bpay_file.dart`). They are separate buttons because a single click that triggers two downloads is often blocked by the browser. Both draw their sequence from `/aba-sequences/next`, which means BPAY files are audited as `ABA_EXPORT`, and both stamp `aba_batch_name`.
- **BPAY file**: CommBiz BPay Payments spec v7. It writes one header + detail pair per payment ("individual debit"), so each payment is its own statement line and reconciliation matches it by date + amount. A `BPY` batch name never matches the `WMS` batch matcher. The Payment Date is left blank, so the bank pays on the day the file is submitted. The CRN is the transaction's Payment Reference when set, otherwise the contact's `bpayReference`, and it must be 2–20 digits.

## Renaming an O365 Mailbox
Saving a new member name doesn't touch their O365 account. The mail icon on the Members screen (also offered after a name change is saved) does: `POST /members/{id}/rename-mailbox` with `{localPart}`, under the `members-create-mailbox` action, runs `rename_o365_mailbox.ps1` and then updates `members.o365_mailbox_upn`.

- The domain stays that of the current address, and the old address is kept as an alias. `suggestedO365Upn` on each member is the address their saved name gives.
- It is safe to repeat: the mailbox is found by any of its addresses, so it also picks up accounts already renamed in the admin center.
- Exchange sets the addresses; Graph sets the sign-in address and names (`Set-User` can't change a UPN). If Graph refuses, the email address has already changed, and the error says so.

## Member Equipment Training
Which Wood Shop / Metal Shop equipment (Asset register Sections, matched case-insensitively — `TrainingSection`) each member is trained on lives in `member_equipment_training` (migration 066): one active row per member + asset, with `trained_on` = the day the tick was saved.

- **API**: `GET /members` returns `equipmentTraining[]` per member; `GET /members/training-equipment` lists the tickable equipment (under `/members`, not `/assets`, so it follows the Members page permission); `PUT /members/:id/equipment-training` takes the *complete* `assetIds[]` — new ticks get `trainedOn`, existing ones keep their original date, missing ones are soft-deleted.
- **Legacy columns**: `members.woodworking_induction` / `metalworking_induction` are no longer editable in the UI but are still carried by CardDAV, import and backup. `PUT /members/:id` is a full replace, so the Members screen must keep passing them through unchanged (`_MemberRow.toRequestJson`).

## Members Are Contacts
Every active member has their own row in `contacts`, linked by `members.contact_id` (migration 075: composite FK with `entity_id`, unique among active members). `GET /contacts` therefore returns everyone, with `memberId` set on members.

- **The member owns the name.** `MemberContactSync` (`server/lib/infrastructure/repositories/member_contact_sync.dart`) runs in the same transaction as every member create, update and import, every contact merge/link, and a restore of a pre-075 backup. It links by name ("First Last", ignoring case and repeated spaces), creates missing contacts and copies renames. Any new code that writes members must run it too (`lock` first, then `run`).
- `contact_id` stays null only when several unlinked contacts or members share the name. Merging the duplicates, or linking by hand, resolves it.
- **Only the name is copied.** Member addresses and phone numbers are encrypted; `contacts.address` isn't.
- A member's contact can't be renamed, made a company or deleted through `/contacts`. Deleting the member leaves an ordinary contact.
- **Merge** (`POST /contacts/merge`): one transaction moves transactions, invoices and the member link. The survivor keeps its payment details if complete, otherwise takes the first complete set from the others. Any new table with a `contact_id` must be added to `PostgresContactRepository.merge` and to the delete check. Two members can't be merged (409).
- **Link** (`PUT /contacts/{id}/member`, Contacts page write): used by "Link to member" in the Membership screen's payer banner. Merges into the member's own contact when there is one.
- **Backup**: `contact_id` is included. Restore deletes `members` before `contacts`.

## Membership Fees
The annual membership fee per calendar year lives in `membership_fees` (migration 071, `fee_cents`, one active row per entity + year). It is edited on the **Membership Fees** admin page (`/admin/membership-fees`, permission page `admin-membership-fees`, administrator-only by default). The migration seeded $60 for 2025 and 2026 and $70 for 2027 for every entity that existed when it ran.

- **API**: `GET /membership-fees` (newest first); `PUT /membership-fees/{year}` with `{feeCents}` creates (201) or replaces (200) that year's fee; `DELETE /membership-fees/{year}` soft-deletes it.
- **Backup**: included as `membership_fees`. Restoring a backup taken before 071 leaves the current fees untouched.

## Membership Types
The kinds of membership an entity offers live in `membership_types` (migration 072: `name`, unique ignoring case among active rows, soft-deleted). Each member's choice is `members.membership_type_id` (nullable). A composite FK `(membership_type_id, entity_id)` → `membership_types (id, entity_id)` stops a member pointing at another entity's type, and `CreateMemberUseCase` / `UpdateMemberUseCase` also reject deleted or unknown types (`validateMembershipType`). The migration seeded Ordinary, Active Life, Non-active Life, Honorary and Associate for every entity that existed when it ran. Entities created later start with none.

- **Admin page**: **Membership Types** (`/admin/membership-types`, permission page `admin-membership-types`, administrator-only by default). A type assigned to active members can't be deleted (409).
- **API**: `GET/POST /membership-types`, `PUT/DELETE /membership-types/{id}` (each type carries `memberCount`). The Membership screen reads `GET /members/membership-types`, which follows the Members page permission.
- **Membership screen**: picked in the edit panel and shown in the table's Type column. To make room within the 1100px the roster must fit (`membership_screen_training_test.dart`), the table shows Wood Shop and Metal Shop training in a single Training column. The edit panel still has a separate picker for each shop.
- **CardDAV** doesn't carry the type. A vCard PUT keeps the saved one. Import leaves it empty.
- **Backup**: included as `membership_types` (soft-deleted rows too), restored before `members`. Restoring a backup taken before 072 keeps the current types and leaves members without one.

### Membership payment status (Membership screen's Status column)
`GET /members/membership-payments` (Members page read) returns each member's latest fully-paid year plus `unmatchedPayers`. Computed on every request, never stored.

- **Payments**: credits (Money In) coded to GL `4-2010-90` Membership or any of its child accounts (`MembershipPaymentCalculator.membershipGlLabel`).
- **Matching**: by the member's linked contact (see Members Are Contacts). A contact linked to nobody falls back to its name = member "First Last", ignoring case and repeated spaces. Paying contacts that match no member are listed in a banner on the Membership screen, each with a "Link to member" action.
- **Year rule** (`MembershipPaymentCalculator`): a payment counts towards its own calendar year, or the next year if paid on or after 1 October. Part payments add up; once a year's fee is reached any excess carries forward. A payment aimed at a later year abandons an unfinished earlier year. A year with no fee set can't be paid.
- **Display** (`client/lib/utils/membership_status.dart`): FLM always shows FLM. Otherwise the paid year wins, and the typed `membership_status` is only a fallback. A member whose status is not FLM and not a year ≥ the current year is highlighted as overdue.
- **Unpaid emails** button: copies the addresses of everybody highlighted as overdue (`collectEmails`), separated by `; `. It is disabled when the payments failed to load, because paid members would be included.
- **Status link**: the response also carries `payerContactIdsByMemberId` (the contacts matched to each member). When a member has any, and the user can read Transactions, the Status cell links to `/transactions` with a `ContactGlFilter` extra (those contacts + the Membership GL and its children). It opens on the paid-through year, or the current year when nothing is paid or the paid year is in the future.
- The stored `membership_status` is not updated, so CardDAV, O365 sync, import and backup still carry the typed value.

## Balance Sheet
`GET /balance-sheet/{date}` (page `reports-balance-sheet`, read by everyone) builds the position on a date in `GetBalanceSheetUseCase`. The screen (`/reports/balance-sheet`) fetches the chosen month end and the same date a year earlier, opens on the last 31 December (the year end), and prints `BalanceSheetPdfReport`.

- **Bank accounts**: latest `closing_bank_balances` row on or before the date, with a warning when it isn't on the date itself. **Cash** is the running total of `is_cash` transactions, as on the dashboard.
- **Unpaid invoices**: judged by the payment transaction's date (receipt number = invoice number), not `paid_at`, which is only when it was marked paid. Their GST is also shown as a liability.
- **Equipment**: the Asset Register's present-day estimated values, because the register keeps no history. A typed `equipment` figure replaces it for that date.
- **Typed-in figures** live in `balance_sheet_items` (migration 073), a set per date. `PUT /balance-sheet/{date}` (administrators by default) takes the *complete* `items[]`. GST is only suggested (BAS basis, quarter to date) and is left out, with a warning, until someone confirms it. A confirmed 0 counts.
- **Backup**: included as `balance_sheet_items`. Restoring a backup taken before 073 keeps the current figures.

## Monthly Report → SharePoint Upload
After **Generate** on the Monthly Report screen, `SharePointUploadDialog` offers (no print preview — only users without Monthly Report write access, who can't upload, get the print preview instead) to upload the report PDF plus the attached bank statements to `Treasurer/YYYY/Monthly Financial Reports/YYYY-MM <Month>` (`client/lib/utils/sharepoint_paths.dart`). The user must confirm the folder (re-checked against SharePoint after any edit) and can rename or leave out each file; same-named files are replaced and flagged first.

- **Browsing**: under Generate, `SharePointReportsPanel` lists what is filed for a report month (via `GET /sharepoint/folder`, which returns each file's link, size and modified date), with month/year navigation back through older months, cached per folder. It is hidden when SharePoint isn't configured (409); after an upload it jumps to that month and marks the new files.
- **Config**: `o365_sync_settings.sharepoint_site_url` (migration 068), edited on the O365 Sync admin page. A save with the field omitted keeps it; blank clears it.
- **Server**: `GET /sharepoint/folder?path=` (Monthly Report read) and `POST /sharepoint/upload` (Monthly Report write, audited as `SHAREPOINT_UPLOAD`) → `GraphSharePointService` → `scripts/sharepoint_files.ps1`, using the O365 Sync certificate. 409 means not configured. Paths and names are validated by `SharePointPaths` (domain) — no `..`, PDFs only.
- **Azure**: the O365 Sync app needs Graph application permission `Sites.Selected` (admin consent) plus a per-site write grant. Both are done by the setup script downloaded from the O365 Sync page; `scripts/grant_sharepoint_site_access.ps1` does just the site grant.

## O365 Setup Script (download from the O365 Sync page)
`shedbooks-o365-setup.ps1` is generated by `_downloadSetupScript()` in `client/lib/screens/o365_settings_screen.dart` and is meant to be the **one-stop shop for all tenant-side config** the server needs: every API permission with admin consent (Exchange.ManageAsApp; Graph Organization.Read.All, User.ReadWrite.All, AppRoleAssignment.ReadWrite.All, Sites.Selected), the Exchange Administrator role, the SharePoint site grant (if a Site URL is set) and the Exchange RBAC roles. Only uploading the `.cer` stays manual. When a feature needs a new grant, add it to that script (idempotent: check first, skip if present) rather than documenting a manual Azure Portal step. It signs in with `-ContextScope Process` to keep tokens out of the macOS keychain.
- **nginx**: `/api/sharepoint/` has its own `client_max_body_size 110m` (nested location in `client/nginx.conf.template`).

## PostgreSQL / Dart Package Notes
- Use `Sql.named()` for parameterised queries. Cast JSONB parameters explicitly: `@param::jsonb`.
- Pass JSONB as `jsonEncode(map)` in parameters; on read, handle both `Map` (already decoded) and `String` (decode manually).
- Transactions via `_pool.runTx((tx) async { … })`.

## Backup / Restore
- Backups are entity-scoped JSON (not pg_dump). Downloaded as `.json`.
- Restore deletes entity rows in reverse FK order then re-inserts within a single transaction.

## Roles and Permissions

Three roles managed as Entra ID App Roles and enforced on both server and client:

| Role | Read | Write general | Write admin resources |
|------|------|---------------|----------------------|
| `viewer` | all | none | none |
| `contributor` | general only | yes | none |
| `administrator` | all | yes | yes |

**Admin resources** (contributor has no access, viewer can read):
- Bank accounts (`/bank-accounts/*`)
- GST rates (`/gst-rates/*`) — except `GET /gst-rates/effective`, which every
  authenticated role can read (needed to price a transaction; the rate
  *list* and CRUD stay administrator-only)
- Audit log (`/admin/audit-log`)
- Membership fees (`/membership-fees/*`)
- Membership types (`/membership-types/*`, except `GET /members/membership-types`)
- Backup/restore (`/admin/backup`, `/admin/restore`)

**Server enforcement**: `server/lib/presentation/middleware/role_guard.dart` provides
`blockContributor()`, `requireContributor()`, `requireAdministrator()` Shelf middleware
applied per-route in `router.dart`.

**Client enforcement**: `AuthState.canEdit` (contributor+admin), `AuthState.isAdmin`
(admin only) gate buttons/fields in each screen. Router redirects contributors away from
restricted paths. Sidebar hides restricted admin nav items for contributors.

**Entra ID setup** — entirely code-managed by `terraform/entra_login.tf` (a dedicated
"Shedbooks Login" App Registration, deliberately separate from the app-only,
certificate-authenticated registration used for O365/Exchange sync — mixing
interactive user login with a client-credentials flow in one registration
would be hard to reason about securely):
1. App Roles `viewer`, `contributor`, `administrator` are declared directly on
   the App Registration (`app_role` blocks) — values match `AppRole` exactly,
   so no string-mapping layer is needed on either client or server.
2. Per-user role assignment is now dashboard-managed (superseding the
   original `azuread_app_role_assignment` Terraform block, which was
   deliberately not-a-dashboard-click-through until this changed):
   - **Membership screen**: an admin-only icon on each member row (visible
     once the member has an O365 mailbox — see "Create O365 mailbox" below)
     grants/changes/revokes their Shedbooks role. Cached on
     `members.shedbooks_app_role` (migration 060).
   - **Users screen**: an admin-only edit control next to each previously-
     signed-in user's role does the same, keyed by their Entra object id
     (`user_presence.user_id`).
   - Both call Microsoft Graph via `manage_app_role_assignment.ps1`, reusing
     the O365 sync app registration's certificate credentials — that
     registration must additionally hold the Graph application permission
     `AppRoleAssignment.ReadWrite.All` with admin consent (granted by the
     O365 setup script — see "O365 Setup Script" below). The resource
     service principal id is passed in as `ENTRA_LOGIN_SP_OBJECT_ID`
     (`terraform/entra_login.tf`'s `entra_login_service_principal_object_id`
     output), not looked up at runtime.
   - Neither path lets an administrator change their own role
     (`SelfRoleChangeException`) — self-lockout would leave no one able to
     restore access from within the app.
   - A role change takes effect for the affected user the next time they
     sign in / acquire a fresh access token, not immediately — Entra bakes
     `roles` into the token at issuance.
3. The client requests the app's own API scope
   (`"<clientId>/access_as_user"`, declared via `api.oauth2_permission_scope`)
   so the returned *access* token (not just an ID token) carries the caller's
   assigned role — `requested_access_token_version = 2` is what makes this a
   v2.0-shaped token (`iss` ending `/v2.0`, `preferred_username` instead of
   the v1.0-only `upn`).
4. `entity_details.entra_tenant_id` (the Entra tenant GUID, i.e. the token's
   `tid` claim) must be set per entity for login to resolve — deliberately a
   separate column/value from `o365_sync_settings.tenant_id` (that one is the
   tenant's *default domain*, required by Exchange Online's cert-based auth,
   not the GUID — same real-world tenant, different id format, different
   feature, not interchangeable).

