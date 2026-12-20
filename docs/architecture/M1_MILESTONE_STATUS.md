# M1 — Portable Backup & Recovery: Milestone Status

> Historical evidence notice (2026-12-08 review): session-specific test, approval, SDK/AVD/NDK/Gradle, host-resource and independent-review claims below are retained as historical reports. They were not independently reproduced by the current Flutter checks and are not current readiness evidence. Current command results are recorded in docs/history.md. No new Android build, native test or physical-device verification is claimed.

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

---

## M1.6-E Phase 1 — Android emulator setup & validation (2026-11-12)

**Status:** **BLOCKED** (environment/AVD configuration completed; emulator boot and Flutter deployment validation not completed due to debug APK build stall on 8 GB host under memory pressure).

**Scope executed:** environment discovery, AVD profile design/creation, AVD configuration verification, repository integrity checks, SQLCipher dependency/config inspection (source-level), and documentation of prerequisites/limitations. No emulator boot, no APK install/launch, no runtime SQLCipher verification, and no backup/restore/destructive testing were performed.

### Repository integrity (Phase 1)

- Branch: `master` (tracking `origin/master`, local ahead 1 — unchanged).
- HEAD: `73c035ddce674c6b3490956865c3142d7fa4c7a6` (`73c035d feat(backup): close M1.0-M1.4A portable backup and recovery`) — **unchanged** throughout Phase 1.
- Working tree: clean at start and rechecked before documentation (`git status --short --branch`, `git diff`, `git diff --cached` showed no staged/unstaged changes).
- No commits, amends, pushes, merges, branch changes, resets, cleans, or stashes performed.
- No application source, dependency, lockfile, database schema/migration, cryptographic parameter, CI, or branch-protection changes made. No AVD/emulator data added to the repository.

### Host, SDK, and toolchain

| Component | Observed |
|---|---|
| Host OS | Windows 11 (Microsoft Windows [Version 10.0.26100.2033], 24H2/2009 reported by Flutter) |
| Host RAM | 8,079 MB total (8 GB class); free/used varied during work (e.g. ~3,964 MB free before AVD config, ~2,062–3,875 MB during/after stalled build attempts, ~1,773 MB free at final snapshot). Disk C free ~131.14 GB. |
| Flutter | 3.47.9 stable (`C:\Users\Admin\flutter`, revision `c197ca5199`, 2026-10-29) |
| Dart | 3.13.7 (stable) |
| Android SDK | `C:\Users\Admin\AppData\Local\Android\Sdk` (platform-tools, emulator, cmdline-tools/latest present) |
| Emulator | 37.2.13.0 (build_id 16740729), gfxstream backend |
| ADB | Android Debug Bridge 1.0.41, version 37.0.1-15733141 |
| JDK (for Android tooling) | Bundled JBR: `C:\Program Files\Android\Android Studio\jbr` (OpenJDK 25.0.4 build reported by `flutter doctor -v`); `JAVA_HOME` not set globally in shell environment, set explicitly for `avdmanager`/build commands when needed |
| Platforms / build-tools | `platforms/android-37.0` (API 37.0 rev 2), `build-tools/36.0.0` |
| System image (installed) | `system-images;android-37.0;google_apis_playstore;x86_64` (Google Play Intel x86_64 Atom, API 37.0) |
| Acceleration | `emulator -accel-check`: WHPX (10.0.26100) installed and usable (`accel: 0`) |
| `flutter doctor -v` summary | Android toolchain OK, licenses accepted, Chrome/Windows connected devices available; issues: Flutter/Dart binaries not on PATH, Visual Studio not installed (non-blocking for Android Phase 1) |
| cmdline-tools note | `sdkmanager.bat --list_installed` emitted deprecation messaging recommending Android CLI, but completed and reported installed packages |

**Discovery notes:** `java`/`JAVA_HOME` were not available on PATH; `avdmanager` required `JAVA_HOME` pointing to the bundled Android Studio JBR. No SDK packages were installed/removed during Phase 1; existing installed components were sufficient for AVD creation on API 37 x86_64.

### AVD configuration and results

Both AVDs were created outside the repository in `C:\Users\Admin\.android\avd` (default AVD home). Requested names did not exist before creation (`VittixWallet_M1_6_Source.ini/avd`: absent; `VittixWallet_M1_6_Destination.ini/avd`: absent). Existing `Medium_Phone_API_37.0` was not modified, overwritten, or deleted.

| Field | AVD A — VittixWallet_M1_6_Source | AVD B — VittixWallet_M1_6_Destination |
|---|---|---|
| Name | `VittixWallet_M1_6_Source` (“Vittix Wallet M1.6 Source”) | `VittixWallet_M1_6_Destination` (“Vittix Wallet M1.6 Destination”) |
| Profile/device | `pixel_4` (Google Pixel 4 profile) | `pixel_7` (Google Pixel 7 profile) |
| API / target | Android API 37.0 (`android-37.0`, Google Play tag `google_apis_playstore`) | Same as AVD A (`android-37.0`, Google Play) |
| System image | `system-images\android-37.0\google_apis_playstore\x86_64\` | Same image/package |
| ABI / CPU | `x86_64` (`hw.cpu.arch=x86_64`, `hw.cpu.ncore=2`) | `x86_64` (`hw.cpu.arch=x86_64`, `hw.cpu.ncore=2`) |
| RAM | 1536 MB (`hw.ramSize=1536M`) | 2048 MB (`hw.ramSize=2048M`) |
| Internal/storage | 6 GB data partition (`disk.dataPartition.size=6G`), SD card 512 MB | 6 GB data partition (`disk.dataPartition.size=6G`), SD card 512 MB |
| Graphics | Hardware acceleration configured (`hw.gpu.enabled=yes`, `hw.gpu.mode=auto`) | Hardware acceleration configured (`hw.gpu.enabled=yes`, `hw.gpu.mode=auto`) |
| Boot mode config | Cold boot forced for initial validation (`fastboot.forceColdBoot=yes`, `fastboot.forceFastBoot=no`) | Cold boot forced for initial validation (`fastboot.forceColdBoot=yes`, `fastboot.forceFastBoot=no`) |
| AVD data directory | `C:\Users\Admin\.android\avd\VittixWallet_M1_6_Source.avd` (`config.ini` present); ini: `C:\Users\Admin\.android\avd\VittixWallet_M1_6_Source.ini` | `C:\Users\Admin\.android\avd\VittixWallet_M1_6_Destination.avd` (`config.ini` present); ini: `C:\Users\Admin\.android\avd\VittixWallet_M1_6_Destination.ini` |
| Boot | **NOT EXECUTED** (Phase 1 blocked before emulator boot) | **NOT EXECUTED** (Phase 1 blocked before emulator boot) |
| Shutdown | **N/A** (not booted) | **N/A** (not booted) |
| Flutter recognition (emulator listing) | Listed by `emulator -list-avds` and `flutter emulators` | Listed by `emulator -list-avds` and `flutter emulators` |
| ADB device connection | **NOT EXECUTED** | **NOT EXECUTED** |

**Configuration verification:** post-creation config inspection confirmed target/API, ABI, device profile, RAM, data partition, GPU mode, cold-boot flags, and system image path for both AVDs. `avdmanager list avd` showed both targets based on Android 17.0 (“CinnamonBun”), `google_apis_playstore/x86_64`.

### Build, deployment, and runtime validation (not completed)

| Step | Result | Evidence / notes |
|---|---|---|
| `flutter devices` (pre-deploy baseline) | PASS (environment) | Windows desktop and Chrome detected; no Android emulator/device connected (expected before boot). |
| `flutter emulators` | PASS (discovery) | `Medium_Phone_API_37.0`, `VittixWallet_M1_6_Source`, `VittixWallet_M1_6_Destination` listed. |
| `flutter build apk --debug` | **BLOCKED / NOT COMPLETED** | Multiple attempts. Dependency resolution completed (`Got dependencies!`; 106 packages with newer incompatible versions reported by pub). Build then stalled after pub get with no Gradle/compile progress visible in captured logs and no `build/app/outputs/flutter-apk/app-debug.apk`, no `android/.gradle`, no `android/app/build`, no `build/app/outputs` artifacts produced. Build-related processes were stopped to avoid sustained memory pressure on the 8 GB host. A duplicate background build was accidentally started during monitoring and was stopped; a clean retry also stalled after dependency resolution. |
| APK install on AVD A/B | **NOT EXECUTED** | No debug APK artifact available. |
| App launch / main screen | **NOT EXECUTED** | No emulator booted, no install performed. |
| Settings / Backup & Recovery screen smoke | **NOT EXECUTED** | No runtime validation possible without deployed app. |
| Logcat/runtime crash inspection | **NOT EXECUTED** | No emulator/device session. |
| Emulator boot/ADB/Flutter device recognition (runtime) | **NOT EXECUTED** | Sequential boot validation (Phases D, G, H) not started because deployable APK was unavailable and host memory was constrained. |

**Build log evidence (temp, outside repo):** `%TEMP%\vittix_m16_phase1_build.log` captured pub dependency resolution output only (final recorded length ~4,876 bytes, last write during stalled attempt); no Gradle task output or error summary was emitted in that log before the stalled build processes were terminated.

### SQLCipher and native runtime inspection

**Status:** **LIBRARY PRESENT IN SOURCE/DEPENDENCIES, RUNTIME AND APK CONTENTS NOT VERIFIED.**

**What was checked (source/config inspection only):**
- `pubspec.yaml`: dependencies include `sqlcipher_flutter_libs: 0.6.0`, `sqlite3: ^2.7.6`, `drift: ^2.18.0` (and related app dependencies). No dependency/lockfile changes were made.
- `lib/main.dart`: imports `sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart` and `core/database/sqlcipher_loader.dart`; startup calls `applyWorkaroundToOpenSqlCipherOnOldAndroidVersions()` and `useSqlCipher()` before database open.
- `lib/core/database/app_database.dart`: database opens via `NativeDatabase.createInBackground(...)` with `isolateSetup: () { useSqlCipher(); }`; when an encryption key is present, setup applies `DatabaseEncryption.pragmaForKey(key)`. `DatabaseEncryption.resolveOpenPlan(...)` is used (fail-closed resolution path in source). Database filename constant: `db.sqlite`.
- Android config inspected (read-only): `android/app/build.gradle.kts` (debug/release config, no signing/dependency changes), `AndroidManifest.xml` (package/permissions/activities unchanged), `MainActivity.kt` (SMS capture channel only).

**Not verified:** debug APK contents (`aapt dump badging`, native ABI libraries such as SQLCipher `.so` entries), actual SQLCipher library packaging for `x86_64` emulator ABI, runtime database open/encryption behavior on AVD A/B, plugin registration at runtime, and absence of native-library/load errors in logcat. A non-destructive database-open smoke check was not possible without a deployable build and running emulator session. No production code, debug backdoors, plaintext fallback, or key-handling changes were made.

### Resource and stability observations

| Observation | Value / note |
|---|---|
| Host RAM (total) | 8,079 MB |
| Host RAM before AVD config/build activity | ~3,964 MB free / ~4,115 MB used (snapshot) |
| Host RAM during/after stalled build attempts | dropped to ~2,062–2,464 MB free in observed snapshots while build processes were active/stalled; ~5,435–6,017 MB used observed |
| Host RAM at final snapshot | ~1,773 MB free / ~6,305 MB used (other desktop/IDE processes present) |
| Disk (C:) free | ~131.14 GB at final snapshot |
| Emulator startup time | Not measured (emulators not started) |
| Flutter debug APK build time | **Not completed**; dependency resolution completed, then build stalled without producing artifacts (no successful end-to-end timing) |
| App launch time | Not measured |
| Emulator crash / OOM | No emulator run; no emulator OOM observed |
| Gradle/Dart worker failure | No explicit Gradle/Dart failure message captured; build stalled after pub dependency resolution with no APK/Gradle output artifacts; stalled build processes terminated to recover memory |
| AVD/emulator processes at end | No `emulator*`/`qemu-system*` processes running; `adb devices -l` showed no attached devices |

**Mitigations applied (per constraints):** only one build/emulator context intended at a time; duplicate/stalled build processes stopped; no concurrent emulators started; no AVD data reset/deletion; no KDF parameter, timeout, dependency, or source changes.

### Known limitations (Phase 1)

- Emulator boot validation for AVD A and AVD B was not executed.
- Flutter deploy/install/launch and Backup & Recovery UI smoke checks were not executed on either AVD.
- APK-based inspection (badging, ABI/native libraries, SQLCipher `.so` presence in artifact) was not possible because debug APK build did not complete.
- Runtime SQLCipher initialization/open behavior on Android emulator was not verified.
- Host memory pressure on this 8 GB machine (with concurrent desktop workload) prevented a successful debug APK build in this session; this is an environment/resource constraint, not evidence of an application defect.
- AVDs are emulator test profiles only (not physical Pixel device equivalents).

### Phase 2 prerequisites (readiness assessment)

| Prerequisite | Status | Notes |
|---|---|---|
| 1. Both AVDs boot independently | **NOT VERIFIED** | AVD profiles/configurations created and listed; boot not attempted. |
| 2. Both expose Android through ADB | **NOT VERIFIED** | No emulator sessions started. |
| 3. Flutter deploys the application on both | **NOT VERIFIED** | Debug APK build incomplete; no deploy/install attempted. |
| 4. Both use compatible Android APIs | **CONFIGURED / LIKELY READY** | Both configured for `android-37.0` with same Google Play x86_64 system image. |
| 5. Both support the same required ABI | **CONFIGURED / LIKELY READY** | Both configured as `x86_64` (`abi.type=x86_64`). |
| 6. Application package ID is identical | **READY (source/config)** | `com.vittix.wallet` in Android manifest/build config (read-only inspection). |
| 7. Backup & Recovery screens are accessible | **NOT VERIFIED** | UI/runtime smoke not executed. |
| 8. SQLCipher/native library availability inspected | **PARTIALLY READY** | Source/dependency integration inspected; APK/runtime/native library verification not completed. |
| 9. Emulator data directories are independent | **READY** | Separate AVD directories/ini files under `%USERPROFILE%\.android\avd` for Source and Destination. |
| 10. Both AVDs can be started and shut down sequentially | **NOT VERIFIED** | Profiles exist and are listed; sequential boot/shutdown procedure not executed. |

**Documented for M1.6 Phase 2 (not executed):** AVD A and AVD B are separate Android emulator environments with independent app data directories; Phase 2 will create a portable backup on AVD A and restore it on AVD B; destination SQLCipher key B must be different from source key A; no key should be copied between devices. Cross-device restoration, SQLCipher conversion, negative/rollback/storage tests, and Argon2id acceptance benchmarking remain out of scope for Phase 1 and were not performed.

**Recommended before Phase 2 attempt:** free substantial host RAM (close memory-heavy applications), obtain a successful `flutter build apk --debug` artifact in a clean low-memory-pressure session, then perform sequential AVD boot/install/launch validation (A → shutdown/confirm exit → B) on this 8 GB host without running concurrent emulators or test suites. No dependency/source/crypto/schema changes are authorized as workarounds. If build remains blocked, a higher-RAM environment or owner-approved environment remediation may be required.

---

## M1.6-E Phase 1A — Flutter/Gradle build diagnostics (2026-11-12)

**Status:** **BLOCKED** (root cause identified; controlled recovery/build not completed because no compatible already-installed JDK and no complete Gradle 9.1.0 distribution available offline, and project/tooling changes are not authorized).

**Scope executed:** read-only environment discovery, Gradle/AGP/Kotlin/JDK compatibility analysis, original-stall evidence inspection, wrapper/daemon/cache/process/memory/disk checks, AVD readiness re-verification, and documentation. No Gradle/Flutter build was executed in Phase 1A (Gradle-wrapper bootstrap would require completing the missing distribution download; no compatible alternate JDK is installed). No AVDs were booted.

### Repository integrity (Phase 1A)

- Branch: `master` (tracking `origin/master`, local ahead 1).
- HEAD: `73c035ddce674c6b3490956865c3142d7fa4c7a6` (`73c035d feat(backup): close M1.0-M1.4A portable backup and recovery`) — **unchanged**.
- Working tree: `M docs/architecture/M1_MILESTONE_STATUS.md` (existing Phase 1 documentation modification **preserved**; Phase 1A section appended, unstaged/uncommitted).
- No commits, amends, pushes, merges, resets, cleans, stashes, branch changes, history rewrites, staging, cache/AVD deletions, or application/dependency/schema/CI/crypto changes performed.

### Environment (actual)

| Item | Observed |
|---|---|
| Host OS | Microsoft Windows 11 Pro 10.0.26100 (24H2/2009 reported by Flutter) |
| Host RAM | 8,079 MB total; low/variable free memory observed during diagnostics (e.g. ~1,391–1,583 MB free / ~6,496–6,687 MB used in snapshots). Disk C free ~131.06 GB. |
| Flutter | 3.47.9 stable at `C:\Users\Admin\flutter` (rev `c197ca5199`, 2026-10-29; engine rev `89c39edfdf`); binaries not on PATH |
| Dart | 3.13.7 stable (`C:\Users\Admin\flutter\bin\dart.bat`) |
| Android SDK | `C:\Users\Admin\AppData\Local\Android\Sdk` (cmdline-tools/latest 23.0.0, platform-tools 37.0.1, emulator 37.2.13.0 build 16740729, build-tools 36.0.0, platform `android-37.0`, sources `android-37.0`, system image `android-37.0;google_apis_playstore;x86_64`) |
| ADB / Emulator | ADB 1.0.41 (37.0.1-15733141); emulator 37.2.13.0 (gfxstream), WHPX usable |
| `JAVA_HOME` / `ANDROID_HOME` / `ANDROID_SDK_ROOT` | Not set in shell environment |
| `java` / `javac` on PATH | Not found (`where.exe`/PATH) |
| Flutter config (machine) | `android-sdk: C:\Users\Admin\AppData\Local\Android\Sdk`, `android-studio-dir: C:\Program Files\Android\Android Studio`, `jdk-dir: C:\Program Files\Android\Android Studio\jbr` |
| Android Studio Gradle JDK hint | `%APPDATA%\Google\AndroidStudio2026.2.2\options\jdk.table.xml` present (Android platform SDK entry only; no separate Gradle JDK entry found). `gradle.settings.xml` not present. |
| Running build processes (at inspection) | No `java/javaw/dart/flutter/gradle` processes observed during Phase 1A diagnostics |

**Java/JDK installations found (read-only inventory):**

| Location | Type | Version/details | Notes |
|---|---|---|---|
| `C:\Program Files\Android\Android Studio\jbr\bin\java.exe` (+ `javac.exe`) | Bundled JetBrains Runtime (JDK) | `java.version=25.0.4` (2026-07-21), `java.vendor=JetBrains s.r.o.`, OpenJDK 64-Bit Server VM build `25.0.4+-16339643-b508.27`, `java.home=...\jbr` | **Only JDK/JRE installation discovered** on this host (PATH/common locations searched). Flutter/Android Studio configured to use this JBR. |

No separately installed JDK 17/21 (or other) was found in common locations (`Program Files\Java`, Adoptium, Microsoft, Zulu, Corretto, BellSoft, `~\.jdks`, etc.). No global environment changes were made.

### Gradle / Android build configuration (actual, inspected)

| Component | Actual version/value | Source |
|---|---|---|
| Gradle wrapper | **9.1.0-all** (`distributionUrl=https\://services.gradle.org/distributions/gradle-9.1.0-all.zip`) | `android/gradle/wrapper/gradle-wrapper.properties` |
| Android Gradle Plugin (AGP) | **com.android.application 9.0.1** | `android/settings.gradle.kts` |
| Kotlin Gradle plugin | **org.jetbrains.kotlin.android 2.3.20** | `android/settings.gradle.kts` |
| Flutter plugin loader | `dev.flutter.flutter-plugin-loader` 1.0.0 | `android/settings.gradle.kts` |
| Java source/target (app) | `JavaVersion.VERSION_17` / `JavaVersion.VERSION_17` | `android/app/build.gradle.kts` |
| Kotlin JVM target (app) | `JvmTarget.JVM_17` | `android/app/build.gradle.kts` |
| compileSdk | 36 (app + `flutter.compileSdkVersion=36`; root script forces plugin modules to 36 via reflection) | `android/app/build.gradle.kts`, `android/gradle.properties`, `android/build.gradle.kts` |
| minSdk / targetSdk | `flutter.minSdkVersion` / `flutter.targetSdkVersion` | `android/app/build.gradle.kts` |
| Application ID / namespace | `com.vittix.wallet` | `android/app/build.gradle.kts`, manifest |
| Gradle JVM args (committed) | `-Xmx8G -XX:MaxMetaspaceSize=4G -XX:ReservedCodeCacheSize=512m -XX:+HeapDumpOnOutOfMemoryError` | `android/gradle.properties` |
| Android/Gradle flags (committed) | `android.useAndroidX=true`, `android.newDsl=false`, `android.builtInKotlin=false`, `kotlin.incremental=false` | `android/gradle.properties` |
| Wrapper binary | `android/gradle/wrapper/gradle-wrapper.jar` present (53,636 bytes) | filesystem |

### Compatibility assessment

| Component | Actual | Supported requirement (verified vs assumption) | Assessment |
|---|---|---|---|
| Flutter / Dart | 3.47.9 / 3.13.7 | Android toolchain reported OK by `flutter doctor` for this SDK setup | **OK (toolchain present)** |
| JDK (installed/active) | JBR 25.0.4 (JetBrains, only installed JDK) | **App bytecode target is Java/Kotlin 17** (verified in build scripts). **Gradle 9.1.0 runtime/toolchain and AGP 9.0.1 build-JDK support for running on JDK 25.0.4 could not be conclusively verified from authoritative installed docs in this offline/diagnostic context** (vendor compatibility tables not retrievable here without risking assumptions). Gradle 9.x is known to require a modern JVM to run, but exact support/known issues for JDK 25 with this specific Gradle 9.1.0 + AGP 9.0.1 + Kotlin 2.3.20 combination is **UNVERIFIED**. | **UNVERIFIED / POTENTIAL RISK** — JDK 25 suitability is not established; however **no alternate compatible JDK is installed** to select. |
| Gradle wrapper | 9.1.0-all (distribution **incomplete locally**) | Requires complete `gradle-9.1.0-all` distribution in Gradle user home to execute | **BLOCKED (distribution missing/incomplete)** |
| Android Gradle Plugin | 9.0.1 | Compatibility with Gradle 9.1.0/Kotlin 2.3.20 is implied by project configuration but full matrix vs JDK 25 not independently verified here | **UNVERIFIED vs JDK 25; config-consistent on paper** |
| Kotlin plugin | 2.3.20 | Same as above (matrix not independently verified here) | **UNVERIFIED vs JDK 25; config-consistent on paper** |

**Conclusion:** a definitive “JDK 25 incompatible with Gradle 9.1.0/AGP 9.0.1” claim is **not made without verified evidence**. The primary, directly evidenced blocker is the incomplete Gradle distribution bootstrap (below). JDK compatibility remains an open validation item once Gradle can actually start.

### Original stall investigation (evidence)

- **Previous build log:** `%TEMP%\vittix_m16_phase1_build.log` (4,876 bytes, last write 2026-11-12 11:42:06, 112 lines). Content ends at: `Running Gradle task 'assembleDebug'...` with **no subsequent Gradle task output, no stack trace, and no completion/error line**. Dependency resolution completed (`Got dependencies!`) before the stall.
- **Flutter tool / Gradle daemon logs:** no Gradle daemon directory found (`%USERPROFILE%\.gradle\daemon` absent). No `%USERPROFILE%\.gradle\caches` and no `%USERPROFILE%\.gradle\native` observed. No Flutter tool crash log identified as causal for this stall from available temp logs.
- **Gradle wrapper distribution (key evidence):** `%USERPROFILE%\.gradle\wrapper\dists\gradle-9.1.0-all\7wzd0jkjit61aq2p43wpjgij9\` contains only:
  - `gradle-9.1.0-all.zip.lck` (0 bytes)
  - `gradle-9.1.0-all.zip.part` (**30,368,699 bytes**, last write 2026-11-12 11:42:06 — aligns with stall/log end)
  - **No** `gradle-9.1.0-all.zip` and **no extracted distribution directory**. (Only this wrapper distribution folder present under `...\wrapper\dists`.)
- **Build artifacts/state:** no `android/.gradle`, no `android/app/build`, no `build/app/outputs/flutter-apk/app-debug.apk`, no `build/app/outputs`.
- **Processes:** no `java/javaw/dart/flutter/gradle` processes running at diagnostic time; no competing Gradle daemons evident.
- **Host resources:** 8 GB RAM host; low free memory observed (~1.4–2.4 GB in various snapshots; other desktop/IDE processes present). Disk C ~131 GB free. **No direct evidence captured of JVM OOM/heap dump/crash** for the stalled Gradle phase.
- **Network/dependency resolution:** Dart/Flutter pub dependency resolution completed successfully before Gradle task start (per log). Completion/state of Gradle distribution download from `services.gradle.org` cannot be confirmed from local artifacts; the `.part` file indicates download/bootstrap did not complete.

**Stall classification:** **Gradle wrapper bootstrap/distribution download (or distribution materialization) incomplete/stalled** at the point where Flutter handed off to `assembleDebug` and Gradle wrapper needed `gradle-9.1.0-all`. Not evidence of Gradle task execution, compilation failure, daemon deadlock, or confirmed OOM. Low host memory is a plausible contributing condition but **not labeled OOM without evidence**.

### Controlled diagnostics and recovery attempts (Phase D/E/F)

- **`gradlew.bat --version` / `gradlew.bat help --stacktrace --info --no-daemon`:** **NOT EXECUTED.** Reason: running Gradle wrapper commands would attempt to complete/use the Gradle 9.1.0 distribution bootstrap in `GRADLE_USER_HOME` (`%USERPROFILE%\.gradle`). The distribution is currently incomplete (`.zip.part` + `.lck`, no complete zip/extract). Completing/repairing the download state or allowing the wrapper to fetch/extract may alter Gradle user-home cache/distribution contents; deleting caches was prohibited and modifying wrapper state beyond observation was avoided without a clearly non-destructive, authorized path. Network/download requirements and outcome in this constrained environment are uncertain.
- **JDK selection:** no compatible already-installed alternative JDK found. **No JDK installation performed** (owner approval required). No global environment variables modified. `JAVA_HOME`/PATH would only be set per-process if a compatible JDK were available (none found). Flutter/Android Studio already resolve to bundled JBR 25.0.4.
- **Gradle worker/resource temporary overrides:** not applied (no Gradle run executed; committed `org.gradle.jvmargs=-Xmx8G` noted as aggressive for an 8 GB host but **not modified**).
- **`flutter build apk --debug -v` (controlled, Phase 1A):** **NOT EXECUTED** (preconditions not satisfied: Gradle distribution/bootstrap not ready; compatibility not fully established; host memory limited). No duplicate Gradle processes launched.
- **`%TEMP%\vittix_m16_phase1a_flutter_build.log`:** not created.

### APK and SQLCipher packaging (Phase G)

- Debug APK produced: **No** (`build\app\outputs\flutter-apk\app-debug.apk` absent).
- APK metadata/ABI/native library inspection: **Not possible**.
- **SQLCipher packaging verdict:** **NOT VERIFIED** (no APK/runtime build artifact). (Prior Phase 1 source-level finding remains: SQLCipher dependencies/integration present in source/config — **library present in dependencies/source, runtime/APK contents not verified**.)

### AVD readiness (Phase H, not executed)

Rechecked without booting/modifying:

| AVD | Exists/listed | API/target | ABI/image | RAM | Data storage | GPU | Cold boot | Flutter discovery |
|---|---|---|---|---|---|---|---|---|
| `VittixWallet_M1_6_Source` | Yes (`emulator -list-avds`, `flutter emulators`) | `android-37.0` (`google_apis_playstore`) | `x86_64`, `system-images\android-37.0\google_apis_playstore\x86_64\` | 1536 MB | 6 GB (`disk.dataPartition.size=6G`, SD 512 MB) | enabled/auto | forced yes | **Listed/discoverable** |
| `VittixWallet_M1_6_Destination` | Yes (`emulator -list-avds`, `flutter emulators`) | `android-37.0` (`google_apis_playstore`) | `x86_64`, same image | 2048 MB | 6 GB (SD 512 MB) | enabled/auto | forced yes | **Listed/discoverable** |

AVDs were not booted; no ADB device sessions started.

### Remaining blockers / required next actions (owner-approved, outside Phase 1A scope)

1. **Restore a complete Gradle 9.1.0-all distribution** for the wrapper (currently incomplete `.zip.part` + `.lck`, no zip/extract). This likely requires a successful, uninterrupted download/bootstrap in a stable-network, low-memory-pressure session (or an owner-approved provisioning of the correct distribution into Gradle user home). **No Gradle/Flutter cache or distribution deletion/modification performed in Phase 1A.**
2. **Run sequential Gradle diagnostics and a single controlled debug build** once distribution is ready: `gradlew --version`, `gradlew help --stacktrace --info --no-daemon` (bounded), then `flutter build apk --debug -v` (foreground, logged) with verified JDK and sufficient free RAM on 8 GB host.
3. **JDK compatibility validation:** if Gradle/AGP fails under JBR 25.0.4 after distribution/bootstrap is healthy, provision/select a **verified-compatible, owner-approved JDK** (version determined from authoritative Gradle 9.1.0 / AGP 9.0.1 compatibility requirements) without changing committed project config or global env vars. No such alternate JDK is currently installed.
4. **Memory headroom:** free substantial RAM before build/emulator work on this 8 GB host (avoid concurrent heavy processes, emulators, and test suites). Committed `org.gradle.jvmargs=-Xmx8G` may be problematic on 8 GB hardware, but changing committed Gradle config requires a separate owner-approved task.

---

## M1.6-E Phase 1A2 — Gradle bootstrap recovery and APK build (2026-11-12)

**Status:** **BLOCKED** (Gradle 9.1.0 distribution recovered/verified and `gradlew --version` succeeded; `gradlew help` did not complete due to host memory pressure and daemon JVM settings not honoring the temporary heap override, and it triggered an incomplete NDK 28.2.13676358 install attempt; debug APK not built).

**Scope executed:** initial integrity/resource checks, Gradle wrapper distribution recovery and verification, controlled `gradlew --version`, attempted controlled `gradlew help --stacktrace --info --no-daemon` with temporary JVM-arg override (aborted for safety), environment/AVD preservation checks, and documentation. No debug APK produced; no emulator booted. No application source, project configuration, dependencies, lockfiles, Gradle scripts/properties/wrapper files, manifests, SQLCipher init, crypto, schema/migrations, CI, caches, or AVDs were modified or deleted.

### Repository integrity (Phase 1A2)

- Branch: `master` (tracking `origin/master`, local ahead 1).
- HEAD: `73c035ddce674c6b3490956865c3142d7fa4c7a6` (`73c035d feat(backup): close M1.0-M1.4A portable backup and recovery`) — **unchanged**.
- Working tree at start/end of this phase: `M docs/architecture/M1_MILESTONE_STATUS.md` only (existing Phase 1 and Phase 1A content **preserved**; Phase 1A2 section appended, unstaged/uncommitted). No staged changes.
- No commits, amends, pushes, merges, resets, cleans, stashes, branch changes, history rewrites, or file staging performed.

### Initial state and resources

| Item | Observed |
|---|---|
| Host | Windows 11 Pro 10.0.26100, 8,079 MB RAM |
| Available RAM / disk (start) | ~1,156 MB free / ~6,922 MB used; disk C ~131.01 GB free |
| Available RAM / disk (end) | ~2,707–2,939 MB free / ~5,140–5,372 MB used (after stopping diagnostics); disk C ~128.72 GB free |
| Running build processes (start) | None (`java/javaw/dart/flutter/gradle` not running) |
| AVDs (preserved, not booted) | `Medium_Phone_API_37.0`, `VittixWallet_M1_6_Source`, `VittixWallet_M1_6_Destination` listed; `adb devices -l` empty; no `emulator*`/`qemu-system*` processes |

**Initial blocker (carried from Phase 1A):** incomplete Gradle wrapper distribution for 9.1.0-all in `%USERPROFILE%\.gradle\wrapper\dists\gradle-9.1.0-all\7wzd0jkjit61aq2p43wpjgij9\` (`gradle-9.1.0-all.zip.part` 30,368,699 bytes, zip magic `PK\x03\x04`, last write 2026-11-12 11:42:06; `gradle-9.1.0-all.zip.lck` 0 bytes; no complete `.zip`, no extracted directory, no `.ok` marker).

### Gradle distribution recovery (verified)

- **Committed wrapper target:** `distributionUrl=https\://services.gradle.org/distributions/gradle-9.1.0-all.zip` (`android/gradle/wrapper/gradle-wrapper.properties`), Gradle 9.1.0-all, hash path `7wzd0jkjit61aq2p43wpjgij9` (unchanged).
- **Official source/checks:** `https://services.gradle.org/distributions/gradle-9.1.0-all.zip` (HEAD: 200, `Content-Length: 232491070`, `Accept-Ranges: bytes`, `ETag "0x8DDF6B5A57EC7F0"`, Last-Modified 2025-09-18). Official checksum `https://services.gradle.org/distributions/gradle-9.1.0-all.zip.sha256`: **`b84e04fa845fecba48551f425957641074fcc00a88a84d2aae5808743b35fc85`**.
- **Method (no cache/AVD deletion, no wrapper/config changes):** confirmed existing `.part` was resumable zip data; resumed in place using `curl.exe -fL -C - --retry 3 --retry-delay 5 -o "<dist>\gradle-9.1.0-all.zip.part" "https://services.gradle.org/distributions/gradle-9.1.0-all.zip"` (foreground-equivalent background task, single download process). Redirected log: `%TEMP%\vittix_m16_phase1a2_gradle_download.log` (0 bytes captured). `.part`/`.lck` were **not deleted before determining resumability**; download completed to 232,491,070 bytes.
- **Verification:** SHA-256 of completed file = `b84e04fa845fecba48551f425957641074fcc00a88a84d2aae5808743b35fc85` (**matches official**), size 232,491,070 bytes.
- **Finalization:** renamed verified `gradle-9.1.0-all.zip.part` → `gradle-9.1.0-all.zip` in the same distribution directory (no other dist/cache directories removed). `gradlew --version` performed extraction.
- **Final distribution state:** `%USERPROFILE%\.gradle\wrapper\dists\gradle-9.1.0-all\7wzd0jkjit61aq2p43wpjgij9\` contains `gradle-9.1.0\` (extracted, `bin\gradle.bat` present), `gradle-9.1.0-all.zip` (232,491,070 bytes), `gradle-9.1.0-all.zip.lck` (0), `gradle-9.1.0-all.zip.ok` (0).

### JDK / Gradle / AGP / Kotlin compatibility assessment

| Component | Actual | Assessment (evidence-based) |
|---|---|---|
| JDK (active/available) | Android Studio bundled JBR **25.0.4** (`C:\Program Files\Android\Android Studio\jbr`, JetBrains, OpenJDK 25.0.4 2026-07-21; only JDK found). `JAVA_HOME` set only in current PowerShell process for diagnostics. | Used for all diagnostics. No alternate JDK installed; no JDK installed/changed. |
| Gradle wrapper/runtime | **9.1.0-all** (distribution now complete/verified/extracted) | **`gradlew --version` succeeded** on JBR 25.0.4 (exit 0). Gradle output highlights include “Full Java 25 support”; runtime start on Java 25 is **confirmed in practice** for `--version`. |
| AGP | **9.0.1** (`com.android.application`) | Per provided guidance, AGP 9.0.1 requires JDK 17+ (JBR 25.0.4 satisfies “17+”). Full build/task compatibility with this project on JBR 25.0.4 **not fully exercised** because `gradlew help`/APK build did not complete. **No actual AGP-vs-JDK incompatibility error observed.** |
| Kotlin Gradle plugin | **2.3.20** (`org.jetbrains.kotlin.android`) | Per provided guidance, documented fully supported AGP matrix ends at 9.0.0 for Kotlin 2.3.20. **Investigated in practice:** configuration/dependency resolution progressed under this combination during `gradlew help`, but no Kotlin/AGP compatibility error was reached before abort. **No actual compatibility issue demonstrated; practical compatibility remains unverified.** |
| App bytecode targets | Java 17 / Kotlin JVM 17 (unchanged) | Unaffected; no build config changes. |
| Committed Gradle JVM args | `org.gradle.jvmargs=-Xmx8G -XX:MaxMetaspaceSize=4G -XX:ReservedCodeCacheSize=512m -XX:+HeapDumpOnOutOfMemoryError` (`android/gradle.properties`, unchanged) | **Problematic on 8 GB host.** During `gradlew help --no-daemon`, a forked single-use Gradle daemon started with **`-Xmx8G -XX:MaxMetaspaceSize=4G -XX:ReservedCodeCacheSize=512m`** (per captured daemon command line), despite process-level `GRADLE_OPTS="-Xmx2048m -XX:MaxMetaspaceSize=512m -XX:ReservedCodeCacheSize=256m"` — **temporary override was not applied to the daemon JVM**. This contributed to critical memory pressure. |

### Controlled Gradle validation results

**Common diagnostic environment (process-local only):** `JAVA_HOME=C:\Program Files\Android\Android Studio\jbr`, `PATH` prepended with `%JAVA_HOME%\bin`, `GRADLE_OPTS="-Xmx2048m -XX:MaxMetaspaceSize=512m -XX:ReservedCodeCacheSize=256m"`. One foreground-equivalent Gradle operation at a time; no parallel builds/tests/emulators.

| Command | Result | Key details |
|---|---|---|
| `.\gradlew.bat --version` (from `android/`) | **PASS** (exit 0) | Log: `%TEMP%\vittix_m16_phase1a2_gradlew_version.log` (1,566 bytes). Elapsed ~29,298 ms. Extracted distribution; Gradle **9.1.0** (2025-09-18, rev `e45a8dbf2470c2e2474ccc25be9f49331406a07e`), Kotlin **2.2.0** (bundled), Groovy 4.0.28, Ant 1.10.15, Launcher JVM **25.0.4** (JetBrains), Daemon JVM: current Java home (JBR), OS Windows 11 10.0 amd64. Non-fatal Java 25 native-access warnings from `native-platform` jar. |
| `.\gradlew.bat help --stacktrace --info --no-daemon` (from `android/`) | **BLOCKED / NOT COMPLETED (aborted for safety)** | Log: `%TEMP%\vittix_m16_phase1a2_gradlew_help.log` (374,663 bytes, last write 2026-11-12 14:45:52). Recorded end marker: `===EXIT=-1 ELAPSED_MS=274702===`. Started successfully (wrapper/bootstrap OK, dependency/plugin resolution and downloads progressed, `:gradle`/settings configuration activity observed, received JVM metadata for JBR 25.0.4). **No `BUILD SUCCESSFUL` / `BUILD FAILED` reached.** Forked single-use daemon used committed `-Xmx8G` heap (override not effective for daemon). During `:app` configuration, AGP reported missing NDK and attempted SDK install: `No NDK was found. Trying to download it now.` / `License for package NDK (Side by side) 28.2.13676358 accepted.` / `Preparing "Install NDK (Side by side) 28.2.13676358 v.28.2.13676358"`. Free RAM fell to ~543–744 MB with heavy Java/daemon memory use; diagnostic processes (and leftover Kotlin daemon pid 2544) were stopped to protect the 8 GB host. |

**Evidence note:** `org.gradle.jvmargs` in `gradle.properties` was inspected but **not edited**; temporary override was attempted via `GRADLE_OPTS` and **did not take effect for the forked daemon JVM** as shown in logs.

### Debug APK build (Phase 5)

- **Not executed.** Preconditions not satisfied: `gradlew help --stacktrace --info --no-daemon` did not complete successfully (memory-constrained abort, daemon heap override not effective, and unresolved/partially-installed NDK state observed). A controlled `flutter build apk --debug -v` was not started to avoid an even heavier, likely-failing run and further uncontrolled SDK/NDK side effects on this 8 GB host.
- **Expected APK:** `build\app\outputs\flutter-apk\app-debug.apk` — **not produced**. Size/SHA-256: **N/A**.

### SQLCipher packaging inspection (Phase 6)

- **Not possible.** No APK produced.
- **Verdict:** **NOT VERIFIED** (APK/native-library/ABI/runtime inspection not performed). Prior source-level finding unchanged: SQLCipher integration/dependencies present in source/config; APK packaging and runtime initialization on Android remain unverified.

### Environment side effects observed (outside repository, not modified by this agent except download/finalization in Gradle user-home dist)

- **Gradle user home (expected for recovery/bootstrap):** `%USERPROFILE%\.gradle\wrapper\dists\gradle-9.1.0-all\7wzd0jkjit61aq2p43wpjgij9\` now contains verified/extracted Gradle 9.1.0 distribution and `.ok` marker (documented above). Gradle caches/daemon/native directories were created/populated by `gradlew` execution (e.g. `%USERPROFILE%\.gradle\caches`, `%USERPROFILE%\.gradle\native`, daemon logs); **no Gradle/Flutter/pub caches or AVDs were deleted**.
- **Android SDK NDK (unintended, triggered during aborted `gradlew help` configuration):** AGP attempted auto-install of **NDK (Side by side) 28.2.13676358** (`android.ndkVersion` resolved from Flutter module). Current state appears **incomplete/partial** (read-only inspection): `%LOCALAPPDATA%\Android\Sdk\ndk\28.2.13676358\` exists with only `.installer\.installData` (172 bytes); no `source.properties`, no `ndk-build.cmd`, no `meta`. `%LOCALAPPDATA%\Android\Sdk\.temp\PackageOperation01\android-ndk-r28c-windows.zip` present (~1,721,224 bytes). Installation was not completed/verified by this task; **no SDK/NDK files were deleted or “repaired”**.

### AVD preservation

- `VittixWallet_M1_6_Source` and `VittixWallet_M1_6_Destination` **still exist and are listed** (`emulator -list-avds`). `Medium_Phone_API_37.0` unchanged. No AVDs booted, modified, or deleted. No emulator/ADB device sessions.

### Documentation

- Updated (unstaged, uncommitted): `docs/architecture/M1_MILESTONE_STATUS.md` — appended **“M1.6-E Phase 1A2 — Gradle bootstrap recovery and APK build (2026-11-12)”**. Phase 1 and Phase 1A reports preserved in full. Normative security contract unchanged. Eight deferred M1.4A technical-debt entries (`TD-M1-4A-01`…`TD-M1-4A-08`) remain **DEFERRED** and unmodified.

### Remaining limitations and next recommended phase

- `gradlew help` and debug APK build remain incomplete; APK/SQLCipher packaging/runtime validation not performed.
- Committed `org.gradle.jvmargs=-Xmx8G` is unsafe for reliable Gradle execution on this 8 GB host; process-level `GRADLE_OPTS` did not override the forked daemon heap in the observed `--no-daemon` run. A safe, effective temporary daemon-memory override strategy (or an owner-approved configuration change) is required for further Gradle diagnostics/builds.
- NDK 28.2.13676358 is in a partial/incomplete install state in the Android SDK after the aborted Gradle configuration; completion/verification is required before builds that depend on it.
- Kotlin 2.3.20 vs AGP 9.0.1 practical compatibility and JBR 25.0.4 suitability for a full Android build remain unverified (no blocking error observed yet).
- **Do not begin M1.6-E Phase 1B.** Next recommended step (owner review/approval required): stabilize environment (free RAM), resolve NDK 28.2.13676358 to a complete verified state via approved means, establish an effective temporary daemon JVM memory limit compatible with this host without editing committed config, then rerun `gradlew --version`, `gradlew help --stacktrace --info --no-daemon`, and a single controlled `flutter build apk --debug -v` sequentially with full logs. After a verified APK exists, proceed to Phase 1B (sequential AVD boot/install/launch/SQLCipher runtime checks) under separate authorization. If JBR 25.0.4 proves incompatible during a full build, provision/select an owner-approved compatible JDK (none currently installed).

---

## M1.6-E Phase 1A3 — NDK repair and Gradle memory-controlled validation (2026-11-12)

**Status:** **BLOCKED** (NDK 28.2.13676358 could not be repaired/verified via official SDK Manager in this environment; controlled Gradle validation not executed because preconditions were not met).

**Scope executed:** initial integrity/resource/SDK inspection, exact NDK version confirmation, official `sdkmanager` repair attempt and verification checks, Gradle daemon memory-override mechanism investigation (no undocumented retries, no project/config changes), and documentation. **No** `gradlew --version` / `gradlew help` / `flutter build apk --debug` executed in this phase. **No** emulators booted. **No** application source, dependencies, lockfiles, Gradle scripts/committed properties/wrapper, manifests, SQLCipher integration, crypto, schema/migrations, CI, caches, or AVDs modified or deleted. **No** manual deletion of partial NDK files or SDK `.temp` directories. **No** files staged/committed.

### Repository integrity (Phase 1A3)

- Branch: `master` (tracking `origin/master`, local ahead 1).
- HEAD: `73c035ddce674c6b3490956865c3142d7fa4c7a6` (`73c035d feat(backup): close M1.0-M1.4A portable backup and recovery`) — **unchanged**.
- Working tree (start/end): `M docs/architecture/M1_MILESTONE_STATUS.md` only (existing Phase 1, 1A, 1A2 reports **preserved**; Phase 1A3 section appended, unstaged/uncommitted). No staged changes.
- No unexpected source/config changes found.

### Initial inspection (evidence)

| Item | Observed |
|---|---|
| Android SDK | `C:\Users\Admin\AppData\Local\Android\Sdk` |
| SDK Manager | `cmdline-tools\latest\bin\sdkmanager.bat` present (CLI `1.1.16717390` / Android CLI, deprecation notices observed); used with bundled JBR `C:\Program Files\Android\Android Studio\jbr` (Java 25.0.4) |
| NDK 28.2.13676358 (initial) | `%LOCALAPPDATA%\Android\Sdk\ndk\28.2.13676358\` contains only `.installer\.installData` (172 bytes). Missing `source.properties`, `ndk-build.cmd`, `meta`/toolchains. `sdkmanager --list_installed`: `ndk/28.2.13676358  unknown -> 28.2.13676358  NDK (Side by side) 28.2.13676358` (incomplete state). |
| SDK `.temp` (initial) | `%LOCALAPPDATA%\Android\Sdk\.temp\PackageOperation01\android-ndk-r28c-windows.zip` (~1,721,224 bytes, partial artifact). Not deleted/modified. |
| Gradle distribution | `...\gradle\wrapper\dists\gradle-9.1.0-all\7wzd0jkjit61aq2p43wpjgij9\` complete/verified/extracted from Phase 1A2 (`gradle-9.1.0-all.zip` 232,491,070 bytes + `gradle-9.1.0\`, `.ok`, `.lck` present). |
| Running processes (inspection points) | No `java/javaw/gradle/dart/flutter` build processes running at inspection snapshots. |
| Host resources (snapshots) | Windows 11 Pro 10.0.26100, 8,079 MB RAM. Free/used varied (~770 MB free / 7,308 MB used before repair attempt; ~2,617–2,817 MB free after attempt ended). Disk C free ~126.9–128.5 GB observed. |
| AVDs (preserved) | `Medium_Phone_API_37.0`, `VittixWallet_M1_6_Source`, `VittixWallet_M1_6_Destination` listed; `adb devices -l` empty; no emulator processes. Not booted/modified/deleted. |

**Exact NDK version requested by project:** **28.2.13676358** (Flutter toolchain default `ndkVersion = "28.2.13676358"` in `C:\Users\Admin\flutter\packages\flutter_tools\gradle\src\main\kotlin\FlutterExtension.kt`; `android/app/build.gradle.kts` does not override `ndkVersion`). Gradle/AGP previously attempted install of `NDK (Side by side) 28.2.13676358` (Phase 1A2 evidence).

### NDK repair attempt and verification

- **Method (official SDK Manager only):** per-process `JAVA_HOME`/PATH set to bundled JBR; ran `sdkmanager.bat --install "ndk;28.2.13676358"` with license confirmations piped (`y`), single foreground-equivalent attempt. Log: `%TEMP%\vittix_m16_phase1a3_ndk_repair.log`.
- **Observed result:** `Package ndk not found.` / `Package 28.2.13676358 not found.`; log marker `===EXIT=0 ELAPSED_MS=3937===` (tool reported not found despite process exit code). No repair/install completed.
- **Package metadata checks:** `sdkmanager --list_installed` still reports `ndk/28.2.13676358  unknown -> 28.2.13676358` (unchanged). `sdkmanager --list` available-package query showed **no `ndk;28.2.13676358`** (and no `ndk;*` matches in the filtered available results captured), so this SDK Manager/cmdline-tools instance cannot locate the exact package in its available repository index.
- **Post-attempt state (unchanged):** NDK directory still contains only `.installer\.installData` (172 bytes); no `source.properties`, no `ndk-build.cmd`, no `meta`/toolchains. SDK `.temp\PackageOperation01\android-ndk-r28c-windows.zip` unchanged. **NDK 28.2.13676358 not verified/installed.**
- **Safety actions:** did **not** manually delete partial NDK installation, did **not** delete SDK temp directories or other NDK versions, did **not** install unrelated SDK packages. Because safe automated repair via official SDK Manager is not possible in this state and manual cleanup requires approval, repair is **blocked pending owner approval** (e.g. approved manual cleanup/reinstall path, provision of the exact NDK package via approved means, or cmdline-tools/SDK index remediation) before any destructive/manual SDK changes.

### Gradle daemon memory control (investigation)

- **Prior evidence (Phase 1A2):** `gradlew help --stacktrace --info --no-daemon` forked a single-use daemon with committed args `-Xmx8G -XX:MaxMetaspaceSize=4G -XX:ReservedCodeCacheSize=512m` despite process-level `GRADLE_OPTS="-Xmx2048m -XX:MaxMetaspaceSize=512m -XX:ReservedCodeCacheSize=256m"`; temporary override was ineffective for daemon JVM.
- **Documented mechanism to use (target):** command-line Gradle/system property override for daemon JVM args, e.g. `-Dorg.gradle.jvmargs="-Xmx2048m -XX:MaxMetaspaceSize=512m -XX:ReservedCodeCacheSize=256m"` (process-local, without editing `android/gradle.properties`). **Not assumed to work** for this environment.
- **Verification status:** **NOT VERIFIED in Phase 1A3.** Verifying the actual forked daemon command line/logs requires running a Gradle invocation that forks a daemon for this project; project-configuring tasks (e.g. `help`) previously triggered `:app` configuration and AGP NDK provisioning against the still-incomplete NDK 28.2.13676358, creating SDK side effects and high memory risk on this 8 GB host. Per preconditions, controlled Gradle validation was **not** run after NDK verification/memory-control verification failed. No repeated undocumented combinations attempted; no project configuration modified.
- **Actual daemon JVM arguments (this phase):** **none observed** (no daemon-forking Gradle run executed in Phase 1A3).

### Controlled Gradle validation (Phase 4)

- **`.\gradlew.bat --version`:** **NOT EXECUTED** in Phase 1A3 (preconditions not satisfied: NDK not verified; daemon memory-control effectiveness not verified). Phase 1A2 result remains the last known: **exit 0** on JBR 25.0.4 with Gradle 9.1.0 (see Phase 1A2).
- **`.\gradlew.bat help --stacktrace --no-daemon`:** **NOT EXECUTED** in Phase 1A3 (blocked by incomplete/unverified NDK and unverified daemon memory control; prior `help` attempt also hit NDK auto-install path and critical memory pressure). No `--info` run attempted.

### Kotlin / AGP compatibility (Phase 5)

- Versions remain frozen: Gradle 9.1.0, AGP 9.0.1, Kotlin Gradle Plugin 2.3.20, JBR 25.0.4 (Gradle 9.1.0 ran on Java 25 in Phase 1A2; AGP 9.0.1 requires JDK 17+; Kotlin 2.3.20 documented support matrix ends at AGP 9.0.0).
- **No new compatibility error/warning evidence produced** in Phase 1A3 (no project configuration/build run completed). Practical compatibility of Kotlin 2.3.20 with AGP 9.0.1 and full project configuration on this toolchain remains **unverified** (no blocking failure demonstrated here).

### Flutter APK build (Phase 6)

- **NOT AUTHORIZED / NOT EXECUTED.** `flutter build apk --debug` was not run. No APK produced; APK size/SHA-256 and SQLCipher packaging inspection remain N/A/not performed.

### Environmental changes outside repository

- **`%TEMP%\vittix_m16_phase1a3_ndk_repair.log`** created (sdkmanager repair attempt output).
- **NDK/SDK temp/Gradle caches/AVDs:** no intentional modifications by this phase (NDK dir and SDK `.temp` contents observed unchanged after failed repair attempt; no cache/AVD deletions). Prior Phase 1A2 side effects (extracted Gradle 9.1.0 distribution, Gradle caches/daemon/native dirs, partial/incomplete NDK 28.2.13676358 state) remain as previously documented.

### Remaining limitations and recommended next action

- **Primary blocker:** NDK 28.2.13676358 is still incomplete and **cannot be repaired by `sdkmanager` in this environment** (`Package ndk not found` / exact package not present in available index; installed entry remains `unknown`), and manual cleanup/reprovision requires **owner approval**.
- **Secondary blocker:** effective daemon JVM memory bounding for this project is **not yet verified** (`-Dorg.gradle.jvmargs=...` is the documented mechanism to validate, but verification requires a safe daemon-forking Gradle run which is currently preconditioned on NDK readiness and host memory stability). Committed `org.gradle.jvmargs=-Xmx8G` remains unsuitable for 8 GB host.
- **Do not begin M1.6-E Phase 1A4 / APK build / emulator testing.** Next steps (owner review/approval required): (1) approve and perform a safe, official resolution for NDK 28.2.13676358 (repair/reinstall via supported SDK tooling/index or approved manual provisioning/cleanup), then verify `source.properties`, `ndk-build.cmd`, toolchains/meta, and `sdkmanager --list_installed`; (2) in a low-memory session, validate `-Dorg.gradle.jvmargs="-Xmx2048m -XX:MaxMetaspaceSize=512m -XX:ReservedCodeCacheSize=256m"` (or equivalent approved per-run mechanism) by confirming **actual forked daemon JVM arguments** in logs/output; (3) rerun `gradlew --version` and `gradlew help --stacktrace --no-daemon` sequentially with captured logs and RAM monitoring (stop if free RAM < ~700 MB); (4) only after PASS/approved readiness, proceed to Phase 1A4 for controlled debug APK build and SQLCipher packaging inspection, then Phase 1B sequential emulator validation. No project/dependency/Gradle-config/crypto/schema changes authorized.
