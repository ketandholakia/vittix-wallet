# M1 — Portable Backup & Recovery: Milestone Status

**Scope:** M1.0 (specification) through M1.4A (widget tests & test-stability closure).
**Recorded:** 2026-11-12. Baseline HEAD at closure: `e26eb7e`.
**Authoritative format contract:** `PORTABLE_BACKUP_SECURITY_CONTRACT.md` (same directory).

This document records milestone status only. It distinguishes three evidence
classes that must never be conflated:

1. **Implementation validation** — desktop/widget test suites and static
   analysis on the development machine.
2. **Independent source review** — a read-only review of the actual diff and
   source, performed separately from implementation.
3. **Physical Android validation** — real-device verification (Argon2id
   benchmark, real SQLCipher conversion, cross-device restore). **Not yet
   performed for M1.** Desktop/widget tests are not physical-device evidence.

---

## Phase status

| Phase | Scope | Status | Evidence |
|---|---|---|---|
| M1.0 | VITTIXENC2 format & security contract | DONE | `PORTABLE_BACKUP_SECURITY_CONTRACT.md` (specification, owner-reviewed) |
| M1.1 | Container codec, backup pipeline hardening, portable snapshots | DONE | `test/backup_container_test.dart`, `test/backup_restore_test.dart` |
| M1.2 | RestoreCoordinator as the single authoritative restore path; VITTIXENC1 compatibility | DONE | `test/restore_coordinator_test.dart`, `test/restore_validator_test.dart` |
| M1.3 | Startup recovery sharing the same coordinator; concurrency guard | DONE | `test/restore_coordinator_test.dart`, `test/database_encryption_test.dart` |
| M1.4 | Backup & Recovery UI (four screens, controller, providers) | DONE — implementation validated | `lib/features/backup_recovery/` + tests below |
| M1.4A | Widget tests & test-stability closure | DONE — **PASS** (closed 2026-11-12) | See §Closure below |

## M1.4A closure (2026-11-12)

- **Implementation validation:**
  - 86 new tests in `test/features/backup_recovery/` (4 screens + controller/provider lifecycle + shared test fakes).
  - Full suite: **608/608 passing**, default concurrency (4 m 20 s) **and** `--concurrency=1` (7 m 37 s). Zero skipped.
  - `flutter analyze --no-fatal-infos`: zero issues. `dart format --set-exit-if-changed`: zero changes.
  - No production cryptographic changes (PBKDF2 600 k / Argon2id p=2, m=65536 KiB, t=3, 32 B / AES-256-GCM / identity password normalization unchanged); no dependency, schema, CI or branch-protection changes.
  - Investigation note: the historically reported "parallel crypto-test timeouts" did not reproduce as suite-level contention. Full parallel and serialized runs are green. Dart VM out-of-memory crashes at test-file loading were observed only when host free RAM fell below ~1 GB — a host-resource condition, not a test race (`dart_test.yaml` deliberately not introduced).
- **Independent source review (read-only, separate session):** verdict **PASS**. No Critical, High or Medium findings. Eight Low-severity deferred observations recorded in the technical backlog (`docs/release-backlog.md`, IDs `TD-M1-4A-01` … `TD-M1-4A-08`), all status DEFERRED.
- Seven minimal production UI fixes made during M1.4A (all within the approved testability/defect boundary): transparent `Material` wrapper for `_SectionCard`; share-failure no longer misreported as backup failure; restore/verify file-picker failure handling; restore header read widened to 16 bytes (plaintext detection was unreachable); `StatefulBuilder` for password-dialog visibility toggles (both dialogs); `_verifying` duplicate-verification guard in the verify screen.

**M1.4: CLOSED.**

## Open work

- **M1.5** — contract-level test requirements (`PORTABLE_BACKUP_SECURITY_CONTRACT.md` §13) where not already covered by the suites above.
- **M1.6** — physical Android verification: Argon2id device benchmark (target ≈ ≤5 s, ≤128 MiB), real SQLCipher conversion, cross-device restore, negative/recovery scenarios, storage behavior. **PENDING — not satisfied by any desktop or widget test.** Argon2id parameters remain provisional until M1.6.

## Deferred technical observations

See `docs/release-backlog.md` → “Technical debt register — M1.4A independent owner review”. Items TD-M1-4A-01 … TD-M1-4A-08, all **DEFERRED**; do not treat as resolved.
