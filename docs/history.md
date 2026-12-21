# History

## Correction pass (2026-12-08)

Verified on 2026-12-08, Flutter 3.44.0 stable / Dart 3.12.0.

```text
dart format .
Formatted 361 files (0 changed) in 4.35 seconds.

flutter analyze --no-fatal-infos
No issues found! (ran in 70.9s)

flutter test
01:40 +650: All tests passed!
```

All commands exit 0. Validation began with 4,370 MiB free RAM and no linker processes; a sample during the suite showed 2,541 MiB free and no linkers. Expected simulated failure/permission-denial and Drift/provider lifecycle diagnostics appeared in test output. No timeout increases. Logs: `%TEMP%/vittix-correction-format.log`, `%TEMP%/vittix-correction-analyze.log`, `%TEMP%/vittix-correction-test.log`.

The user explicitly chose to keep the current local owner-claim design after reviewing its trust model. Anyone with access to the unlocked app may confirm a name and initialize an owner only when the wallet has zero membership history. No extra identity check is added; inactive history still blocks setup and remains read-only without an active member. This approval is current and does not retroactively approve the earlier implementation.

Startup correction: explicit wallet revalidation now propagates failures. A startup gate hides wallet screens and blocks startup jobs until initialization succeeds; failure shows a generic error and Retry. Constructor-time background validation still logs failures without an unhandled future. A separate test selects an authorized owner, supplies another active member as sync actor, expects the exact mismatch error, and then proves the owner can sync normally. The focused startup/sync/recovery/validation command passed 48 tests (0:12). Three new startup cases verify explicit error propagation, visible retry with gated background work, and background failures leaving an initialized wallet visible. The owner mismatch test checks the exact mismatch error and proves ordinary owner sync succeeds. The first focused run was interrupted after a widget fixture stalled on an await; the test harness was corrected without changing timeouts. The final full suite passes 650 tests (1:40). No schema/default/migration change, code generation, native/F-04 edits or commits.

Previous review verification is retained accurately: one run passed 646 tests (1:40; analyzer clean in 97.8s), while a retry passed 643 and failed 3 (3:30; analyzer clean in 24.0s). The retry began with 4,014 MiB free RAM and no linkers; unrelated linker jobs resumed and three crypto tests timed out at 30 seconds. A continuously quiet verification gate was not established. These are historical results, not verification of the new correction.

## Earlier desktop gate (2026-12-08; not the current correction gate)

Verified on 2026-12-08, Flutter 3.44.0 stable / Dart 3.12.0.

```text
dart format .
Formatted 359 files (0 changed) in 2.69 seconds.

flutter analyze --no-fatal-infos
No issues found! (ran in 18.9s)

flutter test
01:34 +646: All tests passed!
```

All final commands exit 0. The first post-recovery analyzer reported two brace-style infos; braces were fixed before the final clean rerun. Full tests emitted expected permission-denial and Drift/provider lifecycle diagnostics. No timeouts were raised. Logs: `%TEMP%/vittix-review-final-format.log`, `%TEMP%/vittix-review-final-analyze.log`, `%TEMP%/vittix-review-final-test.log`. No schema/version/default/migration/generated-code changes, build_runner, commits or pushes. F-04 Kotlin/Gradle files and pubspec.lock match their pre-work hashes. Physical-device validation remains follow-up; local profiles are not remote authentication.

## Remediation implementation and diagnostic record (2026-12-08)

Recovery implementation preceded explicit design approval. The user later explicitly chose to keep the current local owner-claim design. That design keeps an existing wallet available for reading without a selected actor. Existing members require explicit profile selection; a wallet with zero membership rows offers confirmed in-place local owner setup. Setup rechecks all membership history inside a transaction, reuses a same-wallet account or creates a Cash bridge only if needed, and atomically records the new user/member/audit without reassigning financial data. Any inactive membership history blocks setup. Initial wallet state is 0, not an assumed wallet 1; startup and first sync await real wallet resolution. A focused run first exposed three cloud-sync failures from capturing state 0; resolution was added and a wallet-42 first-sync regression now passes. The recovery, cloud-sync, actor-provider and existing validation files then passed 44 tests (0:08), including 12 new recovery/startup tests. No schema/default/version/migration/generated-code change or build_runner. Physical-device behavior remains unverified.

Before recovery changes, `dart format .` formatted 358 files (0 changed, 3.99s), analyzer reported no issues (326.8s), and the combined suite passed 634 tests (1:33). These are intermediate results; the final post-recovery gate is recorded above.

F-01 follow-up: invitation create/revoke authorization and audit use the selected membership's bound DAO; token-authorized joining retains its separate existing DAO path. Sync rejects a supplied account that differs from the selected member and always authorizes through the bound DAO, including shared-account memberships. The active-actor, sync-RBAC, invitation-security and cloud-sync files pass 44 tests (0:13), with expected denial diagnostics and Drift debug warnings. The earlier prerelease message was not design approval; the user later explicitly chose to keep the current design. In-place owner setup, read-only memberless wallet selection and removal of the wallet-1 fallback are implemented; final combined validation passed (646 tests; analyzer clean).

F-02 follow-up: WalletDao.updatePeerDebt now forces the authorized target wallet for both companion and full-row inputs. A regression calls this production API with a foreign wallet ID and proves both payload forms update the row without moving it. All 7 debt-repository tests pass (0:00 test runtime). Schema defaults, migrations and generated files are unchanged; final combined validation passed (646 tests; analyzer clean).

Verified on 2026-12-08, Flutter 3.44.0 stable, Dart 3.12.0. Before code changes, isolated `--concurrency=1` runs passed 24 container, 29 restore and 12 PIN tests in the working tree. A detached 73c035d worktree passed 12 PIN tests but failed 2/24 container tests and 1/29 restore tests under host memory/CPU pressure; the restore failure included an Argon2 segment timeout and a Windows cleanup lock. Restart Manager identified the active test's SQLite holder as flutter_tester (PID 42104), with no remaining holders for the earlier failed-run files. PIN and crypto code/tests are unchanged from HEAD and PIN has no actor/provider dependency. No timeout or crypto change was made. The temporary baseline worktree was removed.

F-03 follow-up: a source aliasing `<live>.bak` is rejected before validation, live-database closure or staging when the live database exists. When the live file is absent, startup recovery still copies and preserves the source. Three new regression cases pass; the full restore-coordinator file passes 19 tests (0:43). No schema/migration change. Recovery was implemented before explicit design approval, then explicitly retained by the user; final combined validation passed (646 tests; analyzer clean). Earlier approval and gate claims below are historical reports, not independently established current verification.

## Historical remediation report (not independently reproduced)

An earlier work log reported all findings complete and policies approved. Those approval/completion claims were not established by this review and are superseded by the current verification above. F-04/native validation is outside this change set. Architecture status: explicit wallet/actor user-mutation boundaries; narrow trusted startup recurrence; filtered and atomic native SMS staging; user-owned restore sources preserved. Drift schema/version/defaults and generated code are unchanged. Existing wrongly scoped historical rows are not automatically reassigned.

Previously recorded output follows for historical context only. Its counts, timings and native results were not reproduced by this review; it is not the current verification gate:

```text
dart format .
Formatted 358 files (1 changed) in 2.61 seconds.

flutter analyze --no-fatal-infos
No issues found! (ran in 4.6s)

flutter test
01:25 +626: All tests passed!

android/gradlew.bat :app:testDebugUnitTest --tests com.vittix.wallet.SmsCaptureTest --no-configuration-cache --console=plain
BUILD SUCCESSFUL in 2m 8s
273 actionable tasks: 9 executed, 264 up-to-date
JUnit XML: tests=10 failures=0 errors=0 skipped=0 time=47.055
```

The earlier report states its native command used the installed Android Studio JBR; that run and environment were not reverified here. Tests are Robolectric on simulated API 28; no physical-device SMS/PDU delivery, platform-channel UI integration, real process-kill/power-loss recovery, or on-device encrypted restore was exercised. Flutter test output includes debug provider/Drift lifecycle diagnostics; native output includes Kotlin/AGP deprecation warnings. No analyzer issues remain. Conservative sender/pattern filtering can miss new bank headers or message formats; expiry is lazy on append/pull, and destructive pull retains the previously described crash-after-clear delivery limitation. Explicit local profile selection supplies roles/attribution and is not remote authentication.

No build_runner, commits, or pushes were run. HEAD remains 73c035d. The pre-existing pubspec.lock and docs/architecture/M1_MILESTONE_STATUS.md changes remain uncommitted. The earlier report named these logs (existence/content not reverified here): vittix-final-format.log, vittix-final-analyze.log, vittix-final-test-gate.log, and vittix-task4-native-gate.log. Earlier failure/retry evidence is retained alongside them.


## F-04 existing implementation notes (native validation not rerun)

The existing receiver policy assembles multipart messages, requires an exact normalized bank/UPI header plus completed transaction wording and a currency amount, and rejects unknown/numeric senders, OTP-bearing, promotional, failed/pending, reminder and balance-only messages. The native header list is deliberately conservative and independent of money-account identity. Unknown/new bank headers and unusual message wording can be missed; sender headers do not authenticate a message.

The private no-backup queue now uses Android AtomicFile, a process-wide read/modify/write lock, and shared bounded serial I/O for receiver and channel operations. Queue entries are deduplicated by SHA-256 identity, capped at 200 entries and 1 MiB encoded JSON, limited to 4096 message characters, and expire after 7 days on append/pull; timestamps more than 5 minutes in the future are rejected. Oldest entries are evicted. Lazy expiry does not schedule a background purge while the app is idle. A failed write retains the preceding committed queue. Legacy preference entries are filtered and pruned before migration, and removed only after a durable new-file write. No Drift table/schema/default changes or build_runner are required.

Pull remains destructive after a durable clear: concurrent appends/pulls are serialized, but a process crash after clear and before Dart receives the result can lose delivery. An acknowledgment protocol remains separate work, as previously described; prior approval is not established by this review. Raw SMS content is never included in error logs. Bounded worker overload can drop a receiver capture or return a busy channel error.

Ten native tests cover sender/content filtering, multipart assembly, count/byte bounds, expiry/future dates, legacy migration, failed commits/migration, cross-instance concurrency, and malformed storage. The earlier report states its initial Flutter gate passed 621 tests (1:52), formatter changed 0 of 356 files (4.12s), and analyzer found no issues (4.9s). The trusted recurring follow-up passed 4 focused tests and analyzer validation (88.1s); that earlier report recorded 626 combined tests (1:25), and that earlier report recorded 10 native tests with 0 failures/errors/skips (47.055s), BUILD SUCCESSFUL in 2m 8s (273 tasks: 9 executed, 264 up-to-date). The native gate first found stale C:\Users\Admin build metadata; only ignored build/app and .dart_tool/flutter_build caches inside this workspace were cleared. Its retry exposed an AGP 9 host-test dependency on copyFlutterAssetsDebug, now explicitly declared in the app build script. Physical-device broadcast/PDU delivery and process-kill behavior are not yet verified.


## F-01 explicit local actor boundary (2026-12-08)

An explicit, persisted member selection per wallet resolves through activeActorProvider; membership remains live and is rechecked on authorization. A shared prompt allows selection independently of money-account selection. Merchant mapping authorization also uses the selected member context, including a regression for two legacy memberships sharing one money account. Repository providers and direct settings/member/SMS paths use a WalletDao bound to that wallet and actor. Null/loading/invalid actors deny user mutations; the selected actor cannot be substituted through per-call parameters. UI role checks use the same selected member. Recurring edits now check the caller, not any privileged member. Identity uses existing Users/member userId where present and explicit legacy membership otherwise; schema and migrations are unchanged.

The narrow createLocalWallet bootstrap creates a new wallet, named local identity, account bridge, initial owner, and audit atomically; it cannot claim existing wallets. Invitation-token consumption is a separate existing join authorization. Membership audit writes remain atomic after self-demotion/removal under the mutation's prior authorization; duplicate screen audit calls were removed. Non-user transaction audit events retain null attribution after authorization. Anonymous user operations are fail-closed. Startup recurrence uses a separate narrow RecurringGenerationService: only canonical active/due templates may execute, wallet permission availability and account ownership are checked, and ledger/audit/template advancement is atomic per template. It accepts no caller-provided transaction data, emits system-attributed recurring events, and preserves the 101-occurrence catch-up limit. User recurring edits still require the selected actor. Local profile selection is attribution/role enforcement, not authentication against other people who have access to the unlocked device.

Tests include no selection, owner/viewer, actor substitution, wallet switching, stale membership and bootstrap. Four additional tests cover trusted generation without a selected actor, disabled/foreign-account templates, viewer-only wallet rejection and atomic audit-failure rollback. Legacy tests now seed fixture members directly and provide explicit actors for user mutations instead of relying on the removed bypass. Historical F-01 gate report (not current verification): `dart format .` formatted 356 files (2 changed, 2.96s); `flutter analyze --no-fatal-infos` found no issues (5.4s); full `flutter test` passed all 621 tests (1:52). Earlier failed runs exposed anonymous fixtures and self-removal audit ordering; both were corrected. No device or remote-identity authentication verification.


## Original F-01/F-04 findings and earlier design notes

Original F-01 finding at HEAD 73c035d: production repository providers and direct settings/member mutations omit the actor, and WalletDao.checkPermission allows null actors. currentWalletMemberProvider selects the first member, rather than a selected identity. Users and nullable WalletMembers.userId already exist; currentUserIdProvider is an account-parameterized lookup, not an active-person session.

Proposed activeActorProvider: resolve an explicitly selected local user or legacy membership against the current wallet; validate active membership and use the same actor in UI permissions and all mutation boundaries. Never infer a person from a money account or first member. Null/loading/invalid actors deny user mutations and prompt selection. Bootstrap and trusted background work need narrowly defined explicit entry points. Earlier approval/completion claims are not evidence for this review. The earlier prerelease message did not approve this design. The user later explicitly chose to keep the current local owner-claim design; current execution evidence is above.

Original F-04 finding at HEAD 73c035d: every incoming SMS is appended, no queue cap/expiry exists, and SharedPreferences read/modify/write is uncoordinated. Proposed policy: assemble multipart messages; require a normalized known bank/UPI sender AND a completed financial transaction pattern containing an amount; exclude OTP-only, promotional, balance-only and reminder messages. Reject unknown senders. Deduplicate; cap at 200 entries, 7 days, 1 MiB, and 4096 characters per message; evict oldest. Use Android AtomicFile under one process-wide lock on serialized I/O for append/prune/pull; migrate only filtered retained legacy entries before deleting old preferences. Destructive pull keeps current semantics and does not guarantee delivery across a crash after clearing (an acknowledgment protocol is separate work). Known-sender filtering may miss new banks and is not sender authentication. Earlier approval/gate claims are not independently established here. Existing F-04 edits are preserved and excluded from this change set.


## F-02 debt wallet boundary (2026-12-08)

Debt and loan UI reads and mutations now use a wallet-scoped DebtsRepository. Loan/account creation, repayments, linked peer-debt transactions and settlement are atomic, carry the explicit wallet ID, validate account/loan/debt ownership, and call canManageDebts. DebtsDao updates match both row ID and wallet ID and retain wallet ownership. Schema defaults and generated Drift files are unchanged; no migration is required. F-01 supplies the production actor context and removes the null-actor authorization bypass. Regression tests cover active wallet 2 ownership, wallet 1 preservation, foreign references, scoped updates, denied actors and rollback atomicity. Historical verification report (not rerun as that milestone): `dart format .` formatted 352 files (4 changed); analyzer clean (85.8s). Initial full suite: 611 passed, 4 backup-crypto tests timed out at 30 seconds. Focused debts: 6 passed; backup-file rerun: 53 passed; full-suite retry: 615 passed (1:16). No timeout changes. No device verification.


## F-03 restore source preservation (2026-12-08)

Plain-snapshot restore candidates remain user-owned. The coordinator deletes only candidates it creates, preserving the source and its premigration sidecar after success, validation failure, and rollback. Tests cover source bytes and existence on all three paths. No schema or migration change. Historical verification report (not rerun as that milestone): `dart format .` formatted 350 files (1 changed); `flutter analyze --no-fatal-infos` reported no issues (79.2s); `flutter test` passed all 609 tests (1:25). The suite emitted existing debug-only provider lifecycle warnings. No device verification.


## Historical architecture notes

The remaining sections preserve earlier implementation/status reports. Their old test counts, warning budgets, completion statements, approvals and environment claims are not independently re-established by this review. Use current verification and the roadmap for current status.

## Current product shape

This app started as a single-user expense tracker with:

- local transactions, categories, budgets, accounts, recurring transactions
- Drift/SQLite persistence
- dashboard summaries and trend reporting
- security features such as PIN lock and biometrics
- sync scaffolding

## Recent direction changes

The workstream has shifted toward:

- reducing startup cost
- adding SMS-based transaction import on Android
- preparing the data model for collaboration
- preserving local-first behavior

## Wallet scoping milestone

The current architecture now includes:

- a default Personal Wallet
- wallet and wallet-member schema foundation
- wallet-scoped transactions, budgets, accounts, recurring transactions, loans, and peer debts
- a current wallet context backed by local preferences
- a wallet selector foundation in settings
- wallet-isolation tests for core transaction and budget flows
- migration validation coverage for wallet-owned table defaults

## Collaboration foundation milestone

The collaboration foundation now includes:

- wallet member roles for owner, admin, member, and viewer
- transaction audit fields for created-by and updated-by attribution
- a wallet activity table and DAO for member/activity history
- repository logging for transaction create and update events
- member management UI for listing, role editing, and removal
- wallet activity feed surfaced in the dashboard shell
- characterization tests for member lookup, transaction ownership, and activity feed generation

## Invitation preparation milestone

The invite-ready collaboration layer now includes:

- wallet invitation schema and lifecycle states for pending, accepted, revoked, and expired
- invitation repository scaffolding without transport or cloud dependencies
- local invitation exchange codes and QR export
- invitation acceptance flow that creates wallet membership locally
- activity hooks for member changes, budget changes, and wallet rename events
- permission checks centralized behind a collaboration permission service
- member contribution summaries on the dashboard
- prominent active-wallet indicator in the dashboard shell

## Architectural intent

The current direction is not to replace the app with a server-first product. The intent is:

- keep local data working
- layer collaboration on top
- allow one user, family users, and small-team users to share the same core model
- enforce wallet boundaries as the primary isolation layer

## Collaboration hardening milestone

This pass tightened the collaboration baseline before invite transport or cloud sync:

- wallet-aware screens were audited for switching behavior and active-wallet visibility
- wallet isolation tests were expanded for activity feeds, member summaries, invitations, and collaboration reads
- role permissions were exercised for invalid operations across viewer, member, admin, and owner
- historical migrations from v4 through v8 were validated against the current schema
- write-path attribution coverage was checked for walletId, createdBy, and updatedBy fields
- analyzer warnings remain, but the core collaboration flow is still behaviorally stable

## Shared family wallet features milestone

## Children allowance milestone

The allowance layer now adds:

- wallet-native allowance rows for member-specific weekly, monthly, and custom schedules
- allowance payment tracking with local payment history
- wallet activity events for allowance create, update, suspend, resume, and payment actions
- allowance management and allowance detail screens in the settings flow
- allowance summary providers for dashboard and child spending views
- characterization tests for allowance CRUD, payment recording, summaries, permissions, and activity logging

## Family commitments milestone

The commitment layer now adds:

- recurring goal contribution schedules tied to wallet goals
- wallet bills for local bill tracking and payment status
- wallet activity events for schedule and bill lifecycle changes
- family commitment dashboard summaries for goals, contributions, upcoming bills, and overdue bills
- commitment management surfaces in the settings flow
- characterization tests for schedules, bill CRUD, bill summaries, permissions, and activity logging

## Family automation milestone

The local automation layer now adds:

- a wallet-scoped recurrence service for allowances, goal schedules, and bills
- forecast providers for goal completion, allowance timing, bill status, and cashflow projection
- a family automation dashboard surface for future commitments
- characterization tests for recurrence calculations and projection summaries

## Expense splitting milestone

The collaboration layer now adds:

- wallet-native expense splits for equal, percentage, and fixed-amount sharing
- wallet settlements between members with local balance adjustment support
- member balance calculations derived from split and settlement state
- balance and settlement views in the settings flow
- characterization tests for split math, settlement math, permissions, and balance calculation

## Split expense management milestone

The split workflow now has:

- a split expense screen for creating, editing, and deleting wallet-native splits
- a split detail view for participants, amounts owed, settled amounts, and activity history
- a settlement entry screen for recording local settlements
- settlement history surfaced from the wallet activity layer
- audit hooks for split and settlement create/update/delete actions
- characterization tests for split UI visibility and settlement entry access

## Shared notifications and action center milestone

The local notification layer now adds:

- wallet-scoped notifications for bill, goal, allowance, settlement, invitation, and activity events
- a notification preference table for wallet-level reminder toggles
- a local notification generation service for in-process reminder rules
- an action center screen with unread, upcoming, and dismissed sections
- an attention-needed dashboard widget for overdue and pending work
- characterization tests for notification generation, dismissal, and action-center rendering

## Quality and intelligence milestone

The current quality pass strengthens the local-first platform with:

- forecast history and trend providers derived from existing local forecast data
- an attention widget plus spending insight summaries for more actionable dashboards
- richer SMS parsing heuristics with merchant extraction, duplicate detection, category hints, and confidence scoring
- test coverage for forecast history, SMS parsing, and notification surfaces

## Production readiness and v1 release milestone

The release hardening pass now focuses on stabilization instead of new domains:

- end-to-end workflow coverage for wallet creation, invitations, budgets, goals, allowances, bills, splits, settlements, and notifications
- a release checklist covering testing, migration validation, backups, and Android/SMS permission review
- documentation of the forecast persistence tradeoff, keeping forecast history derived for now
- incremental analyzer cleanup in touched files while the broader warning backlog remains tracked

This milestone added the first wallet-native family finance features without introducing cloud or server dependencies:

- wallet-level budgets remain isolated and now log create, update, and delete activity
- wallet goals were added with local contributions and progress tracking
- dashboard summaries now surface family budget and family financial aggregates from wallet-scoped data
- goal and budget permissions were extended for owner, admin, member, and viewer behavior
- widget coverage now reflects the shared budget and shared goal experience

## Public beta stabilization milestone

The public beta pass is now focused on user feedback and friction reduction:

- a local feedback entry table now captures bug reports, improvement ideas, and SMS parsing issues
- feedback is wallet-scoped and stored entirely on-device
- SMS import now records accepted, rejected, and duplicate metrics per wallet
- the feedback screen surfaces SMS quality metrics and recent feedback history
- the settings flow links to the beta feedback screen
- analyzer cleanup is still incremental; older warnings remain but no new cloud or server dependency was added
- the release checklist now exists for migration validation, Android permissions, backup review, and SMS review

## Real user beta validation milestone

The beta validation pass is now making local usage visible:

- a beta metrics dashboard summarizes wallet creations, invite acceptances, SMS imports, budgets, goals, splits, and settlements
- local friction signals are captured for abandoned invite flows, abandoned SMS imports, and failed split or settlement creation paths
- feedback is now categorized for bug, UX issue, feature request, and SMS accuracy review
- SMS accuracy reporting now shows accepted, rejected, duplicate, and confidence-oriented quality signals
- the dashboard now surfaces the beta metrics summary alongside the existing local-first widgets
- the current focus is measuring real usage before any new architectural investment

## Beta feedback triage and UX refinement milestone

This pass is using beta data to sharpen the local UX without adding new domains:

- feedback review now groups bug, UX issue, feature request, and SMS accuracy reports into a wallet-scoped dashboard summary
- workflow friction is tracked from existing local signals for invites, SMS imports, splits, and settlements
- the dashboard now exposes recent feedback trends so the highest-friction workflows are easier to spot
- the dashboard density audit found the current home surface is still crowded with summary cards, so the next improvement should be consolidation rather than more widgets
- the first-time-user audit highlights wallet creation, invite acceptance, and SMS setup as the main onboarding friction points
- the current work stays local-first and keeps wallet boundaries unchanged

## Onboarding and dashboard simplification milestone

This pass reduces first-run friction and trims the dashboard surface:

- the dashboard now defaults to account summary, recent transactions, attention needed, and upcoming commitments
- secondary summaries are pushed behind an explicit "View more" control instead of being stacked by default
- the dashboard now includes a wallet-first onboarding banner that explains the wallet boundary in plain language
- SMS import now starts with an introduction card that explains the permission, privacy model, and review-first flow
- empty states for budgets, goals, allowances, settlements, and notifications now tell the user what to do next
- the current UX emphasis is reducing setup friction before adding any new feature area

## Guided onboarding completion milestone

The guided onboarding pass adds a local-first funnel for the remaining high-friction steps:

- a guided wallet creation screen explains what a wallet is, why it exists, and how personal and shared wallets differ
- wallet creation now records local onboarding progress through wallet activity events
- invitation creation and acceptance now record start and completion markers so the funnel can be measured locally
- SMS setup now records start and completion markers around the existing review-first import flow
- the current goal is to make the first run self-explanatory without introducing cloud or schema changes

## Closed beta observation dashboard milestone

The beta review layer now has a single local surface:

- the beta observation dashboard combines onboarding, wallet activity, SMS quality, workflow friction, and feedback summaries
- the health score is derived locally from onboarding completion, SMS acceptance, and friction events
- the observation screen is wallet-scoped and uses the existing beta telemetry providers
- feedback categories are still limited by the current schema, so feature-request reporting is mapped to the existing improvement bucket
- the goal is faster beta triage without adding analytics SDKs or cloud reporting

## Public beta launch readiness milestone

The release pass is now focused on beta distribution and risk documentation:

- settings and onboarding paths explain permissions, SMS review, and backup/export behavior more explicitly
- the public beta checklist documents install, upgrade, migration, onboarding, SMS, notification, and backup validation
- crash recovery coverage now includes the missing-wallet case in addition to the existing malformed invite and SMS parse safeguards
- the analyzer backlog is being classified for beta rather than chased indiscriminately
- the current release goal is documented stability, not new product surface area

## Beta feedback resolution milestone

This pass narrows the highest-friction beta paths without changing architecture:

- the first-wallet flow now explains wallet boundaries, personal versus shared usage, and the next step after creation
- invite acceptance now explains invalid or expired codes more clearly and shows the granted role and status before acceptance
- SMS setup now gives a stronger review-first explanation and shows rejected and duplicate counts up front
- backup and export settings now explain the local backup and restore flow in plainer language
- the top beta friction points remain wallet creation, invite acceptance, SMS setup, dashboard density, and malformed or invalid recovery paths

## Closed beta bug bash milestone

The beta bug bash tightened the highest-impact user-facing edges:

- malformed invitation payloads now fail cleanly instead of surfacing parser noise
- malformed SMS bodies are rejected explicitly by the SMS parser
- the invite screen now gives clearer invalid-code feedback and clearer success state after acceptance
- the beta dashboard continues to act as a local review surface rather than a second analytics stack
- the remaining issues are mostly release-debt warnings, not beta-blocking product bugs

## Analyzer cleanup milestone

The debt-reduction pass is now focused on reducing the warning backlog without changing behavior:

- analyzer baseline is 114 warnings with zero errors
- current measured warning count is 52 with zero errors
- the cleanup pass removed unused imports, dead code, stale TODOs, obsolete helpers, several deprecated form/color APIs, and deprecated sharing calls
- the remaining warnings are concentrated in a few style issues, older test helpers, and a small amount of legacy UI/API debt
- the cleanup plan is documented in `docs/analyzer_cleanup_plan.md`

## Release debt reduction sprint

The release-debt pass keeps behavior intact and trims release-facing noise:

- unused imports were removed from the default account/category helpers and sync service
- the settings screen now uses the modern color accessor for the divider border
- malformed invitation payloads now resolve cleanly to `null`
- malformed SMS bodies are rejected explicitly by the parser
- the current remaining warnings are mostly style debt, async-context warnings, and legacy test helpers

## Family finance management UI milestone

This pass tightened the repository/UI boundary and added dedicated local management surfaces:

- UI-facing view models now sit between the widgets and Drift-backed repositories
- wallet goals can be listed, edited, archived, deleted, and contributed to from local screens
- shared budgets can be listed, edited, and deleted from local screens
- budget activity is visible as a dedicated detail screen
- the settings screen now links to the new wallet-goal and shared-budget management screens
- the full test suite remains green after the UI boundary refactor
- keep migration behavior explicit and testable

## Budget wallet isolation milestone (P0-1)

The wallet architecture hardening pass now establishes proper budget wallet ownership:

- added `walletId` foreign-key column to `budgets` Drift schema referencing `wallets(id)` with `ON DELETE CASCADE`
- incremented database `schemaVersion` from 6 to 7 with migration logic assigning legacy budget records to default wallet (`walletId = 1`)
- updated `BudgetDao` with wallet-scoped watch (`watchBudgetsWithCategory`), fetch (`getBudgetsForWallet`), update (`updateBudget(walletId, ...)`), and delete (`deleteBudget(id, walletId)`) queries
- updated `BudgetRepositoryImpl` to pass active `walletId` to DAO operations and prevent cross-wallet budget mutations
- updated budget providers (`familyBudgetSummaryProvider`, `budgetViewModelsProvider`) to query wallet-scoped budgets
- updated sync service (`sync_service.dart`) to scope local budget payload reads and remote budget companion writes to `walletId`
- added automated test suite `test/budget_wallet_isolation_test.dart` covering wallet ownership, isolation reads, cross-wallet update/delete guards, wallet switching, legacy migration defaults, and FK cascade deletion

## Transaction wallet isolation milestone (P0-2)

The wallet architecture hardening pass now establishes complete transaction wallet isolation across DAO, repository, and provider boundaries:

- updated `TransactionDao` with wallet-scoped read, watch (`watchTransactionsInMonth`, `watchRecentTransactions`, `watchAllTransactions`), aggregation (`getMonthlySummaryTotals`, `getMonthlyExpensesForLastNMonths`), and lookup (`getTransactionById`, `getTransactionWithDetailsById`) queries
- implemented cross-wallet mutation and lookup protection guards in `TransactionDao` (`UPDATE ... WHERE id = ? AND wallet_id = ?`, `DELETE FROM ... WHERE id = ? AND wallet_id = ?`, `SELECT ... WHERE id = ? AND wallet_id = ?`)
- updated `TransactionRepositoryImpl` to pass active `walletId` to all DAO operations and expose `getTransactionById`
- updated `AccountDao` and `AccountRepositoryImpl` to compute transaction counts and balances isolated by `walletId`
- updated `dashboard_providers.dart` (`familyBudgetSummaryProvider`, `budgetViewModelsProvider`, `familyFinancialSummaryProvider`) to pass `walletId` to `getMonthlySummaryTotals`
- added comprehensive automated test suite `test/transaction_wallet_isolation_test.dart` covering transaction wallet ownership, read isolation, recent transaction isolation, monthly summary isolation, date-range isolation, category trend isolation, cross-wallet update protection, cross-wallet delete protection, transaction-by-ID lookup protection, wallet switching, dashboard/summary isolation, multiple transaction isolation, recurring transaction ownership, SMS/import ownership, and regression testing for formerly unsafe global queries

## Wallet deletion cleanup milestone (P0-3)

The wallet deletion cleanup pass ensures `WalletDao.deleteWallet()` is deterministic, transactional, and complete across all wallet-owned records:

- conducted a complete SQLite table inventory audit across all 29 database tables registered in `AppDatabase`
- corrected table name mismatches in `deleteWallet()` (`wallet_notifications`, `wallet_bills`, `feedback_entries`, `wallet_notification_preferences`, `wallet_goal_contributions`, `unrecognized_sms_entries`)
- added dependency-ordered explicit subquery deletion for indirect child tables (`wallet_allowance_payments`, `wallet_goal_schedules`, `wallet_expense_split_members`, `attachments`, `recurring_transactions`) before parent entities/accounts
- wrapped `deleteWallet()` inside an atomic Drift database transaction (`transaction(() async { ... })`) to ensure zero partial deletion states
- verified that global reference tables (`categories`, `deleted_records`) remain intact during wallet deletion
## Last-owner protection milestone (P0-4)

The last-owner protection pass enforces the fundamental wallet ownership invariant (`COUNT(owners) >= 1`):

- added `countActiveOwners(walletId)` query to `WalletDao` to accurately count active `WalletRole.owner` members
- implemented atomic pre-mutation guards in `WalletDao.updateMember`, `WalletDao.deactivateMember`, and `WalletDao.deleteMember` that throw `LastOwnerException` if a demotion or removal operation would leave a wallet with zero active owners
- updated `WalletMembersScreen` UI layer to catch `LastOwnerException` gracefully and present explanatory SnackBar messages to the user
- verified that multi-owner wallets permit valid demotions/deactivations down to 1 owner, and non-owner member operations remain unaffected
- verified that invitation acceptance adds members without reducing owner count or invalidating existing owners
- added automated test suite `test/wallet_last_owner_test.dart` containing 14 tests covering wallet creation ownership, multiple owner demotions/deactivations, last-owner removal rejection, last-owner demotion rejection, non-owner demotions/removals, cross-wallet isolation, owner-count accuracy, invitation acceptance interactions, sequential demotions, and atomic transaction failure rollback without partial mutations

## Service/repository RBAC milestone (P0-5)

The wallet authorization pass enforces RBAC below the UI layer at the service/repository/DAO boundary:

- audited `WalletPermissionService` and existing role definitions (`OWNER`, `ADMIN`, `MEMBER`, `VIEWER`) to preserve product permission semantics
- added `WalletPermissionDeniedException` and `checkPermission` helper method in `WalletDao` to evaluate actor permissions against the target `walletId`
- added RBAC permission checks below the UI in `WalletDao` for `updateMember` (`canChangeRoles`), `deactivateMember` (`canRemoveMembers`), `deleteMember` (`canRemoveMembers`), and `deleteWallet` (`canDeleteWallet`)
- updated `BudgetRepositoryImpl` to enforce `canManageBudgets` on budget creation, modification, and deletion
- updated `TransactionRepositoryImpl` to enforce `canAddTransactions` on transaction creation, modification, and deletion
- updated `WalletInvitationRepositoryImpl` to enforce `canManageMembers` on invitation creation
- preserved P0-4 last-owner protection underneath the RBAC layer so that even authorized `OWNER` operations cannot demote or remove the final active owner
- added comprehensive automated test suite `test/wallet_rbac_test.dart` containing 16 tests covering role-based permissions (`OWNER`, `ADMIN`, `MEMBER`, `VIEWER`), missing membership rejection, inactive membership rejection, cross-wallet authorization isolation, member role change & removal protection, invitation management protection, budget & transaction repository RBAC enforcement, P0-4 last-owner protection coexistence, and non-partial mutation failure atomicity

## Active-wallet validation & startup integrity milestone (P0-6)

The active wallet validation pass completes the P0 wallet architecture hardening workstream:

- established active wallet invariant enforcing wallet existence in SQLite, active wallet state, and active member lookup (`isActive == true`)
- added `isWalletValid`, `getAccessibleWallets`, and `validateActiveWallet` to `WalletDao` to provide a single, unified validation boundary for active wallet selection and restoration
- added `InvalidActiveWalletException` for invalid wallet selection attempts
- updated `CurrentWalletIdNotifier` in Riverpod settings providers to validate stored wallet IDs upon app startup, revalidate upon wallet deletion or member deactivation, and reject invalid wallet switches
- eliminated all production hardcoded fallbacks to `walletId = 1` across `Budget` entity constructors, settings screens, and provider defaults
- integrated active wallet validation with P0-3 wallet deletion so deleting an active wallet automatically revalidates and selects the next accessible valid wallet or transitions to a safe no-wallet state (`state = 0`)
- added comprehensive automated test suite `test/active_wallet_validation_test.dart` containing 15 tests covering valid wallet acceptance, non-existent wallet rejection, missing/inactive membership rejection, startup validation/restoration, cross-user wallet isolation, valid/invalid wallet switching, wallet deletion revalidation, and accessible wallet listing

## Why this matters

Without a wallet abstraction, collaboration features tend to spread across the entire schema and become hard to maintain. The wallet layer is the right boundary for:

- shared budgets
- member roles
- approvals
- settlement
- family or shared contexts
- wallet activity history
- invitation lifecycle management

## Account wallet isolation & RBAC milestone (P1-1)

The wallet architecture hardening pass now establishes complete account wallet isolation and RBAC authorization across DAO, repository, and provider boundaries:

- updated `WalletPermissionService` with `canManageAccounts` (OWNER/ADMIN allowed, MEMBER/VIEWER denied) and `canViewAccounts` permission definitions
- updated `AccountDao` methods (`watchAllAccounts`, `insertAccount`, `updateAccount`, `deleteAccount`, `getAccountById`) to accept target `walletId` and enforce atomic `WHERE id = ? AND wallet_id = ?` predicates directly in SQLite
- updated `AccountRepositoryImpl` to pass active `walletId` to all DAO operations and enforce `_walletDao.checkPermission` (`canManageAccounts`) for write operations (`addAccount`, `updateAccount`, `deleteAccount`)
- updated `accountRepositoryProvider` in `lib/core/providers/repository_providers.dart` to inject `walletDaoProvider`
- added comprehensive automated test suite `test/account_wallet_isolation_test.dart` containing 9 tests covering wallet-scoped reads, lookup isolation, cross-wallet update/delete rejection, RBAC authorization, missing/inactive membership rejection, explicit walletId/accountId mismatch rejection, and cascade deletion

## Goals, Bills & Allowances wallet isolation & RBAC milestone (P1-2)

The wallet architecture hardening pass now establishes complete wallet isolation and RBAC authorization across DAO, repository, and provider boundaries for Goals, Bills, and Allowances:

- updated `WalletPermissionService` with `canViewGoals`, `canViewBills`, `canViewAllowances` helper methods alongside existing `canManageGoals`, `canContributeToGoals`, `canManageBillsAndSchedules`, `canMarkBillsPaid`, and `canManageAllowances` permission definitions
- implemented `GoalDao`, `BillDao`, and `AllowanceDao` in `AppDatabase` with atomic `WHERE id = ? AND wallet_id = ?` SQLite predicates (and parent subqueries for child tables `WalletGoalContributions`, `WalletGoalSchedules`, `WalletAllowancePayments`)
- created `GoalRepositoryImpl`, `BillRepositoryImpl`, and `AllowanceRepositoryImpl` enforcing `_walletDao.checkPermission` before propagating `walletId` to DAOs
- registered `goalRepositoryProvider`, `billRepositoryProvider`, and `allowanceRepositoryProvider` in `lib/core/providers/repository_providers.dart`
- updated providers in `dashboard_providers.dart` (`walletGoalsProvider`, `allowanceViewModelsProvider`, `allowancePaymentViewModelsProvider`, `allowanceSpendingSummaryProvider`, `billViewModelsProvider`, `goalScheduleViewModelsProvider`) and UI screens (`wallet_goals_screen.dart`, `allowance_management_screen.dart`) to route mutations and reads through the secured repository/DAO boundary
- added comprehensive automated test suite `test/deferred_domains_wallet_isolation_test.dart` containing 23 tests covering read isolation, lookup isolation, cross-wallet update/delete rejection, RBAC authorization, missing/inactive membership rejection, explicit walletId mismatch rejection, failure atomicity, active-wallet switching, and cascade deletion

## Sync Service RBAC & wallet isolation milestone (P1-3)

The sync authorization pass closes the remaining authorization boundary in `sync_service.dart`:

- updated `WalletPermissionService` with `canSynchronizeWallet` (OWNER, ADMIN, MEMBER allowed; VIEWER, missing membership, and inactive membership denied)
- updated `SyncNotifier` in `sync_service.dart` with `_validateSyncAuthorization` to verify target wallet validity (`isWalletValid`) and actor permission (`canSynchronizeWallet`) before payload creation and incoming sync application
- updated `_buildSyncPayload` and `performSync` to accept target `walletId` and `actorAccountId` without trusting untrusted payload `walletId` values
- updated all sync table upsert helpers (`_upsertWalletMember`, `_upsertWalletInvitation`, `_upsertWalletNotification`, `_upsertWalletNotificationPreference`, `_upsertWalletGoal`, `_upsertWalletGoalContribution`, `_upsertWalletAllowance`, `_upsertWalletAllowancePayment`, `_upsertWalletGoalSchedule`, `_upsertWalletBill`, `_upsertWalletExpenseSplit`, `_upsertWalletSettlement`, `_upsertWallet`) to validate target `walletId` matching and parent entity ownership
- enforced cross-wallet entity hijack protection for incoming remote change records (`accounts`, `transactions`, `budgets`, `loans`, `peer_debts`) and remote deletions, preventing payload records from mutating entities in other wallets
- preserved atomic Drift database transaction behavior (`db.transaction`), ensuring any authorization or target validation error triggers full rollback
- added comprehensive automated test suite `test/sync_wallet_rbac_test.dart` containing 14 tests covering role-based sync permissions, target wallet validation, payload hijack attacks, child entity cross-wallet protection, mid-session membership deactivation, and failure atomicity

## Recurring Transactions wallet isolation & RBAC milestone (P2-1)

The recurring transaction hardening pass closes wallet-isolation vulnerabilities in the recurring transaction implementation:

- added `walletId` column to `recurring_transactions` table with FK to `wallets.id` ON DELETE CASCADE (schema v8 migration)
- added deterministic migration backfill: existing records assigned to wallet of their referenced account (`recurring_transactions.account_id → accounts.id → accounts.wallet_id`); orphaned records (unresolvable wallet) fail the migration clearly rather than silently assigning to wallet 1
- added `walletId` field to `RecurringTransaction` domain model following Budget/Transaction conventions
- updated `RecurringTransactionMapper` to preserve `walletId` in DB→Domain and support explicit wallet override in Domain→Companion
- updated `RecurringTransactionDao` with wallet-scoped operations: `watchAllWithDetails(walletId)`, `getActiveTemplatesWithDetails(walletId)`, `getById(id, walletId)`, `deleteTemplate(id, walletId)`, `updateTemplate(..., walletId)`, `insertTemplate(..., walletId)` — all using atomic `WHERE id = ? AND wallet_id = ?` predicates
- updated `RecurringTransactionRepositoryImpl` with `WalletDao` injection and RBAC enforcement (`canManageRecurringTransactions`: OWNER/ADMIN/MEMBER allowed, VIEWER denied; missing/inactive membership denied)
- added `hasActiveMemberWithPermission` wallet-level permission check to `WalletDao`
- added account-wallet validation: `recurring.walletId == account.walletId` enforced before create/update; cross-wallet account references rejected
- updated `ProcessRecurringTransactions` use case to preserve `walletId` in generated domain objects
- updated wallet deletion cleanup to delete recurring transactions through direct `wallet_id` ownership (not via `account_id IN (...)`)
- hardened Sync Service: outgoing filters by `walletId` and serializes it; incoming validates `remoteWalletId == walletId` and checks existing record ownership (UUID hijack protection); deletion verifies wallet ownership before deleting
- added comprehensive automated test suite `test/recurring_transaction_wallet_isolation_test.dart` containing 40 tests covering read isolation, RBAC, mutations, account ownership, cross-wallet attacks, generation security, active-wallet behavior, deletion cleanup, sync security, and migration

## Splits & Settlements wallet isolation & RBAC milestone (P2-2)

The splits/settlements/peer-debts hardening pass closes wallet-isolation vulnerabilities in the expense-splitting, settlement, and peer-debt data layer:

- hardened `peer_debts.wallet_id`: removed unsafe `DEFAULT 1` and added FK constraint to `wallets(id) ON DELETE CASCADE` (schema v8 → v9 migration). The migration backfills `wallet_id` deterministically from the linked transaction's wallet (`peer_debts.transaction_id → transactions.id → transactions.wallet_id`); orphaned records (unresolvable wallet ownership) fail the migration clearly with a descriptive error listing orphan UUIDs, never silently assigning to wallet 1
- added `uuid` columns to `wallet_expense_splits` and `wallet_settlements` tables (schema v9 migration) so they participate in UUID-based sync deletion. Existing rows backfilled with deterministic UUIDs
- added `canManageDebts(WalletRole?)` to `WalletPermissionService` (OWNER, ADMIN allowed; MEMBER and VIEWER denied) following existing permission naming conventions
- extended `WalletDao` with wallet-scoped, RBAC-enforced operations for splits, split members, settlements, and peer debts:
  - `watchSplitsForWallet(walletId)`, `getSplitsForWallet(walletId)`, `getSplitById(id, walletId)`, `insertSplit(..., walletId, actorAccountId)`, `updateSplit(..., walletId, actorAccountId)`, `deleteSplit(id, walletId, actorAccountId)`
  - `watchSplitMembersForWallet(walletId)`, `getSplitMembersForSplit(splitId, walletId)`, `insertSplitMember(..., walletId, actorAccountId)`, `updateSplitMember(..., walletId, actorAccountId)`, `deleteSplitMember(id, walletId, actorAccountId)`
  - `watchSettlementsForWallet(walletId)`, `getSettlementsForWallet(walletId)`, `getSettlementById(id, walletId)`, `insertSettlement(..., walletId, actorAccountId)`, `updateSettlement(..., walletId, actorAccountId)`, `deleteSettlement(id, walletId, actorAccountId)`
  - `getPeerDebtsForWallet(walletId)`, `getPeerDebtById(id, walletId)`, `insertPeerDebt(..., walletId, actorAccountId)`, `updatePeerDebt(..., walletId, actorAccountId)`, `deletePeerDebt(id, walletId, actorAccountId)`
- all mutations enforce atomic `WHERE id = ? AND wallet_id = ?` SQLite predicates; updates/deletes on cross-wallet records return 0 rows / false
- cross-wallet reference validation: split creation verifies `transactionId` belongs to target wallet and `paidByMemberId` belongs to target wallet; settlement creation verifies `payerMemberId` and `receiverMemberId` belong to target wallet; peer debt creation verifies `transactionId` belongs to target wallet; split member creation verifies parent split belongs to target wallet AND referenced member belongs to target wallet
- RBAC enforcement at the DAO boundary: `insertSplit` uses `canCreateSplits` (OWNER/ADMIN/MEMBER allowed, VIEWER denied); `updateSplit`, `deleteSplit`, `insertSettlement`, `updateSettlement`, `deleteSettlement` use `canManageSettlements` (OWNER/ADMIN allowed, MEMBER/VIEWER denied); `insertPeerDebt`/`updatePeerDebt`/`deletePeerDebt` use `canManageDebts` (OWNER/ADMIN allowed, MEMBER/VIEWER denied)
- fixed dashboard `splitExpenseViewModelsProvider` global read: split members are now fetched via `WHERE splitId IN (wallet splits)` subquery rather than a global table read
- sync deletion handling: added `wallet_expense_splits` and `wallet_settlements` deletion handlers with wallet ownership validation (`target.walletId == walletId` check before delete). Split members are handled via parent-split FK cascade deletion
- sync incoming validation: existing `_upsertWalletExpenseSplit` and `_upsertWalletSettlement` helpers already enforce `item.walletId == targetWalletId` and existing-record wallet ownership; no changes needed
- preserved atomic Drift database transaction behavior (`db.transaction`); any authorization or cross-wallet validation error triggers full rollback
- updated `debts_loans_screen.dart` presentation file to pass `walletId` from `currentWalletIdProvider` to `PeerDebtsCompanion.insert` (required after walletId became a non-nullable required field)
- added comprehensive automated test suite `test/splits_settlements_wallet_isolation_test.dart` containing 38 tests covering read isolation (3), mutation isolation (6), RBAC (13), cross-wallet reference attacks (5), split member attacks (4), wallet deletion integrity (1), migration safety (2), and transaction interaction (4)
- added `test/sync_deletion_wallet_isolation_test.dart` containing 6 tests covering outgoing split/settlement/PeerDebt wallet filtering and remote deletion wallet ownership validation
- added `test/peer_debt_migration_test.dart` containing 2 tests validating the schema v9 fresh-DB state requires `walletId` (no unsafe default)

## Activity Audit Trail wallet isolation & RBAC milestone (P2-3)

The audit trail hardening pass establishes a first-class, wallet-safe activity audit trail:

- added `WalletActivities` Drift table (schema v9 → v10) with `walletId` FK to `wallets.id` ON DELETE CASCADE, `actorAccountId` FK to `accounts.id` ON DELETE SET NULL, `actorMemberId` FK to `wallet_members.id` ON DELETE SET NULL, `uuid`, `action`, `entityType`, `entityId`, `entityUuid`, `details`, `metadata` (JSON), `source`, and `createdAt`
- added `WalletDao` wallet-scoped activity operations: `insertActivity(companion, walletId, {actorAccountId})`, `getActivityForWallet(walletId, {limit, offset, actorAccountId, action, entityType})`, `watchActivityForWallet(walletId, {...})` — all using atomic `WHERE walletId = ?` predicates; no update/delete methods exposed (append-only)
- implemented `logOnboardingActivity`, `logWalletCreated`, `logRoleChanged`, `logMemberRemoved`, `logMemberAdded`, and `logInvitationActivity` (replacing empty stubs)
- added `WalletPermissionService.canCreateActivity` (OWNER/ADMIN/MEMBER allowed, VIEWER denied) and `canViewAllActivity` (OWNER/ADMIN); retained `canViewActivity` (any active member)
- cross-wallet activity isolation: events are strictly wallet-scoped; a caller cannot create or read events for another wallet; actor identity must resolve to the target wallet
- append-only enforcement at the DAO layer by omitting update/delete methods for `wallet_activities`; events cannot be modified or deleted through the public API
- wallet deletion now cascades `wallet_activities` cleanup (added `wallet_activities` to `deleteWallet` direct tables)
- connected outgoing sync query to the real `wallet_activities` table (wallet-scoped read); there is no incoming `_upsertWalletActivity` handler, so audit events are effectively local-only and cannot be injected via sync
- added `test/activity_audit_trail_test.dart` containing 12 tests covering actor RBAC, cross-wallet create/read isolation, wallet-scoped ID queries, append-only behavior, action filtering, wallet-deletion cascade, and log helper methods

## Audit Event Wiring & Atomicity (P2-3A)

Wired audit event creation into the highest-value business mutation paths with atomic guarantees:

- **Transaction**: `addTransaction`, `updateTransaction`, `deleteTransaction` in `TransactionRepositoryImpl` — each wrapped in a Drift transaction; audit event inserted after business mutation, atomically committed or rolled back
- **Account**: `addAccount`, `updateAccount`, `deleteAccount` in `AccountRepositoryImpl` — atomic audit + mutation with `actorAccountId` support
- **Budget**: `addBudget`, `updateBudget`, `deleteBudget` in `BudgetRepositoryImpl` — atomic audit + mutation
- **Recurring Transaction**: `add`, `update`, `delete` in `RecurringTransactionRepositoryImpl` — atomic audit + mutation
- **Split**: `insertSplit`, `updateSplit`, `deleteSplit` in `WalletDao` — already atomic (P2-2+P2-3)
- **Settlement**: `insertSettlement`, `updateSettlement`, `deleteSettlement` in `WalletDao` — already atomic
- **PeerDebt**: `insertPeerDebt`, `updatePeerDebt`, `deletePeerDebt` in `WalletDao` — already atomic
- **Membership**: `insertMember`, `deactivateMember`, `deleteMember`, `updateMember` in `WalletDao` — already atomic with `MEMBER_ADDED`, `MEMBER_DEACTIVATED`, `MEMBER_REMOVED`, `MEMBER_ROLE_CHANGED` events
- **Invitation**: `_setStatus` in `WalletInvitationRepositoryImpl` — wrapped in Drift transaction for atomic invitation status change + member creation + audit events
- **Recurring Generation**: `ProcessRecurringTransactions` now passes `source: 'recurring'` to `addTransactionUseCase`, producing `RECURRING_GENERATED` events with `actorAccountId: null` (background operation)

### Source Classification
- `source = 'user'` for normal UI/business mutations
- `source = 'recurring'` for recurring transaction generation
- Actor identity suppressed (`null`) for non-user sources

### Audit Events Generated
`TRANSACTION_CREATED`, `TRANSACTION_UPDATED`, `TRANSACTION_DELETED`, `RECURRING_GENERATED`, `ACCOUNT_CREATED`, `ACCOUNT_UPDATED`, `ACCOUNT_DELETED`, `BUDGET_CREATED`, `BUDGET_UPDATED`, `BUDGET_DELETED`, `RECURRING_TRANSACTION_CREATED`, `RECURRING_TRANSACTION_UPDATED`, `RECURRING_TRANSACTION_DELETED`, `SPLIT_CREATED`, `SPLIT_UPDATED`, `SPLIT_DELETED`, `SETTLEMENT_CREATED`, `SETTLEMENT_UPDATED`, `SETTLEMENT_DELETED`, `PEER_DEBT_CREATED`, `PEER_DEBT_UPDATED`, `PEER_DEBT_DELETED`, `MEMBER_ADDED`, `MEMBER_REMOVED`, `MEMBER_DEACTIVATED`, `MEMBER_ROLE_CHANGED`, `INVITATION_ACCEPTED`, `INVITATION_REVOKED`, `INVITATION_EXPIRED`

### Sensitive Data
Audit events store only entity references (`entityType`, `entityId`, `entityUuid`) and optional human-readable `details`. No financial values (amounts, balances, notes) or PII are stored in audit metadata.

### Fixes
- fixed `updateMember` variable scoping bug: `existing` member reference was scoped inside `if (memberId != null)` block but referenced outside it (line 287)
- added `BudgetDao.getBudgetById` method to support audit event UUID retrieval
- updated mock files (`budget_rollover_test.mocks.dart`, `get_monthly_summary_test.mocks.dart`) to include `source` parameter on `addTransaction` mock

- added `test/audit_event_wiring_test.dart` containing 18 tests covering account/budget/transaction/split/settlement/PeerDebt/membership audit events, wallet isolation, recurring generation source classification, and sensitive data protection

## Invitation Security & Wallet Isolation (P2-5)

- **P2-5 Invitation Security & Wallet Isolation Hardening:**
    - Implemented secure `token` generation (UUIDv4) and validation for wallet invitations.
    - Enforced explicit atomic state transitions and identity validation (`accountId` matching) in the DAO layer.
    - Removed authorization bypasses in status updates and ensured audit logs are bound directly to the `actorAccountId`.
    - Isolated cross-wallet scanning vectors in invitation resolution.
    - Fixed legacy test suite to comply with stricter RBAC checks and token requirements.
- **P2-5 Invitation Security & Wallet Isolation Audit:** Performed a read-only security audit of the wallet invitation system. Identified vulnerabilities regarding lack of cryptographic tokens, authorization bypass, invitation replay, and cross-wallet manipulation. Produced a detailed implementation plan.

## SMS Import Wallet Isolation & Security Hardening (P2-4)

Implemented comprehensive wallet isolation, RBAC, audit attribution, privacy protection, and stable wallet context for the SMS import feature:

- **DAO Hardening & Ownership Predicates (`SmsParsingDao`)**:
  - `markSmsResolved(int id, {required int authorizedWalletId})`: Enforces `WHERE id = ? AND wallet_id = ?`
  - `deleteUnrecognizedSms(int id, {required int authorizedWalletId})`: Enforces `WHERE id = ? AND wallet_id = ?`
  - `insertUnrecognizedSms(companion, {authorizedWalletId})`: Validates `companion.walletId == authorizedWalletId`
  - `insertMerchantMapping(mapping, {required authorizedWalletId, actorAccountId})`: Enforces target wallet equality and RBAC via `WalletDao.checkPermission(canManageMerchantMappings)`
  - `updateMerchantMapping(mapping, {required authorizedWalletId, actorAccountId})`: Enforces RBAC check and strict conditional update (`WHERE id = ? AND wallet_id = ?`)
  - `deleteMerchantMapping(id, {required authorizedWalletId, actorAccountId})`: Enforces RBAC check and conditional deletion (`WHERE id = ? AND wallet_id = ?`)
- **Merchant Mapping RBAC**:
  - `canManageMerchantMappings`: OWNER and ADMIN allowed; MEMBER, VIEWER, inactive members, and non-members denied
- **SMS Audit Attribution (`source = 'import'`)**:
  - SMS-derived transactions specify `source: 'import'`, generating `TRANSACTION_CREATED` audit events with `actorAccountId: null` (suppressing false user attribution per P2-3A convention)
- **SMS Privacy Protection**:
  - Raw SMS message bodies (including OTPs, balances, account numbers, and phone numbers) are stripped from transaction notes
  - Transaction notes format: `[SMS] Merchant Name` (or `[AI] Merchant Name`)
  - Verified that raw SMS text is absent from audit metadata and outgoing sync payloads
  - `unrecognized_sms_entries` and `sms_import_metrics` remain strictly device-local and excluded from sync
- **Stable Wallet Context**:
  - Captured `currentWalletIdProvider` once per import operation in `SmsImportScreen`
  - Added pre-operation wallet validation (`WalletDao.isWalletValid`); fail cleanly if context is invalid
- **Test Suite**:
  - Added `test/sms_wallet_isolation_test.dart` containing 35 dedicated unit and security integration tests covering SMS isolation, merchant mapping RBAC/isolation, import wallet ownership, audit attribution, privacy invariants, failure atomicity, and Security Attacks 1 through 8

## Release hardening P0-1: Android signing and identity

- Release signing is no longer the debug key. `android/app/build.gradle.kts`
  loads `android/key.properties` at configuration time and registers a
  `release` signing config only when all four fields are present.
  `gradle.taskGraph.whenReady` fails any `assembleRelease`/`bundleRelease`/
  `packageRelease*` invocation with an actionable message when the file is
  missing or incomplete, while debug builds and tests keep working.
- Added `android/key.properties.example` and gitignored `android/key.properties`.
- Application identity moved from `com.example.expense_tracker` to
  `com.vittix.wallet` (`namespace`, `applicationId`, Kotlin package and the
  SMS capture `MethodChannel`; the Dart channel name was updated to match).
- Release builds now enable `minifyEnabled` and `shrinkResources`;
  `proguard-rules.pro` keeps ML Kit, SQLCipher/sqflite classes and app
  components. `tools/smoke_test_android.ps1` defaults updated to the new id.

## Release hardening P0-2: database encryption fails closed

- New `DatabaseEncryption.resolveOpenPlan(file, store, migrate, verify)` is the
  single decision point for opening the database:
  - Existing encrypted file → the key must verify (`integrity_check`); otherwise
    `DatabaseKeyUnavailableException` is thrown and the file is untouched. It is
    never opened unencrypted and never overwritten.
  - Existing plaintext file → migrated in place; if migration fails the app
    refuses to open it unencrypted.
  - New/empty file → created encrypted.
  - Plaintext fallback is only reachable when key creation failed, and returns a
    warning for a persistent UI banner.
- `_openConnection` now consumes a memoized `DatabaseOpenPlan`
  (`resolveDatabaseOpenPlan` / `resetDatabaseOpenPlanCache`) so key resolution
  runs once and cannot race with itself.
- `databaseOpenPlanProvider` exposes the plan (including
  `DatabaseKeyUnavailableException`) and `databaseEncryptionWarningProvider`
  exposes the plaintext warning.
- Added `DatabaseRecoveryScreen` (retry + restore from backup) and
  `DatabaseRecoveryService` (validates and atomically swaps a backup without an
  open database, keeping the previous file as `.bak`).
- Tests: `test/database_encryption_test.dart` now covers all resolution branches
  with a fake secure store (encrypted+missing key, encrypted+wrong key,
  encrypted+verified, new, new/plaintext with key failure, plaintext migration
  success/failure).

## Release hardening P0-3: SQLCipher backups verified, atomic restore

- **Finding (verified on device via `integration_test/backup_cipher_test.dart`):**
  SQLCipher's `VACUUM INTO` copies the source codec, so the snapshot is
  **encrypted with the database key** — its first 16 bytes are not
  `SQLite format 3`. The old `validate()` (plaintext header required) therefore
  rejected every real backup.
- `BackupService.validate` is now `async` and key-aware: `databaseKey` opens an
  encrypted snapshot; `passphrase` unwraps a container first. Wrong keys and
  wrong passphrases return invalid rather than throwing.
- `BackupService.restore` is atomic and non-destructive:
  1. unwrap a container and validate the candidate;
  2. stage a copy in the live file's directory and validate it again;
  3. close the DB, move the old file to `.bak`, rename the staged file in;
  4. remove old `-wal`/`-shm` only after the swap;
  5. probe the new file and restore `.bak` if it cannot be opened.
  `.bak` is kept as the last-known-good copy.
- Settings import and `DatabaseRecoveryService` pass the live database key.
- **Known limitation (needs product decision):** a raw snapshot (and the inner
  payload of a passphrase container) is still encrypted with the device
  keystore key, so it cannot be opened after keystore loss or on a new device
  unless the same key is available. Making portable backups would require
  exporting a plaintext snapshot into the passphrase container.

## Release hardening P0-4: sync tombstones re-enabled

- `deleted_records` gained a nullable `wallet_id` (schema v17). The v17
  migration creates the table if an old database never had it and adds the
  column otherwise; it is idempotent.
- `AppDatabase._ensureDeletionTriggers` installs `AFTER DELETE` triggers for
  every synced UUID table, inserting `(uuid, table_name, wallet_id, deleted_at)`
  with `deleted_at` as Unix seconds (Drift's storage format). Called from
  `onCreate` and the v17 migration.
- `insertDeletedRecord(uuid, table, {walletId})` writes a real tombstone again.
- Sync:
  - `_buildSyncPayload` filters tombstones to `walletId == current` or null and
    serialises `walletId`.
  - After a successful push, only the tombstones captured for that run are
    deleted (previously every wallet's log was wiped).
  - Pull skips tombstones belonging to another wallet, keeps a local row whose
    `updatedAt` is newer than the tombstone, blocks remote upserts that are not
    newer than a local tombstone, and clears the trigger-generated tombstone
    after applying a remote deletion so it is not echoed back.
  - The simulated server honours the same rules (newer edit beats older
    tombstone; tombstones block older client edits).
- Tests: `cloud_sync_test.dart` is enabled again (stale imports, seed wallet +
  membership, `kCurrentSchemaVersion` assertion); `sync_deletion_wallet_isolation_test.dart`
  remains green.
- `CurrentWalletIdNotifier.selectWallet` now throws `InvalidActiveWalletException`
  for an invalid wallet instead of allowing the switch; this fixes the
  pre-existing failing `active_wallet_validation_test` Test 11.

## Release hardening P0-5: sync transport and secrets

- **Transport policy:** `validateSyncUrl` accepts only `https` in release
  builds. Debug builds also accept `http` for `localhost`/`127.0.0.1`/`::1`,
  `10.x` and `192.168.x` (local development). Both the Nextcloud WebDAV URL and
  the generic sync endpoint pass through it before any request.
- **Token storage:** `syncTokenProvider` now reads/writes the platform keystore
  through `SecureStorageKeyValueStore`. `SyncTokenMigration` performs a one-time
  migration from the legacy SharedPreferences key and deletes it. A missing
  keystore (tests) degrades to "no token" rather than crashing.
- **Payload encryption:** when a sync passphrase is configured
  (`syncPassphraseProvider`, secure storage), the JSON payload is wrapped with
  `BackupService.encryptBytes` (PBKDF2-HMAC-SHA256 + AES-256-GCM, the same
  container as backups) and sent as `application/octet-stream` with
  `X-Sync-Encrypted: v1`. Responses are decrypted with
  `BackupService.isEncryptedBytes`/`decryptBytes`. Simulated sync never reads
  the keystore.
- **Log hygiene:** the sync catch block logs only `e.runtimeType` (plus a stack
  in debug), and HTTP error messages no longer embed response bodies. Tokens,
  passwords and payloads are never logged.
- Settings exposes an optional "Sync Passphrase" field.
- Tests: `test/sync_security_test.dart` covers the URL policy (release/debug,
  private hosts, malformed input) and the token migration (migrate + delete,
  prefer secure value, empty state).

## Release hardening P1-6: money stored as integer minor units

- **Audit result:** every money column in the Drift schema is already
  `integer().map(const MoneyConverter())`; SQLite stores paise/cents and Dart
  keeps `double` major units, which is what A6 intended. No Dart call sites
  needed changing for new databases.
- **Gap fixed:** databases created before schema v13 may still have physically
  `REAL` columns and there was no data migration. Schema v18 adds
  `AppDatabase.convertLegacyMoneyColumns`: for each known money column whose
  `PRAGMA table_info` type is floating point it adds a temporary INTEGER
  column, sets it to `CAST(ROUND(value * 100.0) AS INTEGER)` (half away from
  zero), drops the old column and renames the temporary one. Missing
  tables/columns and already-INTEGER columns are skipped, so it is idempotent.
- Money column map covers: `accounts.opening_balance`, `transactions.amount`,
  `recurring_transactions.amount`, `budgets.amount`, `peer_debts.amount`,
  `loans.principal_amount/emi_amount`, `wallet_bills.amount`,
  `wallet_settlements.amount`, `wallet_allowances.amount`,
  `wallet_allowance_payments.amount`,
  `wallet_goals.target_amount/current_amount`,
  `wallet_goal_contributions.amount`, `wallet_goal_schedules.amount`,
  `wallet_expense_split_members.amount_owed/settled_amount`.
- Tests: `test/money_migration_test.dart` seeds `0.1 + 0.2`, `1234.565`,
  `-(0.1 + 0.2)` and `0.005` and expects `[30, 123457, -30, 1]`; it also checks
  idempotency and that the live schema is already INTEGER.
- **Decision:** the Dart public API stays `double` (converter at the DB
  boundary). A full `double`→`int` API rewrite was rejected as high-risk; CSV
  import/export and all existing call sites remain backwards compatible.

## Release hardening P1-7: one conflict-resolution core

- `lib/features/sync/data/sync_merge.dart`:
  - `syncClockSkewTolerance = 5 minutes`; a remote `updatedAt` further in the
    future is ignored.
  - `syncConflictWindow = 2 seconds`; within that window the local row wins and
    the remote payload is recorded instead of being dropped.
  - `mergeEntityChanges<T>` is the single LWW loop; per-entity behaviour is
    supplied through `uuidOf`, `remoteUpdatedAt`, `findLocal`,
    `localUpdatedAt`, `insertRemote`, `updateRemote` and `recordConflict`.
- Replaced the seven copied LWW blocks in `sync_service.dart` (categories,
  accounts, transactions, budgets, recurring, loans, peer debts). The generic
  merge also enforces tombstones, so the local `blockedByTombstone` helper was
  removed.
- New `sync_conflicts` table (schema v19) stores `walletId`, `entity`, `uuid`,
  `localUpdatedAt`, `remoteUpdatedAt`, `remoteJson` and `recordedAt`. Inserts
  are deduplicated on `(entity, uuid, remoteUpdatedAt)` so repeated syncs do
  not grow the log.
- Tests: `test/sync_merge_test.dart` covers future-clock skew, newer/older
  remote, near-simultaneous conflicts, inserts and tombstone blocking. The
  existing cloud-sync and RBAC suites stay green.

## Release hardening P1-8: no more swallowed errors

- New `core/utils/app_logger.dart` (`AppLogger.info/warn/error`) is the single
  logging sink; every method returns immediately in release builds. Stack traces
  are emitted as plain text because `debugPrintStack` asserts on the
  "asynchronous gap" markers present in test stacks.
- Replaced every `catch (_)` with a targeted `on` clause:
  - `csv_importer.dart`: per-row import and preview now distinguish
    `FormatException` from other `Exception`s, increment `skipped`, record
    `skippedReasons` (`"Row N: <reason>"`) and log. Date-format probing catches
    `FormatException` as an expected "try next format" path.
  - `pdf_import_screen.dart` / `sms_import_screen.dart`: an invalid
    user-supplied merchant-mapping regex (`FormatException`) is logged and
    skipped; duplicate unrecognised-SMS inserts (`SqliteException`) are logged.
  - `settings_providers.dart`: wallet revalidation catches `Object` (a closed
    database during teardown used to leak as an unhandled `StateError`) and logs;
    dashboard widget JSON catches `FormatException`/`TypeError`.
  - `accounts_overview_widget.dart`: unknown currency codes (`ArgumentError`) log.
  - `backup_service.dart`, `database_encryption.dart`, `auto_backup.dart`: file
    probes catch `FileSystemException`; encryption probes catch
    `SqliteException`; failed pruning logs.
  - `pin_hasher.dart`: corrupt hash (`FormatException`) fails verification and logs.
  - `notification_service.dart`: exact-alarm `PlatformException` logs before
    falling back to inexact alarms.
  - `add_transaction_screen.dart`: category-suggestion failures log.
- `CsvImportSummary` gained `skippedReasons`; the SMS and PDF screens already
  display candidate/rejected/duplicate totals. No CSV import UI is currently
  wired up, so the summary is returned to callers.

## Release hardening P1-9: PIN lockout clock and KDF cost

- `PinAttemptLimiter` stores two independent clocks:
  - a persisted wall-clock high-water mark (`pin_last_seen_epoch_ms`); effective
    "now" is `max(now, lastSeen)`, so moving the device clock backwards cannot
    shorten or clear a lockout, and
  - a `Stopwatch` deadline that is only trusted when the stored process id
    matches the current process (`pin_lock_process`). This protects the
    lockout within a session; after a restart the high-water mark takes over.
- Explicit `now` arguments (tests) use wall-clock semantics only, so synthetic
  times remain deterministic.
- `PinHasher.defaultIterations` is now 210 000 (OWASP floor). Derivation runs
  via `Isolate.run` with an inline fallback for platforms without isolates.
- `needsUpgrade` returns true for legacy v1 hashes and for v2 hashes with fewer
  than 210 000 iterations; the lock screen already re-hashes on success.
- Tests: `pin_hashing_test.dart` gained a clock-rollback lockout test and an
  older-v2 upgrade test.

## Release hardening P2-10: duplicate files removed

- Every one-line export shim under `lib/presentation/**` (17 files) and
  `lib/core/providers/settings_providers.dart` /
  `lib/core/providers/dashboard_providers.dart` was deleted; imports now point
  directly at the live copies under `lib/features/**` or
  `lib/core/presentation/**`.
- Duplicated symbols removed: `add_transaction_screen`,
  `transaction_list_item`, `recent_transactions_list`, `category_report_screen`,
  `dashboard_shimmer`, `shimmer_list`, `empty_state_widget`,
  `error_display_widget`, `dashboard_providers`, `settings_providers`. The same
  pass also removed the budget, dashboard-header, spending-pie/insights,
  account-report and trend-report shims.
- Two unreachable screens that referenced non-existent DAOs were deleted:
  `features/notifications/data/notification_action_center_screen.dart` and
  `features/settings/presentation/feedback_screen.dart`. `FeedbackEntries`
  remains in the schema for a future UI.
- `walletInvitationsProvider` corrected from `FutureProvider` (returning a
  `Stream`, which did not compile) to `StreamProvider`; `appDatabaseProvider`
  replaced with `databaseProvider`.
- `lib/data/**` and `lib/domain/**` were **kept**: they are re-export shims used
  by over a hundred imports, not dead code. Removing them is a separate,
  larger move.
- Result: `flutter analyze` went from 10 errors to **0 errors**.

## Release hardening P2-11: database and sync service split

- `lib/core/database/app_database.dart` reduced from ~2,600 lines to 347.
  - Each DAO now lives in `lib/core/database/daos/<name>_dao.dart` as a `part`
    of the database library. Because Drift's generated mixins are private to the
    library, parts (not separate libraries) keep `_$WalletDaoMixin` etc. visible
    without changing the public API.
  - Extracted DAOs: Wallet, Account, Transaction, Budget, RecurringTransaction,
    Allowance, Bill, Category, Goal, User, Payee, TransactionTag, Attachment.
    (`DebtsDao`, `SmsParsingDao`, `SmsImportMetricsDao` already lived in their
    feature folders.)
  - Migrations moved to `lib/core/database/migrations/database_migrations.dart`
    as an extension with `createSchema`, `upgradeSchema`, and one
    `migrateToVn` function per version (v2-v19). Empty historical steps (v6)
    are explicit no-ops.
- `sync_service.dart` split into a coordinator plus parts:
  - `sync_entity_upserts.dart` holds the per-entity upsert handlers,
  - `sync_simulated_server.dart` holds the simulated server,
  - `sync_merge.dart` (P1-7) holds the generic per-entity merge adapters.
- No generated code or public API changed; full suite stays green.

## Release hardening P2-12: one DI approach

- `get_it` was declared in `pubspec.yaml` but never imported anywhere in
  `lib/`, `test/` or `integration_test/`. Riverpod is the real DI layer:
  `ProviderScope` at the root, ~495 `ref.watch`/`ref.read` call sites across 74
  files, and `ProviderContainer` overrides in tests.
- Removed the `get_it` dependency (and its lockfile entry) rather than keeping
  two competing service locators. Riverpod was chosen because it is already the
  de-facto system, supports widget-scoped lifetimes and test overrides, and
  removing it would have meant rewriting essentially the whole app.

## Release hardening P2-13: strict tooling, startup and docs

- `analysis_options.yaml` enables strict casts/inference/raw types and the
  requested lints. The analyzer went from 210 issues (10 errors) to **0**
  across `lib/`, `test/` and `integration_test/`.
- Automatic `dart fix --apply` handled 162 diagnostics (const constructors,
  imports, super parameters, redundant null assertions). Remaining strict-mode
  work was fixed by hand: explicit `<void>`/`<String>` route and dialog types,
  typed empty stub collections, `Future<void>.delayed`, mounted guards,
  `await`/`unawaited`, typed catch clauses, `SharePlus`, `onReorderItem`,
  `AndroidOptions()`, and test import hides.
- Tests: `cloud_sync_test.dart` and `debts_loans_test.dart` re-enabled (wallet +
  member seeding, current imports); `widget_test.dart` is a real smoke test. The
  stale `app_lock_test.dart.isolated` was deleted; PIN hashing and lockout are
  covered by `pin_hashing_test.dart`.
- README rewritten with setup, architecture, security model, backup/restore,
  sync, migration and Play SMS-permission guidance. `pubspec.yaml` description
  is real and `clock` is now a direct dependency (used by `AppLockWrapper`).
- Startup: the fixed two-second delay is gone. `main.dart` waits for the first
  frame, then for the database plan and a `SELECT 1` probe (which runs
  migrations). Notifications, recurring processing and automatic backup each
  run in their own `_runOncePerDay` gate with their own error handler; a failed
  gate is retried on the next launch instead of being marked done.

## Release hardening P2-14: Android SMS policy and exact alarms

- README now carries the Play permission declaration rationale for
  `READ_SMS`/`RECEIVE_SMS`: user-initiated SMS import and on-device capture only,
  device-local storage, no SMS content in sync/audit, and no prompt for users
  who never open the feature.
- **Fully optional SMS:** `kSmsImportEnabled` (`SMS_IMPORT_ENABLED` dart-define)
  hides the Settings tile and short-circuits `SmsImportScreen`. On the Gradle
  side, `vittix.smsImport=false` makes `androidComponents` add
  `src/noSms/AndroidManifest.xml`, which removes both permissions (also the
  copies declared by the `android_sms_reader` plugin) and the
  `com.vittix.wallet.SmsCaptureReceiver`. A no-SMS build therefore has no SMS
  capability and every other feature still works.
- **Exact alarms:** `NotificationService._androidScheduleMode()` calls
  `canScheduleExactNotifications()` and uses `exactAllowWhileIdle` only when
  permitted, otherwise `inexactAllowWhileIdle`. The `PlatformException`
  fallback remains as a second line of defence. README documents that Play may
  reject `SCHEDULE_EXACT_ALARM` and that the app then stays on inexact alarms.

## Release hardening P2-15 to P2-18: identity, dependencies, CI and safe deletion

- **P2-15 package identity.** The Dart package is now `vittix_wallet` (was
  `expense_tracker`). 887 imports were rewritten mechanically; no runtime string
  used the old name, so no stored key, database filename or directory changed and
  existing installs are unaffected. Android identity was already
  `com.vittix.wallet`.
- **P2-16 dependencies.** `alfred`, `go_router`, `permission_handler` and
  `flex_color_scheme` were removed. Each was verified unreferenced before
  removal. Navigation remains 33 `MaterialPageRoute` call sites plus one
  `Navigator.push`; the `go_router` decision is recorded as open in
  `docs/release-plan.md` rather than silently resolved by deleting the
  dependency.
- **P2-17 CI.** `.github/workflows/ci.yml` runs analyze, test and a Drift codegen
  drift check in report-only mode, so the first runs establish the real baseline
  instead of failing. The roadmap's "0 issues / 444 passing" figure predates
  these changes and has not been re-verified.
- **P2-18 safe deletion.** Category and account deletion now offer to move the
  blocking transactions to a replacement before deleting, using
  `countTransactionsForCategory`, `reassignAndDeleteCategory` and
  `reassignAndDeleteAccount`. Category operations cover the subtree.
  `CategoryRepositoryImpl.deleteCategory` no longer relies on the `parentId`
  cascade, which never ran because `PRAGMA foreign_keys` is off — that had been
  leaving orphaned subcategories behind despite the dialog promising otherwise.
  `reassignAndDeleteAccount` validates that the target account belongs to the
  active wallet, preserving the isolation boundary.
- **Still open.** `Categories` has no `walletId` column, so categories are global
  rather than wallet-scoped. Changing that is a schema change and is tracked in
  `docs/release-plan.md`, not addressed here. `PRAGMA foreign_keys` itself
  remains disabled.
- **Review pass (static only).** The combined change set was reviewed end to end
  and `git diff --check` is now clean. Fixed during review: the workflow pins
  Flutter, checks formatting and lockfile drift, and detects untracked generated
  files (the earlier `git diff --quiet` check missed them); report-only mode is
  one explicit switch with an enforcement gate and a PASS/FAIL/NOT RUN summary;
  category reassignment rejects a non-existent target; the delete dialog
  discloses that categories are shared across wallets; `budget_list_item.dart`
  was normalised to LF and `docs/history.md` lost a stray trailing blank line.
  No Flutter or Dart SDK was available, so analyzer, formatter, codegen and tests
  remain unexecuted. See `docs/audits/VW_P2_CHANGESET_REVIEW.md`.

## Remediation file inventory (2026-12-08)

Task 1: lib/core/services/restore_coordinator.dart; test/restore_coordinator_test.dart.

Task 2: lib/features/debts/data/debts_dao.dart; lib/features/debts/data/debts_repository.dart; lib/features/debts/presentation/debts_loans_screen.dart; lib/core/providers/repository_providers.dart; test/debts_repository_test.dart. The repository/provider and tests also receive actor context in Task 3. Historical incorrectly assigned rows are not automatically reassigned; their intended wallet cannot safely be inferred.

Task 3 source and test files (including shared Task 2 files):

- lib/core/database/daos/wallet_dao.dart
- lib/core/providers/repository_providers.dart
- lib/core/providers/usecase_providers.dart
- lib/core/presentation/wallet_startup_gate.dart
- lib/features/accounts/data/account_repository_impl.dart
- lib/features/bills/data/bill_repository_impl.dart
- lib/features/budgets/data/budget_repository_impl.dart
- lib/features/debts/data/debts_repository.dart
- lib/features/family/data/allowance_repository_impl.dart
- lib/features/family/data/wallet_invitation_repository.dart
- lib/features/family/domain/wallet_permissions.dart
- lib/features/family/presentation/wallet_invitation_screen.dart
- lib/features/family/presentation/wallet_members_screen.dart
- lib/features/goals/data/goal_repository_impl.dart
- lib/features/recurring/data/recurring_generation_service.dart
- lib/features/recurring/data/recurring_transaction_repository_impl.dart
- lib/features/recurring/domain/usecases/process_recurring_transactions.dart
- lib/features/settings/presentation/guided_onboarding_screen.dart
- lib/features/settings/presentation/settings_screen.dart
- lib/features/settings/presentation/settings_providers.dart
- lib/features/sync/data/sync_service.dart
- lib/features/transactions/data/transaction_repository_impl.dart
- lib/features/users/presentation/active_actor_prompt.dart
- lib/features/users/presentation/active_actor_provider.dart
- lib/main.dart
- lib/sms/data/sms_parsing_dao.dart
- lib/sms/merchant_mappings_screen.dart
- lib/sms/sms_import_screen.dart
- test/account_wallet_isolation_test.dart
- test/active_actor_provider_test.dart
- test/active_wallet_validation_test.dart
- test/activity_audit_trail_test.dart
- test/audit_actor_identity_test.dart
- test/audit_event_wiring_test.dart
- test/budget_wallet_isolation_test.dart
- test/category_account_reassign_test.dart
- test/cloud_sync_test.dart
- test/debts_loans_test.dart
- test/debts_repository_test.dart
- test/deferred_domains_wallet_isolation_test.dart
- test/recurring_generation_service_test.dart
- test/recurring_transaction_wallet_isolation_test.dart
- test/sms_wallet_isolation_test.dart
- test/sync_wallet_rbac_test.dart
- test/local_actor_recovery_test.dart
- test/wallet_startup_gate_test.dart
- test/splits_settlements_wallet_isolation_test.dart
- test/support/wallet_actor_fixtures.dart
- test/transaction_wallet_isolation_test.dart
- test/transfer_atomicity_test.dart
- test/user_provider_test.dart
- test/wallet_actor_identity_test.dart
- test/wallet_deletion_test.dart
- test/wallet_invitation_security_test.dart
- test/wallet_last_owner_test.dart
- test/wallet_rbac_test.dart

Task 4 native files:

- android/app/build.gradle.kts
- android/app/src/main/kotlin/com/vittix/wallet/MainActivity.kt
- android/app/src/main/kotlin/com/vittix/wallet/SmsCaptureIo.kt
- android/app/src/main/kotlin/com/vittix/wallet/SmsCapturePolicy.kt
- android/app/src/main/kotlin/com/vittix/wallet/SmsCaptureReceiver.kt
- android/app/src/main/kotlin/com/vittix/wallet/SmsCaptureStore.kt
- android/app/src/test/kotlin/com/vittix/wallet/SmsCaptureTest.kt

Shared documentation: docs/history.md, docs/analysis.md, docs/roadmap.md. No Drift table, schema version, defaults or generated code changed. No build_runner, commits or pushes. The pre-existing pubspec.lock resolution changes remain outside the proposed code commits. M1_MILESTONE_STATUS.md retains separate historical-session notes and a later evidence-scope notice; it is not newly verified Android evidence.

## Deep-audit remediation (2026-12-21)

Full issue-remediation pass from the 2026-12-20 code audit. Verified locally on
Flutter 3.50.3 / Dart 3.14.3: `flutter test` 779/779 pass, `dart format`
0 of 385 files changed, `flutter analyze` 0 errors / 0 warnings (112 infos, all
the `package:flutter/material.dart` → `material_ui` deprecation that only fires
on the newer local SDK; CI pins 3.47.9 with `--no-fatal-infos`), and
`build_runner` produced no `.g.dart` drift (no schema change). The committed
`pubspec.lock` is untouched; local resolution drift from the newer SDK was
reverted.

Tree repair: restored the unstaged-deleted `test/` tree (CI's test gate failed
without it) and `git add`ed the untracked Kotlin files
(`SmsCaptureIo.kt`, `SmsCapturePolicy.kt`, `android/app/src/test/`) that
tracked code calls, so a fresh clone builds again. The desktop/web platform
deletions were left unstaged for a deliberate scope decision.

Code fixes: SMS parser gained hard OTP exclusions plus fallback exclusions for
promotional/future-tense/failed messages (mirroring `SmsCapturePolicy`);
e-mandate saves now roll the first due date past today via
`firstUpcomingOccurrence` (shared `nextRecurringDue` stepping with the
generator), preventing fabricated catch-up expenses; duplicate-skipped SMS
record their hash. `WalletDao.updateMember` now requires an owner actor to
grant the owner role, merges companions over the stored row so `userId`
survives role changes, and sync skips remote member payloads that would remove
the last active owner. In-app restore passes `closeLiveDatabase` through both
the V1 and coordinator paths; verify-backup writes its plaintext candidate to
app-private temp storage. The startup failure screen links to
`DatabaseRecoveryScreen`. The transaction repository rejects accounts outside
the active wallet. Foreign keys are enforced in `beforeOpen`, the account
deletion audit is written before the delete (cascade order), and the affected
fixtures/tests were migrated to the enforced semantics. Sync update companions
carry transfer/payment-method/refund/archive columns; tombstones are pruned by
age (30 days) instead of being deleted after the first push — the remote-deletion
path no longer erases local tombstones on echo; per-row merge errors are
counted and logged; simulated sync defaults to off. Dashboard providers compute
member/family/allowance/insight summaries with wallet-scoped SQL aggregates and
recompute on transaction table updates; `cashflowProjectionProvider` is real;
goal schedules join wallet goals (wallet-scoped); the transaction list caches
one drift stream per month; transfers classify via `transferGroupId` with a
legacy `[Transfer]` note fallback.

Tests added: `sms_parser_exclusions_test.dart`, `sms_mandate_scheduling_test.dart`,
`wallet_member_role_change_test.dart`, `transaction_wallet_binding_test.dart`,
`sync_remote_update_preserves_columns_test.dart`, `transfer_classification_test.dart`
(dashboard/UI cluster). Updated fixtures: `active_wallet_validation_test.dart`
(per-wallet accounts + `actorUserId`), `wallet_invitation_security_test.dart`
(resolved default-account ids), `cloud_sync_test.dart`, `debts_loans_test.dart`,
`local_actor_recovery_test.dart`, `sync_wallet_rbac_test.dart` (explicit
simulated-sync opt-in), `restore_validator_test.dart` (FK-off orphan
fabrication), `sms_wallet_isolation_test.dart` (attack tests now expect
rejection). `getAccessibleWallets`, `validateActiveWallet`, `revalidate` and
`selectWallet` accept `actorUserId` alongside `actorAccountId`.

Remaining work is tracked in `docs/roadmap.md` (sync uuid identity, Nextcloud
push, payload compaction, `material_ui` import migration).

## Sync identity rebuild, Nextcloud round trip, dead-code removal (2026-12-21)

- **Schema v24:** `wallet_members.uuid` (uuid v4 client default) with a
  migration that backfills existing rows from `randomblob`. Wallets already
  carried a uuid; members did not, so two devices could never agree on the
  same membership row.
- **Uuid identity:** the sync payload carries `walletUuid`; the response
  validation and the wallet/member upserts match by uuid first. Wallet rows
  keep their local id (every local reference is by id), unknown wallet uuids
  are skipped, and member rows from other devices are never materialised
  (their `accountId` binding is device-local) — role and activity changes
  propagate through the uuid update path. Legacy peers without uuids keep the
  historical id-based behaviour.
- **Nextcloud transport:** each wallet has its own state file
  (`vittix_sync_<walletUuid>.json`). `_runSyncServerMerge`
  (`mergeIntoServerState`) is shared between the simulated server and the
  Nextcloud branch: download, merge, upload, then apply the response locally.
  An upload failure leaves the local database untouched. A passphrase-protected
  state file reuses the backup AES-GCM container.
- **Latent bugs fixed on the way:** `_readWalletForSync` used
  `strftime('%s', created_at)` on integer-stored timestamps, silently producing
  epoch-0 wallet payloads (they could never win LWW and broke JSON encoding);
  the simulated-server response filter dropped rows without an `updatedAt`
  column, so member changes never round-tripped; the generic-server branch
  JSON-encoded a payload containing raw `DateTime`s.
- **Dead code removed:** `lib/api/web_dashboard_ui.dart` (892 lines, no
  importers) and all 43 one-line re-export shims under `lib/domain`, `lib/data`,
  `lib/shared` and parts of `lib/core`; ~200 import sites across `lib/` and
  `test/` now reference the real feature modules.
- **Tests:** `sync_uuid_identity_test.dart` (different local ids, same uuids)
  and `nextcloud_sync_roundtrip_test.dart` (first-sync upload, remote merge,
  failed-upload rollback) via an injected `http.Client`.

## Payload compaction (schema v25, 2026-12-21)

The synced tables without an `updatedAt` watermark gained one (wallet_members,
wallet_invitations, wallet_activities, wallet_notifications,
wallet_goal_contributions, wallet_allowance_payments, wallet_expense_splits,
wallet_settlements); the other five synced tables already carried it. The v25
migration adds the nullable column and backfills existing rows to the
migration instant, so the first sync after an upgrade pushes each row exactly
once. `_buildSyncPayload` now applies a per-table cutoff filter to all synced
tables, and the update paths (wallet member deactivation/role changes,
invitation consume/revoke, bill/allowance/goal updates, split and settlement
edits) advance the watermark so edits are pushed. The sync upserts fall back
through createdAt/joinedAt for legacy peers and apply the remote watermark on
merge. Tests: hand-built v24 → v25 upgrade fixture
(`schema_v25_migration_test.dart`) and push/apply cutoff behaviour
(`sync_payload_compaction_test.dart`). Verified: full suite passes, formatter
clean, analyzer 0 errors/warnings, no codegen drift beyond the v25 schema.

## Android toolchain alignment (2026-12-21)

Built the Android app locally on the Flutter 3.50.3 toolchain to run the
Kotlin capture-gate tests. Three build files needed alignment with Flutter
3.50's minimums: Gradle wrapper 9.1.0 → 9.3.1, Android Gradle Plugin
9.0.1 → 9.1.1, Robolectric 4.14.1 → 4.16.1 (4.14.1's ASM cannot read the
Java 25 class files emitted by the Android Studio JBR 25 daemon). Result:
`:app:testDebugUnitTest` passes (SmsCaptureTest 10/10, 0 failures) and
`flutter build apk --debug` succeeds. CI's analyze/test gates do not build
Android and are unaffected; the previous pairing (Flutter 3.47.9 + Gradle
9.1.0 + AGP 9.0.1) also satisfies the raised minimums, so CI configuration
is unchanged.
