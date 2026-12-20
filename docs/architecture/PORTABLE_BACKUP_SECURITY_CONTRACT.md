# Vittix Wallet — Portable Backup Format & Security Contract

**Milestone:** M1 — Portable Backup & Recovery · **Phase:** M1.0 (specification)
**Status:** Draft for owner review
**Applies to:** all backup artifacts produced by Vittix Wallet from the M1 release onward

Normative language: **MUST**, **MUST NOT**, **SHOULD**, **SHOULD NOT**, **MAY** are
used per RFC 2119. A "security requirement" is any sentence containing MUST or
MUST NOT; SHOULD/SHOULD NOT items are recommendations that may be waived by the
owner; MAY items are implementation choices.

---

## 1. Executive summary

Vittix Wallet's current backups (format `VITTIXENC1`) wrap a SQLCipher-encrypted
database snapshot in a passphrase-encrypted container. Because the inner
snapshot is encrypted with the **originating device's keystore key**, v1
backups cannot be restored on a fresh installation or another device. This
contract defines **`VITTIXENC2`**: a versioned, manifest-bearing container whose
default payload is a **plaintext SQLite snapshot** protected solely by the
backup passphrase (AES-256-GCM), making backups portable across devices and
installations, with an explicitly-labelled **device-bound** payload mode retained
for automatic backups. VITTIXENC1 restoration remains as a read-only
compatibility path.

## 2. Approved owner decisions (authoritative)

| ID | Decision | Contract representation |
|---|---|---|
| J1 | Portable passphrase-protected container is the default; payload is a plaintext SQLite snapshot; device-bound SQLCipher snapshots remain an optional mode | §6 (payload modes), §10 (UX labelling) |
| J2 | Argon2id preferred; PBKDF2-HMAC-SHA256 fallback if no suitable maintained Argon2id; AES-256-GCM retained; no hand-rolled crypto | §7 (KDF contract) |
| J3 | `VITTIXENC2` with versioned manifest; v1 restoration preserved read-only | §5, §8 |
| J4 | Device-bound auto-backups optional; portable preferred; manual-export vs auto-backup distinction explicit; no silent behavior change in this phase | §10.3 |
| J5 | App-start-only auto-backup scheduling retained for M1; no WorkManager; future scheduling recorded separately | §10.4, §17 |
| J6 | Reject hard financial-integrity violations; warn on soft inconsistencies; rules grounded in the actual schema | §9.3 |

## 3. Current implementation baseline (verified against source at `e26eb7e`)

- `lib/core/services/backup_service.dart` — `VACUUM INTO` snapshots; `VITTIXENC1`
  container: ASCII magic `VITTIXENC1` (10 bytes), version byte `0x01`, uint32-BE
  PBKDF2 iteration count, 16-byte salt, 12-byte nonce, 16-byte GCM tag, then
  ciphertext; PBKDF2-HMAC-SHA256 @ 50,000 iterations, 32-byte key;
  AES-256-GCM. Validate = header + container unwrap + SQLCipher open with the
  *live device* key + `PRAGMA integrity_check` + `user_version` newer-reject.
  Restore = decrypt → validate → stage beside live file → re-validate → close →
  `.bak` swap → sidecar cleanup → reopen-proof with rollback.
- `lib/core/services/database_recovery_service.dart` — startup recovery restore
  without a live database (validate ×2 → `.bak` → atomic swap; no reopen-proof).
- `lib/core/database/database_encryption.dart` — random 256-bit SQLCipher key in
  the platform keystore; fail-closed open plan; in-place `sqlcipher_export`
  encryption with `.premigration.bak`.
- `lib/core/database/app_database.dart` — schema version 19 (`kCurrentSchemaVersion`),
  `db.sqlite` in the application documents directory; per-version migration
  chain (v2–v12, v17, v18, v19); **`PRAGMA foreign_keys` is not enabled** by the
  application (enforced references exist in DDL only).
- Dependencies (verified in `pubspec.lock`): `cryptography 2.9.0` (direct main),
  `sqlite3`, `sqlcipher_flutter_libs`, `flutter_secure_storage`, `share_plus`,
  `file_picker`.
- `cryptography 2.9.0` provides `Argon2id` (RFC 9106) since 2.7.0 — pure Dart
  with isolate parallelism; parameters: `parallelism`, `memory` (count of 1 KiB
  blocks), `iterations` (passes), `hashLength`; and `Pbkdf2`
  (`macAlgorithm: Hmac.sha256(), iterations, bits`). The general `Cipher`
  interface in 2.9.0 does **not** expose associated-data (AAD); this contract
  therefore authenticates the manifest by encrypting it (see §5.4).

## 4. Definitions and version taxonomy

Four independent version numbers appear in this contract. They MUST NOT be conflated:

1. **Container version** — byte-level format of the encrypted wrapper
   (`VITTIXENC1` = 1, `VITTIXENC2` = 2). Governs parsing.
2. **Manifest version** (`manifest_version`) — schema of the JSON manifest
   inside the container. Governs field interpretation. Starts at `1`.
3. **Database schema version** (`PRAGMA user_version` of the payload; current
   build value `kCurrentSchemaVersion = 19`). Governs migration need.
4. **Application version** (`application_version`, e.g. `1.0.0+1`) —
   informational provenance only; never used for acceptance decisions.

## 5. VITTIXENC2 binary format specification

### 5.1 Container layout

All multi-byte integers are **unsigned, little-endian (LE)**. Offsets are from
the start of the file.

| Offset | Size | Field | Constraint |
|---|---|---|---|
| 0 | 10 | Magic: ASCII `VITTIXENC2` | exact match required |
| 10 | 1 | `container_version` | MUST be `0x02` for this spec |
| 11 | 1 | `kdf_id` | `0x01` = Argon2id, `0x02` = PBKDF2-HMAC-SHA256; other values MUST be rejected |
| 12 | 4 | `kdf_params_len` `P` | `4 ≤ P ≤ 64`; larger values MUST be rejected before allocation. The parameter block length must be validated against the exact expected length for the selected KDF (argon2id: 16, pbkdf2-hmac-sha256: 4). The general range is not a substitute for KDF-specific length validation. *(Erratum, M1.2 closure: the original text specified `8 ≤ P ≤ 64`, which contradicted the 4-byte PBKDF2 block defined in §5.2.)* |
| 16 | P | KDF parameter block (§5.2) | layout fixed per `kdf_id` |
| 16+P | 16 | `kdf_salt` | uniformly random |
| 32+P | 12 | `aes_gcm_nonce` | uniformly random, never reused |
| 44+P | 4 | `ciphertext_len` `C` | `C ≥ 16`; `C ≤ 4,294,967,295` and additionally `48 + P + C + 16` MUST equal the file length exactly; readers MUST verify this before allocating |
| 48+P | C | AES-256-GCM ciphertext (plaintext = length-prefixed manifest ∥ payload, §5.4) | |
| 48+P+C | 16 | AES-256-GCM authentication tag | last 16 bytes of file |

Authentication boundary: the GCM tag authenticates **the ciphertext only**.
KDF parameters, salt and nonce are *not* GCM-authenticated; tampering with them
changes the derived key and therefore causes authentication failure on decrypt
(denial of service), but can never cause a wrong payload to authenticate. The
manifest is authenticated because it lives inside the ciphertext (§5.4).

### 5.2 KDF parameter blocks

**`kdf_id = 0x01` (Argon2id), `P = 16`:**

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | `parallelism` (lanes, `p`) — MUST be `1 ≤ p ≤ 16` |
| 4 | 4 | `memory_kib` (1 KiB blocks, `m`) — MUST be `8·p ≤ m ≤ 1,048,576` (1 GiB cap) |
| 8 | 4 | `iterations` (passes, `t`) — MUST be `1 ≤ t ≤ 16` |
| 12 | 4 | `derived_key_len` — MUST be `32` |

**`kdf_id = 0x02` (PBKDF2-HMAC-SHA256), `P = 4`:**

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | `iterations` — MUST be `≥ 600,000` for new writes; readers MUST accept any value ≥ 1 (old writers) but SHOULD warn below 100,000 |

Out-of-range parameters MUST be rejected before any memory allocation. Readers
MUST reject unknown `kdf_id` values with a distinct, user-presentable error
("backup uses an unsupported key derivation").

### 5.3 Cryptographic construction

- KDF input: password (§7.3) as the secret, `kdf_salt` as the salt/nonce
  parameter; output 32 bytes → AES-256-GCM key.
- Encryption: AES-256-GCM, 12-byte nonce, 128-bit tag, from
  `package:cryptography 2.9.0` (`AesGcm.with256bits()`), the same primitive
  already used by v1. No hand-rolled primitives.
- Password verification is implicit: a wrong password derives a different key,
  and GCM tag verification fails
  (`SecretBoxAuthenticationError` → presented as "wrong password or corrupted
  backup"). There is no separate password-check field.

### 5.4 Decrypted plaintext structure

The GCM plaintext is:

| Offset | Size | Field |
|---|---|---|
| 0 | 4 | `manifest_len` `M` (u32 LE) — MUST be `2 ≤ M ≤ 65,536`; readers MUST reject larger values before allocating |
| 4 | M | Manifest (UTF-8 JSON, §6) |
| 4+M | … | Payload bytes (SQLite snapshot; size = `C − 4 − M`, MUST equal `payload_size` in the manifest) |

Because the manifest is inside the authenticated plaintext, any manipulation of
manifest content is detected. Any plaintext manifest read from the container
before full decryption MUST NOT be trusted for security decisions; the UI MAY
display it only after the container has been decrypted and tag-verified.

### 5.5 Parsing rules (normative)

1. Files smaller than `48 + P + 16` bytes for the parsed `kdf_id` are truncated → reject.
2. Magic mismatch → "not a Vittix backup".
3. Unknown `container_version` → "backup uses an unsupported format version" (forward rejection; never best-effort parse).
4. All length fields MUST be validated against the actual file length before any allocation bounded by them.
5. Tag verification MUST occur before any payload byte is written to non-volatile storage.
6. Trailing bytes after the tag MUST be rejected.
7. Zero-length payloads are invalid (`payload_size` ≥ 32; a SQLite file has a header).

## 6. Manifest schema

JSON (UTF-8, no BOM), object with the following fields. Unknown fields MUST be
ignored by readers (forward compatibility). Missing required fields MUST cause
rejection. Duplicate JSON keys MUST cause rejection (strict parse).

| Field | Type | Req | Constraint |
|---|---|---|---|
| `format` | string | yes | MUST be `"vittix-backup"` |
| `manifest_version` | int | yes | `1` for this spec |
| `created_at_utc` | string | yes | RFC 3339 UTC, e.g. `2026-11-11T09:41:00Z`; readers SHOULD NOT enforce monotonicity |
| `application_version` | string | yes | provenance only; ≤ 32 chars; e.g. `1.0.0+1` |
| `database_schema_version` | int | yes | `PRAGMA user_version` of the payload; `≥ 1` |
| `payload_type` | string | yes | `"sqlite"` (portable) or `"sqlite_sqlcipher"` (device-bound); other values rejected |
| `payload_size` | int | yes | bytes; MUST equal actual decrypted payload length |
| `payload_sha256` | string | yes | 64 lowercase hex of the payload bytes |
| `kdf` | string | yes | `"argon2id"` or `"pbkdf2-hmac-sha256"`; MUST match `kdf_id` in the header — mismatch = reject |
| `kdf_parameters` | object | yes | mirror of the header parameter block (e.g. `{"parallelism":2,"memory_kib":65536,"iterations":3,"hash_len":32}` or `{"iterations":600000}`); MUST match header values — mismatch = reject |
| `encryption_algorithm` | string | yes | `"aes-256-gcm"` |
| `encryption_parameters` | object | yes | `{"nonce_len":12,"tag_len":16}` |
| `origin_device_bound` | bool | no | informational; MUST be `false` when `payload_type` is `"sqlite"` |
| `source_schema_versions` | array[int] | no | reserved for future multi-schema payloads; readers ignore |

**Version semantics:** `container_version` gates parsing; `manifest_version`
gates field interpretation (unknown manifest fields ignored; a *higher*
`manifest_version` MUST be rejected with "backup was created by a newer version
of this application"); `database_schema_version > kCurrentSchemaVersion` MUST
reject before restoration; `database_schema_version < kCurrentSchemaVersion`
MAY be accepted and migrated after full validation (§9.2). `application_version`
MUST NOT be used to accept or reject anything.

## 7. KDF and encryption contract (J2)

### 7.1 Selection and version identification

- **Primary: Argon2id** (RFC 9106) via `package:cryptography 2.9.0`
  (`Argon2id` / `DartArgon2id`, present since 2.7.0). Implementation is pure
  Dart with isolate parallelism; maintained by the package author (Gohilla);
  suitable for security-sensitive use as a well-known primitive implementation,
  noting it is not a native/SIMD build.
- **Fallback: PBKDF2-HMAC-SHA256** (already proven in v1) when Argon2id
  proves unsuitable on target hardware (see §7.4).
- The chosen KDF is recorded per-file (`kdf_id` + parameter block + manifest
  mirror), so parameter changes never require a format change. Adding a future
  KDF = new `kdf_id` value + parameter block + reader support.

### 7.2 Salt, nonce, tag

- `kdf_salt`: 16 bytes from a cryptographically secure RNG (`Random.secure()` /
  package RNG), fresh per backup. MUST NOT be reused with the same password
  across containers.
- Nonce: 12 bytes, fresh per encryption (GCM nonce-reuse with the same key is
  catastrophic; with per-file random keys and random nonces the reuse risk is
  negligible and matches the existing v1 construction).
- Tag: 128-bit, full-file verification before payload release.

### 7.3 Password handling

- Encoding: UTF-8 bytes of the password. **Normalization (ratified erratum,
  M1.2 closure): the approved VITTIXENC2 policy is the identity transform** —
  password bytes are used exactly as entered, with no Unicode normalization.
  Rationale: Dart provides no built-in NFC, no maintained normalization
  dependency was authorized, and introducing NFC into the same container
  version would silently break already-created V2 backups whose passwords
  change bytes under NFC (the policy cannot be recorded before decryption).
  The same transform MUST be applied on create and restore, which keeps
  round-trips and cross-device restores consistent for identical input.
  Consequence: visually equivalent but differently encoded passwords (e.g.
  precomposed vs decomposed accents) derive different keys. NFC normalization
  is recorded as a possible future VITTIXENC3 feature and MUST NOT be added
  to V2 without a new container version. (v1 used raw UTF-8 and MUST NOT
  change — see §8.)
- No trimming, no case folding, no other transformation of any kind.
- Password quality: the UI SHOULD require ≥ 12 characters and SHOULD surface a
  strength estimate; the format itself imposes no maximum (KDF input is
  length-unbounded; Argon2/PBKDF2 accept arbitrary lengths).
- The app MUST NOT store the backup password anywhere (no keystore entry for
  manual portable backups). Loss of the password = loss of the backup; this
  MUST be stated in the UI at creation time.

### 7.4 Provisional parameters and benchmark gate

Proposed **provisional** Argon2id defaults for new backups:

```
parallelism = 2
memory      = 65536  (64 MiB)
iterations  = 3
hashLength  = 32
```

Rationale: OWASP's Argon2id baseline for password storage is 19 MiB / t=2 /
p=1; a backup is unlocked rarely, tolerates a multi-second unlock, and the
pure-Dart implementation is substantially slower than native Argon2id, so
64 MiB / t=3 / p=2 targets a mid-single-digit-second unlock on mid-range
hardware while remaining memory-safe on 2 GiB devices. **These values are
provisional**: M1.2 implementation MUST benchmark unlock time on a low-end
Android device class and adjust `memory`/`iterations` to keep unlock ≤ ~5 s and
peak allocation ≤ 128 MiB, then re-freeze the values in this document. The
fallback PBKDF2 configuration is fixed at **600,000 iterations** (OWASP 2023+
guidance for PBKDF2-HMAC-SHA256 is 600k; the v1 50k value is retained for v1
reading only and MUST NOT be used for new writes).

## 8. VITTIXENC1 compatibility contract (J3)

- Detection: file begins with ASCII `VITTIXENC1`. Layout (verified in
  `backup_service.dart`): magic(10) ∥ version byte `0x01` ∥ uint32-BE iterations
  ∥ salt(16) ∥ nonce(12) ∥ tag(16) ∥ ciphertext; PBKDF2-HMAC-SHA256 @ stored
  iteration count (legacy files use 50,000), 32-byte key; AES-256-GCM;
  password = raw UTF-8 bytes, **no normalization**. Note: v1 encodes its
  iteration count big-endian; VITTIXENC2 deliberately uses little-endian for
  all integers (§5.1) — implementations MUST NOT share integer-encoding
  helpers between the two versions.
- Payload: SQLCipher snapshot encrypted with the originating device's keystore
  key. **v1 files are device-bound by construction** — they MUST NOT be
  advertised as portable, and the UI MUST NOT offer them as "portable backups".
- v1 handling rules: read-only; v1 files MUST continue to decrypt and validate
  through the existing path unchanged (same errors, same key requirements); new
  writes MUST use v2; existing v1 files MUST NOT be rewritten or migrated
  in place; v1 restoration MUST remain covered by the existing regression tests
  (`test/backup_restore_test.dart` encrypted-container group); v1 validation
  MUST NOT be weakened (schema-version guard, integrity check, device-key
  requirement all stay).

## 9. Integrity and financial validation contract (J6)

Three layers run in order; a failure at any layer aborts before the live
database is touched.

### 9.1 Layer 1 — Container integrity (VITTIXENC2)

1. Header/length/magic/version validation (§5.5) — bounded, pre-allocation.
2. KDF derivation + AES-256-GCM tag verification (authenticity + integrity of
   manifest ∥ payload). *Distinction:* the tag provides **authenticity**
   (proof the bytes were produced by a key holder — i.e., password correctness
   and untampered ciphertext); the manifest's `payload_sha256` provides an
   independent **checksum** for the payload as a redundant integrity check and
   a tooling-verifiable value. A checksum without a key cannot prove
   authenticity; a MAC without a separate checksum still suffices — the
   checksum exists for defence-in-depth and human/tool verification.
3. `payload_size` and `payload_sha256` verification against the decrypted bytes.

### 9.2 Layer 2 — Database integrity (candidate file, read-only)

Run against the decrypted payload **before** it replaces the live database:

1. Open proof: file opens as SQLite (with the device key when
   `payload_type = "sqlite_sqlcipher"`).
2. `PRAGMA integrity_check` MUST return `ok`.
3. `PRAGMA foreign_key_check` MUST return an empty result set — executed on a
   dedicated validation connection with `PRAGMA foreign_keys = ON` **for that
   connection only**. (The application keeps foreign keys disabled globally;
   this phase MUST NOT change that.) Because the application enforces
   referential integrity itself (reassign-or-block deletes, manual cascades),
   a normally used database is expected to be FK-clean; a violation therefore
   indicates genuine corruption or tampering, not a routine state.
4. `PRAGMA user_version` MUST be `≤ kCurrentSchemaVersion` (newer = reject) and
   `≥ 1`. Lower versions are accepted for migration-on-reopen.
5. Required-table/column presence per the schema expected for the file's
   `user_version` (drift schema verification against the version's expected
   shape; minimally, all tables of the current `@DriftDatabase` list must exist
   after migration).

### 9.3 Layer 3 — Financial integrity (verified against current schema)

Classified per J6. "Hard" = restore rejected; "warning" = restore proceeds,
result reported; "informational" = recorded only. All checks operate on the
candidate file after Layer 2.

| Check | Classification | Basis (actual schema/domain) |
|---|---|---|
| `transactions.account_id` resolves to `accounts.id` | **Hard** | `NOT NULL`, `REFERENCES accounts ON DELETE RESTRICT` (`transactions_table.dart:26`) |
| `transactions.category_id` resolves to `categories.id` | **Hard** | `NOT NULL`, `REFERENCES categories ON DELETE CASCADE` (`transactions_table.dart:22`) |
| `transactions.wallet_id` resolves to `wallets.id` | **Hard** | `NOT NULL` with default 1 (`transactions_table.dart:10`); wallet scoping is a P0 security invariant |
| `wallet_members.wallet_id` → `wallets.id`, `.account_id` → `accounts.id` | **Hard** | NOT NULL REFERENCES (`wallet_members_table.dart:10–13`) |
| Every wallet has ≥ 1 member with owner role | **Hard** | `LastOwnerException` domain invariant ("every wallet must have at least one owner", `app_database.dart:83`) |
| Money columns hold integers only (per `kMoneyColumns`) | **Hard** | v18 migration invariant — exact integer minor units (`app_database.dart:127`) |
| Active loan EMI fields present/positive where the loan is active | Warning | `loans` table + `calculateEmi` domain; complex domain state — soft-fail |
| `deleted_records` rows reference plausible `wallet_id` values (NULL only for wallet-independent tables per `kTombstonedTables`) | Warning | `kTombstonedTables` (`app_database.dart:146`) |
| Tombstone triggers exist on `kTombstonedTables` | Warning | Reinstalled by migrations on reopen (`_ensureDeletionTriggers`); absence pre-migration is expected for older payloads |
| `wallet_members.user_id` NULL (legacy members) | Informational | Explicitly tolerated legacy shape (`wallet_members_table.dart:17–22`) |
| Soft-deleted (`deleted_records`) rows whose UUID still exists in a live table | Informational | Tombstones exist to propagate deletions; presence is normal pre-sync |

Intentional NULLs and soft deletions are handled exactly as classified above:
NULLable columns (`note`, `transfer_group_id`, `user_id`, peer-debt
`transaction_id`) are never violations; tombstone rows are never violations.

## 10. Backup/restore safety requirements (H)

1. The live database MUST NOT be closed, moved, overwritten or deleted before
   the candidate has passed Layer 1 + 2 validation. Financial (Layer 3)
   validation MUST also complete before the swap; if Layer 3 is implemented as
   post-swap validation for technical reasons, the pre-swap `.bak` MUST be
   retained until Layer 3 passes, with automatic rollback on hard failure.
2. Portable-mode plaintext snapshots MUST be written only to the app-private
   temporary location (same filesystem as the target container), encrypted,
   and the plaintext file MUST be deleted in a `finally` block that runs on
   success, failure and cancellation. Plaintext payload bytes MUST NOT be
   written to shared storage, logs, or cache directories that outlive the
   operation.
3. **Manual portable export** (Settings → Export Data) produces `VITTIXENC2`
   portable backups by default. **Automatic backup** (J4) produces the flavor
   chosen in Auto-Backup settings; the UI MUST label which flavor each mode
   writes ("portable — restore anywhere with your password" vs "device-bound —
   restorable only on this device"). No existing auto-backup behavior changes
   in the M1.0 documentation phase; behavior changes land in M1.2/M1.4.
4. Scheduling remains app-start, once-per-interval (J5). A missed auto-backup
   window (app not opened) is acceptable and documented; WorkManager is
   explicitly out of scope (§17).
5. Atomic replacement: staging file in the live DB's directory (same volume) →
   `rename` swap → old file kept as `.bak` → WAL/SHM sidecars removed only
   after the swap → reopen-proof (open + `integrity_check`) with automatic
   rollback from `.bak` on failure. `.bak` SHOULD be retained as the
   last-known-good copy.
6. Startup cleanup MUST remove abandoned `*.restore*.tmp`,
   `*.plain.tmp`, `*.validate.tmp` and `*.recovery.tmp` files beside the live
   database (interrupted-process leftovers) before normal operation resumes.
7. Storage headroom: backup requires ≥ 2× current DB size free
   (snapshot + container; manifest overhead ≤ 64 KiB); restore requires
   ≥ 3× (candidate + staged copy + `.bak`). Writers MUST precheck free space
   and fail with a clear error before starting when headroom is insufficient.
8. Failure reporting MUST distinguish: wrong password, corrupted/truncated
   container, unsupported format/KDF version, newer schema, hard financial
   violation, insufficient storage, and I/O errors. Warnings (Layer 3 soft)
   MUST be user-visible after restore.
9. Realistic cleanup guarantee: deleting temporary plaintext files removes them
   from the filesystem namespace but does NOT guarantee erasure of the underlying
   flash cells (wear leveling). On modern Android, app-private storage is
   file-based-encrypted at rest, which bounds exposure of lingering temp data;
   backups exported to user-chosen folders are outside that protection, which is
   precisely why the portable payload MUST exist only inside the passphrase
   container. The contract does NOT claim forensic erasure.

## 11. Threat model

| # | Threat | Assets at risk | Scenario | Mitigation | Residual risk | Required test |
|---|---|---|---|---|---|---|
| 1 | Backup theft | Financial data (confidentiality) | Attacker obtains the `.enc` file | AES-256-GCM + Argon2id(64 MiB) / PBKDF2-600k | Weak user password — see #2 | Wrong-password, bit-flip tests |
| 2 | Weak user password | Same | Offline dictionary attack against stolen file | KDF cost; UI strength guidance (§7.3) | Dictionary-usable passwords remain possible; no server lockout possible offline | KDF-parameter unit tests |
| 3 | Offline password guessing (cost) | Same | Attacker brute-forces | Memory hardness (Argon2id) / 600k PBKDF2 | Attacker with GPUs vs pure-Dart KDF: cost is honest but not maximal; parameters provisional | Benchmark gate (§7.4) |
| 4 | Container tampering | Integrity/authenticity | Bit flips in ciphertext/tag | GCM tag → reject | None beyond crypto | Truncation + bit-flip tests |
| 5 | Manifest manipulation | Integrity of metadata | Attacker edits JSON | Manifest is inside the authenticated plaintext | None (pre-decrypt manifest untrusted & unused for security decisions) | Manifest-mismatch rejection test |
| 6 | KDF-parameter manipulation | Availability only | Attacker edits `kdf_id`/params | Alters derived key → auth failure; bounded params prevent allocation abuse | DoS on that file only | Bounded-parameter rejection tests |
| 7 | Truncated backup | Availability | Partial upload/copy | Length-consistency checks (§5.5), min-size guards | None | Truncation tests (v1 + v2) |
| 8 | Oversized/malicious backup | Memory/DoS | Fake huge lengths | Bounded length validation before allocation; exact file-length equality | None | Oversized-length rejection test |
| 9 | Corrupted database payload | Financial data | Backup itself corrupt | `integrity_check` + Layer 3 | Corruption undetectable by SQLite but violating financial rules → hard reject | Seeded-corruption tests |
| 10 | Wrong-device restoration | Availability (confusion) | Device-bound file on fresh device | `payload_type` labelling; SQLCipher open-proof fails with clear error | UX confusion only | Cross-key validation test |
| 11 | Keystore loss | All local data | Device migrated/keystore reset | Startup recovery screen + restore; portable backups unaffected | Data since last backup is lost | Existing recovery tests |
| 12 | Process termination mid-operation | Availability, data safety | Kill during backup/restore | Atomic swap design, `.bak`, temp cleanup (§10.5–6) | Partial *backups* possible (detectable via verify-after-create) | Interruption/scavenger tests |
| 13 | Insufficient storage | Availability | Disk full mid-write | Headroom precheck (§10.7) | None | Storage-exhaustion test |
| 14 | Unsupported future format | Availability | Newer app created v3 | Version byte/manifest version rejection with clear error | None | Future-version rejection test |
| 15 | Older application restores newer schema | Financial data | Downgrade | `user_version > kCurrentSchemaVersion` reject | None | Existing newer-schema test (extend to v2) |

## 12. Compatibility matrix

| Writer | Reader (this spec) | Result |
|---|---|---|
| v1 container, any supported app | M1 app | Restores (device-bound; read-only path) |
| v2 portable (`sqlite`) | Same or newer reader | Restores if schema ≤ reader's `kCurrentSchemaVersion` |
| v2 device-bound (`sqlite_sqlcipher`) | Same or newer reader | Restores only with matching device key |
| v3+ (future) | M1 app | Rejected with clear message |
| Older app reading v2 | Older app | Rejected (unknown magic) |

## 13. Test requirements (contract-level)

The M1.5 phase MUST implement: round-trip encode/decode for both KDFs; v1
regression suite stays green; wrong password; bit-flip corruption; truncation;
oversized lengths; unknown `kdf_id`/version/manifest rejection; manifest/KDF
mismatch; payload checksum mismatch; cross-device portable restore (fresh
executor, no keystore key); device-bound cross-key rejection; foreign-key and
financial hard-reject fixtures; soft-warning fixtures; migration of v12/v16
fixtures through v19; interruption/scavenger tests; headroom precheck tests;
large-payload (≥ 50 MB) benchmark on device.

## 14. Implementation dependencies (for later phases; unchanged now)

`package:cryptography 2.9.0` (Argon2id, PBKDF2, AES-GCM — sufficient; no new
dependency required), `sqlite3` (validation connections), existing
`BackupService`/`DatabaseRecoveryService` structure, `share_plus`/`file_picker`
for destinations. No dependency additions or upgrades are authorized for M1.0
and none are required by this contract.

## 15. Unresolved decisions

1. Final Argon2id parameters — provisional per §7.4, frozen after low-end
   Android benchmarks (M1.2 acceptance criterion).
2. Whether auto-backup defaults to portable or device-bound flavor once both
   exist (J4 leaves the default open; this contract recommends portable).
3. Password-strength enforcement threshold (guidance vs requirement) — UX
   decision for M1.4.
4. Where `.bak` retention policy ends (currently indefinite; disk-cost tradeoff).

## 16. Acceptance criteria

- This document reviewed and approved by the owner.
- No contradiction with the verified v1 implementation (§3, §8).
- All J1–J6 decisions represented (§2).
- Every normative statement is testable; the §13 list covers every MUST.
- Implementation phases (M1.1–M1.6) can proceed without further format decisions.

## 17. Future work register (recorded, not authorized)

WorkManager-based scheduling; manifest preview UI before password entry (would
require an unauthenticated preview block — deliberately not in v2); incremental
backups; cloud (Nextcloud) push — explicitly out of scope and not enabled.
