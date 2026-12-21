# Roadmap

Verified on 2026-12-08, Flutter 3.44.0 stable / Dart 3.12.0: focused results below are from this review. Older backlog checkmarks preserve historical reports rather than new independent verification.

## Current milestone

Current correction pass is desktop-verified: startup error/retry handling and exact sync actor-mismatch proof pass the full 650-test suite, analyzer reports no issues and formatter changes 0 of 361 files. The local owner-claim design is explicitly approved. Older gate counts below are historical results; F-04 is separate.

- [x] F-03 source ownership and rollback-file collision guard (19 focused tests pass on 2026-12-08, Flutter 3.44.0; combined validation passes 646 tests)
- [x] F-02 debt/loan wallet boundary and WalletDao update ownership (7 focused tests pass on 2026-12-08, Flutter 3.44.0; combined validation passes 646 tests)
- [x] F-01 invitation/sync actor identity and explicit in-place owner setup (local owner-claim design explicitly retained by the user after review)
- [x] Validate startup error/retry handling and exact owner sync actor-mismatch regression (48 focused tests; final 650 tests pass on 2026-12-08, Flutter 3.44.0)
- [ ] F-04 existing native edits preserved separately; native tests and policy approval are not established by this review

- [x] Add wallet schema
- [x] Add wallet membership roles
- [x] Keep legacy single-user data mapped into a default wallet
- [x] Add current wallet selection
- [x] Scope core repositories and reporting to the active wallet
- [x] Add wallet isolation tests for the main expense flows
- [x] Add migration validation for wallet-owned table defaults
- [x] Add wallet member roles and wallet activity foundation
- [x] Add transaction audit fields for collaboration readiness
- [x] Finish transaction attribution on all write paths
- [x] Surface member management in the UI
- [x] Expose wallet activity feed in the app shell
- [x] Add wallet invitation schema and lifecycle states
- [x] Add invitation repository scaffolding
- [x] Centralize collaboration permission checks
- [x] Add activity hooks for member and budget changes
- [x] Add invitation management screen
- [x] Add QR/code export for local invitations
- [x] Add dashboard member contribution summaries
- [x] Add invitation acceptance flow
- [x] Make active wallet visible in dashboard
- [x] Add wallet-level shared budgets
- [x] Add wallet goal schema and contribution tracking
- [x] Add family budget and family financial dashboard summaries
- [x] Extend permissions for budget and goal access
- [x] Introduce UI-facing family finance view models
- [x] Add wallet-goal management screen
- [x] Add shared-budget management screen
- [x] Add budget activity detail screen
- [x] Add wallet allowance schema and payment tracking
- [x] Add allowance management screen
- [x] Add allowance detail screen
- [x] Add allowance summary providers and child spending summary
- [x] Add allowance characterization tests
- [x] Add recurring goal schedules
- [x] Add wallet bill schema and reminders foundation
- [x] Add family commitment dashboard summary
- [x] Add family commitments screen
- [x] Add commitment characterization tests
- [x] Add wallet-native recurrence service
- [x] Add goal, allowance, and bill forecast providers
- [x] Add family automation dashboard section
- [x] Add family automation characterization tests
- [x] Add expense split schema
- [x] Add settlement schema
- [x] Add member balance provider
- [x] Add settlement history screen
- [x] Add balance widget
- [x] Add split and settlement characterization tests
- [x] Add split expense editor screen
- [x] Add split detail screen
- [x] Add settlement entry screen
- [x] Add balance widget
- [x] Add split UI visibility tests
- [x] Add wallet notifications and action center
- [x] Add notification preferences
- [x] Add attention-needed dashboard widget
- [x] Add notification generation and dismissal tests
- [x] Add forecast history trends
- [x] Improve SMS merchant and duplicate detection
- [x] Add spending insights summaries
- [x] Validate production-readiness workflows
- [x] Add release checklist
- [x] Document forecast persistence tradeoff
- [x] Add local beta feedback capture
- [x] Add SMS import quality metrics
- [x] Surface beta feedback in settings
- [x] Document analyzer cleanup baseline
- [x] Remove obvious unused imports from touched files
- [x] Reduce analyzer warnings to 57
- [x] Reduce analyzer warnings to 54
- [x] Add beta metrics dashboard
- [x] Add friction tracking
- [x] Add feedback categorization
- [x] Add SMS accuracy reporting
- [x] Add feedback review summary
- [x] Add workflow friction summary
- [x] Simplify default dashboard
- [x] Add wallet onboarding banner
- [x] Add SMS import introduction
- [x] Improve empty states for family finance screens
- [x] Add guided wallet creation flow
- [x] Track onboarding funnel progress
- [x] Add beta observation dashboard
- [x] Add beta health score
- [x] Add public beta checklist
- [x] Add crash recovery audit coverage
- [x] Improve first-wallet onboarding copy
- [x] Clarify invite acceptance preview and invalid-code feedback
- [x] Clarify SMS setup review-first messaging
- [x] Clarify backup/export release settings copy
- [x] Reject malformed invite payloads cleanly
- [x] Reject malformed SMS bodies explicitly
- [x] Remove unused default helper imports
- [x] Replace settings divider opacity accessor
- [x] P0-1 Budget Wallet Isolation (walletId added to schema v7, BudgetDao/Repository isolation, cross-wallet guards, automated test suite)
- [x] P0-2 TransactionDao Wallet Isolation (TransactionDao/Repository/Provider isolation, cross-wallet update/delete guards, automated test suite)
- [x] P0-3 deleteWallet() Cleanup Completeness (inventory audit of 26 wallet-owned/child tables, subquery child deletion, exact SQLite table names, atomic Drift transaction, automated test suite)
- [x] P0-4 Last-Owner Protection (COUNT(owners) >= 1 invariant, LastOwnerException guards in WalletDao, UI error handling, automated test suite)
- [x] P0-5 Service/Repository RBAC Enforcement (RBAC checks below UI at DAO/repository level, WalletPermissionDeniedException, target wallet scoping, cross-wallet isolation, automated test suite)
- [x] P0-6 Active-Wallet Validation & Startup Integrity (SQLite existence, active state, active membership validation, CurrentWalletIdNotifier validation & revalidation, elimination of walletId = 1 fallbacks, automated test suite)
- [x] P1-1 Account Wallet Isolation & RBAC (AccountDao/Repository wallet isolation, WHERE id = ? AND wallet_id = ? predicates, WalletPermissionService.canManageAccounts, cross-wallet guards, automated test suite)
- [x] P1-2 Goals, Bills & Allowances Wallet Isolation & RBAC (GoalDao/BillDao/AllowanceDao & Repository wallet isolation, atomic SQL predicates, child ownership subqueries, WalletPermissionService rules, automated test suite)
- [x] P1-3 Sync Service RBAC & Wallet Isolation (SyncService authorization boundary, target wallet & actor membership validation, payload hijack & child entity protection, Drift transaction failure atomicity, automated test suite)
- [x] P2-1 Recurring Transactions Wallet Isolation & RBAC (recurring transaction wallet ownership, DAO isolation, repository RBAC, account-wallet validation, generated transaction wallet integrity, wallet deletion cleanup, Sync Service recurring-transaction hardening, active-wallet integration, tests)
- [x] P2-2 Splits & Settlements Wallet Isolation & RBAC (peer_debts wallet FK hardening, schema v8→v9 migration with deterministic backfill, splits/settlements/peer-debts wallet-scoped DAO with RBAC, cross-wallet reference validation, split member parent-owned model, sync deletion protection, dashboard wallet isolation, wallet deletion integrity, 46 new tests)
- [x] P2-5 Invitation Security & Wallet Isolation Hardening (Cryptographic token generation for wallet invitations, token-gated invitation acceptance, atomic state transitions, strict target account validation, cross-wallet isolation for invitation operations, actor-bound audit logging, 12 new tests)
- [x] P2-3 Activity Audit Trail Wallet Isolation & RBAC (WalletActivities schema v10, wallet-scoped activity DAO with RBAC, append-only enforcement, actor identity via FKs, cross-wallet isolation, wallet deletion cascade, sync local-only, 12 new tests)
- [x] P2-3A Audit Event Wiring & Atomicity (audit events wired into Transaction, Account, Budget, Recurring Transaction, Split, Settlement, PeerDebt, Membership, Invitation mutations; atomic transaction + audit; source classification for recurring generation; no sensitive data in audit metadata; 18 new tests)
- [x] P2-4 SMS Import Wallet Isolation & Security Hardening (SmsParsingDao strict ownership predicates & RBAC; SMS transaction audit source: 'import' with suppressed actor; raw SMS privacy fix in transaction notes, audit, and sync; stable wallet context & pre-validation in SmsImportScreen; 35 new security/privacy/isolation tests)

## Next milestone

After the correction gate, review topic-based commit file groups and validate actor selection, in-place owner setup, encrypted restore preservation and wallet 2 debt flows on Android devices. SMS/native validation is separate F-04 work.
- [x] Finish wallet-aware cleanup on remaining screens and edge cases
- [x] Harden wallet switching UX
- [x] Expand wallet-isolation tests for additional reporting paths
- [x] Validate migration behavior on older installs
- [x] Add historical upgrade-path migration tests for schema evolution
- [x] Enforce permissions for invalid collaboration operations
- [x] Audit attribution for remaining repository write paths
- [x] Add in-app beta feedback reporting
- [x] Track SMS import accept/reject/duplicate metrics
- [x] Keep performance monitoring documented rather than persisted
- [ ] Reduce analyzer warning backlog
- [ ] Replace deprecated APIs in low-risk UI files
- [ ] Remove dead test infrastructure
- [ ] Consolidate the dense dashboard summary stack
- [ ] Improve first-time wallet creation and invite onboarding flow
- [ ] Reduce SMS import friction during initial setup
- [ ] Add invite transport when the delivery channel is decided
- [ ] Add goal editing/removal UI
- [ ] Add budget activity detail views
- [ ] Add dedicated goal and budget management screens
- [ ] Add richer goal archive/history semantics
- [ ] Add previous-value diffs to budget activity detail
- [ ] Improve allowance member selection and due-date handling
- [ ] Add richer allowance history and archive semantics
- [ ] Expand allowance dashboard widgets
- [ ] Improve goal schedule editing and forecasting
- [ ] Add bill payment automation and overdue state transitions
- [ ] Add richer bill reminder dashboard widgets
- [ ] Add execution persistence for generated recurrence events
- [ ] Add stricter bill status refresh automation
- [ ] Add forecast history and trend views
- [ ] Add split expense editor UI
- [ ] Add balance adjustment audit details
- [ ] Add richer settlement history and filters
- [ ] Add settlement edit flow
- [ ] Add before/after audit diffs in UI
- [ ] Add split and settlement filters
- [ ] Add richer per-notification actions
- [ ] Add notification activity mention support
- [ ] Add notification delivery timing controls
- [ ] Track forecast accuracy over time
- [ ] Add stronger anomaly detection
- [ ] Add deeper bill automation persistence
- [ ] Add more contextual notification grouping
- [ ] Continue warning cleanup in legacy UI code
- [ ] Decide whether forecast history needs persistence after beta feedback
- [ ] Reassess SMS permission policy before public release
- [ ] Reduce beta-facing analyzer debt
- [ ] Polish release settings explanations

## Later milestones

- [ ] Shared family wallet
- [ ] Invite and join flow
- [ ] Shared budgets
- [ ] Shared dashboard per wallet
- [ ] Wallet switching polish

- [ ] Split expenses
- [ ] Settle balances between members
- [ ] Track who paid and who owes
- [ ] Approval workflow for large purchases

- [x] Children allowance tracking
- [ ] Family goals
- [x] Bill reminders
- [x] Shared notifications

- [ ] Merchant detection improvements
- [ ] SMS classification quality tuning
- [ ] Category suggestions
- [ ] Spending insights
- [ ] Anomaly detection
- [x] Forecast trends
- [x] Beta feedback and SMS quality tracking

- [ ] Business wallets
- [ ] Team roles
- [x] Multi-device sync scaffold
- [ ] Optional cloud backend for collaboration

## Release hardening engagement (completed 2026-11)

- [x] P0-1 Android signing and `com.vittix.wallet` identity
- [x] P0-2 database encryption fails closed + recovery screen
- [x] P0-3 SQLCipher snapshot verification + atomic restore
- [x] P0-4 wallet-scoped sync tombstones (schema v17)
- [x] P0-5 https-only sync, secure token, optional payload encryption
- [x] P1-6 defensive REAL→INTEGER money migration (schema v18)
- [x] P1-7 generic conflict merge + clock-skew guard (schema v19)
- [x] P1-8 specific error handling + no-op-in-release `AppLogger`
- [x] P1-9 monotonic PIN lockout clock + PBKDF2 210k in an isolate
- [x] P2-10 duplicate/shim removal (analyzer errors to 0)
- [x] P2-11 database DAO/migration split + sync service split
- [x] P2-12 Riverpod-only DI (`get_it` removed)
- [x] P2-13 strict analyzer/lints, `.isolated` tests resolved, real README,
  first-frame + DB-ready startup
- [x] P2-14 optional SMS build + exact-alarm fallback
- [x] P2-15 Dart package identity `vittix_wallet`
- [x] P2-16 unused dependency removal
- [x] P2-17 CI baseline workflow, report-only until the suite is known green
- [x] P2-18 reassign-or-block on category and account delete
- [x] `flutter analyze` 0 issues; `flutter test` 444 passing — baseline recorded
  before P2-15 to P2-18. Those four changes were made without a Flutter
  toolchain available, so re-verification is still pending.

## Deep-audit remediation pass (2026-12-21)

Code-audit remediation on Flutter 3.50.3 / Dart 3.14.3 (CI still pins 3.47.9):
779 tests pass, formatter clean, analyzer reports 0 errors/warnings and only
`material_ui` deprecation infos from the newer local SDK. Foreign keys are now
enforced (`PRAGMA foreign_keys = ON` in `beforeOpen`), with the account-delete
audit reordered to survive the account→membership cascade.

- [x] Restore the accidentally deleted `test/` tree and track the untracked
      Kotlin capture files (a fresh clone of the previous HEAD could not build)
- [x] SMS ingestion: OTP/promotional/future-tense messages can no longer become
      transactions; e-mandate templates get a future first due date (no
      fabricated catch-up expenses); duplicate skips record their hash
- [x] Wallet RBAC: granting the owner role is owner-only; role changes preserve
      `wallet_members.userId`; sync skips remote payloads that would remove the
      last active owner
- [x] In-app restore closes the live database before the file swap; verify
      backup writes plaintext candidates only to app-private temp storage
- [x] Startup failure screen now offers the database recovery screen
- [x] Transaction repository rejects accounts that belong to another wallet
      (previously a known limitation recorded in the SMS isolation tests)
- [x] Foreign keys enforced on the live connection; tests and account-delete
      audit order adjusted to the cascade semantics
- [x] Sync: remote updates preserve transfer/payment-method/refund/archive
      columns; tombstones retained 30 days instead of being deleted after the
      first push; per-row merge errors are logged instead of aborting the sync;
      simulated sync defaults to off
- [x] Dashboard: whole-table Dart folds replaced by wallet-scoped SQL
      aggregates that recompute on transaction changes; `cashflowProjection`
      stub implemented; goal schedules joined to wallet goals; transaction list
      reuses one drift stream per month
- [x] Transfers classified by `transferGroupId` with a legacy note-prefix
      fallback in dashboard, list and reports
- [x] Rebuild sync identity on wallet/member uuids: schema v24 adds
      `wallet_members.uuid` (backfilled in the migration), the payload carries
      `walletUuid`, and wallet/member upserts match by uuid — the sender's
      device-local row ids are never used to create rows. Member inserts from
      other devices are skipped (their account binding is device-local);
      role/activity changes propagate through the uuid update path.
- [x] Nextcloud push: the per-wallet state file
      (`vittix_sync_<walletUuid>.json`) is downloaded, merged with the shared
      server-side rules (`mergeIntoServerState`), and uploaded before the
      response is applied locally; an encrypted payload reuses the backup
      AES-GCM container. Verified with `MockClient` round-trip tests.
- [x] Remove the dead `lib/api/web_dashboard_ui.dart` (892 lines, no
      importers) and the 43 one-line re-export shims; 200+ import sites now
      point at the real feature modules.
- [x] Payload compaction (schema v25): the synced tables without an
      `updatedAt` watermark (members, invitations, activities, notifications,
      goal contributions, allowance payments, expense splits, settlements)
      gained one, with a backfilling migration; `_buildSyncPayload` applies a
      per-table cutoff filter and every update path advances the watermark, so
      only changed rows are pushed. Covered by
      `schema_v25_migration_test.dart` and `sync_payload_compaction_test.dart`.
- [ ] Device testing of the Nextcloud round trip against a real WebDAV
      server.
- [ ] Migrate UI imports to `package:material_ui/material_ui.dart` once the
      minimum SDK is raised past the `material.dart` deprecation
