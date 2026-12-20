# Release Backlog - consolidated

Status of every item below was checked against the code in this repo (not from
memory). "Verified" = the claim was confirmed by reading the actual source.

Effort: **S** ≈ hours, **M** ≈ 1-3 days, **L** ≈ 1-2 weeks+.

---

## Part A - Must-have before a public release

| # | Item | Verified state in code | Effort | Depends on |
|---|------|------------------------|--------|------------|
| A1 | **Backup & restore** | ✅ **Done.** VACUUM INTO snapshots; optional AES-256-GCM container (PBKDF2-HMAC-SHA256, passphrase in secure storage); automatic backup at app start with interval, folder choice and 5-file retention; restore is atomic (validate → stage → `.bak` → rename → probe/rollback) and validation is key-aware for SQLCipher snapshots. **Open:** snapshots are encrypted with the device keystore key, so portable restore after keystore loss needs a plaintext-snapshot-within-passphrase-container decision. | M | - |
| A2 | **Real transfers** | ✅ **Core done.** Transactions carry a nullable `transferGroupId` (schema v12); both legs are written in a single DB transaction with a shared group id (`addTransfer`), and transfers are excluded from monthly income/expense totals. Remaining: edit/delete both legs together from the list UI. | M | - |
| A3 | **Data-at-rest encryption** | ✅ **Done.** Database encrypted with SQLCipher: random 256-bit key generated once and held in the platform keystore (option (a) - PIN is a UI gate, so a PIN reset cannot lose data). Existing plaintext databases are re-encrypted in place on first launch, keeping a `.premigration.bak`; the open path now **fails closed** — an encrypted database whose key is unavailable throws `DatabaseKeyUnavailableException` and shows a recovery screen instead of opening unencrypted, while plaintext is only used when key creation itself failed (with a persistent warning banner). PIN hardening: PBKDF2-HMAC-SHA256, per-PIN salt, iteration count in the hash, legacy v1 still verifies and upgrades, progressive lockout after 5 free attempts. Verified on device: the DB header is no longer SQLite magic and the app runs. **Maintenance risk:** `sqlcipher_flutter_libs` is pinned to 0.6.0 (0.7.0 is an EOL no-op stub) and needs a Gradle `compileSdk` subproject override; the forward path is `sqlite3` v3, currently blocked by `mediapipe_genai` pinning `native_toolchain_c ^0.3.3`. | L | - |
| A4 | **Safe deletion flows** | **Part 1 done.** Data layer can now reassign before deleting: `reassignTransactionsForCategory` / `reassignTransactionsForAccount` (wallet-scoped) move history instead of orphaning it (the lists inner-join categories, so orphans vanish from the UI while still counting in balances) or erasing it (`categoryId` cascades if FKs are enabled). Remaining: the "reassign to..." UI on category/account delete, keep-or-remove prompt for recurring rules, and the `PRAGMA foreign_keys` enablement (only safe once deletion always reassigns). | M | - |
| A5 | **Release infrastructure** | ✅ `INTERNET` + `allowBackup="false"` added to the main manifest. ✅ Package renamed to `com.vittix.wallet`, debug-keystore signing removed (keystore read from gitignored `android/key.properties`, release fails fast if absent), release minify/shrink enabled. Still open: no `dataExtractionRules`, no privacy screen, no Play SMS declaration. | S-M | - |
| A6 | **Integer money + rounding policy** | ✅ **Done.** 17 money columns now store integer minor units (paise) via `integer().map(const MoneyConverter())` while Dart keeps using double major units, so no call sites changed. The two rate columns (`loans.interestRate`, `expense_split_members.percentage`) deliberately stay REAL. Monthly aggregation now runs as SQL SUM over exact integers and converts once at the boundary (`getMonthlySummaryTotals`, `getMonthlyExpensesForLastNMonths`) instead of accumulating floats. `allocateMinorUnits` / `allocateMinorUnitsByWeight` give splits a largest-remainder policy so they conserve value exactly. Schema v13. ✅ **P1-6:** schema v18 now includes a defensive `convertLegacyMoneyColumns` migration that rewrites any legacy REAL/DOUBLE money columns to INTEGER minor units with half-away-from-zero rounding (idempotent, tested). The Dart API deliberately keeps `double` at the boundary for backwards-compatible CSV/SMS/LLM/report code. | L | - |
| A7 | **User identity for collaboration** | **Steps 1-2 (partial).** Step 1: `Users` table + `UserDao` + `userDaoProvider`; users are global, not wallet-scoped. Step 2 (bridge, additive): nullable `userId` FK on `WalletMembers` pointing at `Users`, so membership rows can carry a real identity while the old path keeps working. Schema v15. **Step 3 NOT started:** migrating the 243 `actorAccountId` call sites across RBAC, the audit trail (`wallet_activities.actorAccountId`), invitations, splits, goals, allowances, bills and sync to `userId`, then dropping `accountId`. This must be done feature by feature with the RBAC suite green at each step - not as one commit. | L | in progress |
| A8 | **Sync that works, or hide it** | **Partially fixed (P0-4).** Deletion tombstones work again (schema v17, wallet-scoped triggers, push/pull with wallet isolation and no resurrection); post-sync cleanup no longer wipes other wallets' logs; `cloud_sync_test` is enabled. ✅ P0-5: https-only transport (http only for localhost/10.x/192.168.x in debug), sync token moved to flutter_secure_storage with one-time migration, optional AES-GCM payload encryption via the BackupService container, credentials/payloads removed from logs. Still open: Nextcloud mode only GETs, wallets matched by local autoincrement ints. The Settings section remains gated behind `kCloudSyncEnabled` (default `false`). | S (hide) / L (fix) | A1, A7 |

## Part B - Feature completion

| # | Item | Verified state in code | Effort | Depends on |
|---|------|------------------------|--------|------------|
| B1 | **Tags & attachments that work** | Both DAOs are **no-op stubs**: `TransactionTagDao.setTagsForTransaction` → `async {}`, `AttachmentDao.insertAttachment` → `async {}`. Receipt scanner OCRs but never saves the image. | M | - |
| B2 | **Excel + PDF export; CSV formula injection** | Only CSV exists. `csv_exporter.dart` `escapeCsv` quotes only on `" , \n \r` → a note starting with `=`, `+`, `-` or `@` is executed by Excel/LibreOffice. `syncfusion_flutter_pdf` is already a dependency (currently only for import parsing). | S (fix) / M (PDF+Excel) | - |
| B3 | **Credit card management** | `Account` entity has only `id, name, type, icon, color, openingBalance, isDefault, currencyCode` - no statement date, due date, credit limit, utilization or minimum due. | M | - |
| B4 | **Edit history, undo, trash** | No user-facing undo/trash. (`deletedAt` exists only in the sync `deleted_records` table.) | M | - |
| B5 | **Duplicate detection at entry** | ✅ **Done for all paths.** Shared `looksLikeDuplicate()` (`lib/core/utils/duplicate_detector.dart`) now backs manual entry and both importers; SMS/PDF skip known duplicates and report the count. | S-M | - |
| B6 | **Home-screen widget + quick-add** | `home_widget` not in `pubspec.yaml`; no quick-add tile. | M | - |
| B7 | **Search & filters: saved filters, amount/tag filters, bulk edit** | Search box, type/category/account/date/amount filters exist in `transaction_list_screen.dart`. No saved filters, no tag filter, no bulk edit/delete. | M | B1 (tag filter) |
| B8 | **Ledger sharing without an account** | Read-only share (link or PDF) not implemented. | M | B2 (PDF) |
| B9 | **Automated tests for money paths** | Started: month-boundary + CSV-amount tests added. Still uncovered: timezones, transfers, recurring drift, rounding. | M | A6 |
| B10 | **Crash reporting + diagnostics export** | No crash reporting dependency (no Sentry/Crashlytics). No redacting diagnostics export. | S-M | - |
| B11 | **Data migration safety** | No automatic pre-upgrade backup in the migration path. | S-M | A1 |
| B12 | **SMS parsing beyond SBI/HDFC/ICICI** | Only `sbi_bank_parser`, `hdfc_bank_parser`, `icici_bank_parser`. No per-sender confidence. `merchant_mappings` table exists as a start for merchant memory. | M | - |

---

## Recommended sequencing

**Wave 0 - foundations (do first)**
1. **A6 integer money + rounding policy** - every amount feature (splits, interest, budgets, reports) depends on it. Cheapest to do before those land.
2. **B9 tests for money paths** - lock in current behaviour before/while migrating.
3. **B11 migration safety** - auto-backup before any schema change.

**Wave 1 - release blockers**
4. **A5 release infra** (finish: package name, keystore, dataExtractionRules, privacy screen)
5. **A1 backup/restore** (replaces sync for v1)
6. **A8 hide sync** (small; the "Simulate Cloud Sync" dev toggle is load-bearing for testing - decide)
7. **A4 safe deletion** (reassign-or-block + FK enablement)

**Wave 2 - correctness & core UX**
8. **A2 real transfers**
9. **B2 CSV formula-injection fix** (quick win) → then PDF/Excel export
10. **B4 undo/trash**, **B5 duplicate detection everywhere**
11. **B1 tags & attachments** (incl. persisting the scanned receipt image)

**Wave 3 - differentiators**
12. **A3 encryption**, **A7 users/profiles**
13. **B3 credit cards**, **B7 saved filters/bulk ops**, **B8 sharing**, **B6 widget/quick-add**, **B12 SMS parsers**, **B10 crash reporting**

---

## Quick wins available immediately
- **B2 CSV formula-injection fix** - ✅ done.
- **A8 hide sync** - ✅ done (flag-gated).
- **B5 duplicate-detection parity** - ✅ done (shared detector).

## Already done this session
- Month-range off-by-one (half-open `[firstDay, nextMonthStart)`) across summary/list/dashboard - with tests.
- CSV amount parsing (Indian/Western/European grouping, comma decimals, currency prefixes) - with tests.
- CSV export formula-injection neutralisation (`escapeCsvField`) - with tests.
- Duplicate detection shared across manual/SMS/PDF entry (`looksLikeDuplicate`) - with tests.
- Cloud Sync UI hidden behind a feature flag (A8).
- `INTERNET` + `allowBackup="false"` in the main Android manifest.
- Working backup + validated restore (core/services/backup_service.dart, A1) - with tests.
- Encrypted + automatic backups and restart-free restore (A1) - with 11 tests.
- Real transfers: atomic pair + report exclusion (A2) - with 3 tests.
- PIN hardening: PBKDF2 hashing, legacy upgrade, attempt lockout (A3 part 1) - with 10 tests.
- PIN-hardening + prepared DB-encryption helpers (A3 part 1) - with 18 tests.
- Users table + UserDao (A7 step 1) - with 7 tests.
- A7 bridge column: WalletMembers.userId (additive, no call sites migrated yet).
- Full suite 375 pass / 1 pre-existing failure.

---

## Technical debt register — M1.4A independent owner review (all DEFERRED)

Recorded 2026-11-12. Origin: **M1.4A Independent Owner Review** (read-only,
verdict PASS, no Critical/High/Medium findings; eight Low-severity deferred
observations below). Related milestone status: `docs/architecture/M1_MILESTONE_STATUS.md`.
Do not mark these resolved; do not implement them as part of another task.

### TD-M1-4A-01 — Verify screen RandomAccessFile cleanup
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** `lib/features/backup_recovery/presentation/verify_backup_screen.dart:56`
- **Observation:** `file.openSync().readSync(10)` leaves the `RandomAccessFile` handle open (never closed).
- **Future action:** close the handle reliably (`try/finally`) or use an asynchronous header read; consider the same 16-byte async approach as `RestoreBackupScreen`; test cleanup behavior, especially on Windows.

### TD-M1-4A-02 — Share failure artifact discoverability
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** `lib/features/backup_recovery/presentation/create_backup_screen.dart:100–103`
- **Observation:** if sharing fails after backup publication, the user is told creation succeeded but is not told where the encrypted artifact is located.
- **Future action:** provide a safe, understandable recovery path; surface the published artifact location or an alternative export action; never expose passwords, keys or sensitive filesystem information.

### TD-M1-4A-03 — Restore format detection exception coverage
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** `lib/features/backup_recovery/presentation/restore_backup_screen.dart:122–126`
- **Observation:** `_detectFormat` catches `FileSystemException` and `FormatException` only; other error types may escape.
- **Future action:** review the complete exception boundary; unexpected picker/stream errors should produce safe user-facing feedback; avoid swallowing programming errors without diagnostic evidence.

### TD-M1-4A-04 — Typed recovery-required condition
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** `lib/features/backup_recovery/presentation/restore_backup_screen.dart:417`
- **Observation:** the "Return to app" button is gated by the brittle string match `contains('cannot be proved')`.
- **Future action:** replace string-based control flow with a typed result or explicit recovery-required flag; preserve existing user-facing behavior.

### TD-M1-4A-05 — Verify dialog duplicate picker invocation
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** `lib/features/backup_recovery/presentation/verify_backup_screen.dart`
- **Observation:** while the password dialog is open, the underlying file-picker button remains enabled; another dialog may be stacked.
- **Future action:** evaluate disabling the picker while a password dialog is open; add a regression test for repeated taps; preserve the existing active-verification guard.

### TD-M1-4A-06 — Restore progress-stage integration
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** restore UI and controller integration.
- **Observation:** the restore screen uses only `preparing` and `cleaningUp` stages; coordinator stage callbacks are not wired into the screen, leaving several enum messages unused.
- **Future action:** either connect real coordinator stage callbacks to the UI or remove the unused stage messages; never fabricate percentages or claim unmeasurable progress.

### TD-M1-4A-07 — Test temporary-directory cleanup
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** `test/features/backup_recovery/`
- **Observation:** some new test files create temp directories via `Directory.systemTemp.createTemp` in `setUpAll` without deleting them.
- **Future action:** add reliable teardown cleanup that also runs on test failure; do not introduce flaky shared-directory behavior.

### TD-M1-4A-08 — Password controller clearing after failure
- **Severity:** Low. **Status:** DEFERRED.
- **Location:** Create and Restore Backup screens.
- **Observation:** passwords remain in `TextEditingController` instances after failed operations until screen disposal.
- **Future action:** review whether password fields should be cleared after authentication/operation failure; preserve the VITTIXENC2 identity-normalization contract; avoid clearing input in ways that make legitimate retry confusing.
