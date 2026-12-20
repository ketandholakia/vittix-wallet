import 'dart:io';

import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/core/utils/app_logger.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Thrown when an automatic backup cannot be produced. The caller (startup job
/// log or the Auto Backup screen) reports the message; a failed backup must
/// never look like a skipped one.
class AutoBackupException implements Exception {
  const AutoBackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Read access to the stored auto-backup passphrase. Injectable so tests can
/// run without platform secure storage.
typedef PassphraseReader = Future<String?> Function();

/// User preferences for automatic backups.
class AutoBackupSettings {
  const AutoBackupSettings({
    this.enabled = false,
    this.intervalDays = 7,
    this.directoryPath,
    this.encrypt = false,
  });

  final bool enabled;

  /// How often a backup is written, in days.
  final int intervalDays;

  /// Folder the backups are written to. Null until the user picks one.
  final String? directoryPath;

  /// Whether backups are wrapped in the encrypted container.
  final bool encrypt;

  static const _enabledKey = 'auto_backup_enabled';
  static const _intervalKey = 'auto_backup_interval_days';
  static const _directoryKey = 'auto_backup_directory';
  static const _encryptKey = 'auto_backup_encrypt';

  static AutoBackupSettings load(SharedPreferences prefs) => AutoBackupSettings(
    enabled: prefs.getBool(_enabledKey) ?? false,
    intervalDays: prefs.getInt(_intervalKey) ?? 7,
    directoryPath: prefs.getString(_directoryKey),
    encrypt: prefs.getBool(_encryptKey) ?? false,
  );

  Future<void> save(SharedPreferences prefs) async {
    await prefs.setBool(_enabledKey, enabled);
    await prefs.setInt(_intervalKey, intervalDays);
    await prefs.setBool(_encryptKey, encrypt);
    final dir = directoryPath;
    if (dir == null || dir.isEmpty) {
      await prefs.remove(_directoryKey);
    } else {
      await prefs.setString(_directoryKey, dir);
    }
  }

  AutoBackupSettings copyWith({
    bool? enabled,
    int? intervalDays,
    String? directoryPath,
    bool? encrypt,
  }) {
    return AutoBackupSettings(
      enabled: enabled ?? this.enabled,
      intervalDays: intervalDays ?? this.intervalDays,
      directoryPath: directoryPath ?? this.directoryPath,
      encrypt: encrypt ?? this.encrypt,
    );
  }
}

/// Writes periodic backups into a user-chosen folder.
///
/// This runs when the app starts (there is no WorkManager dependency), which is
/// the pragmatic equivalent of a scheduled job: a backup is written at most
/// once per [AutoBackupSettings.intervalDays]. Older backups beyond
/// [keepCount] are pruned so the folder does not grow without bound.
class AutoBackupService {
  AutoBackupService(this._backupService, {PassphraseReader? passphraseReader})
    : _passphraseReader = passphraseReader ?? _secureStoragePassphraseReader;

  static const _lastRunKey = 'auto_backup_last_run';
  static const _passphraseKey = 'auto_backup_passphrase';

  /// Number of backup files kept in the target folder.
  static const keepCount = 5;

  /// Matches only fully published backup files. Staging artifacts use
  /// `expense_backup_….tmp-<random>` names and MUST never be counted by
  /// retention pruning.
  static final RegExp _publishedBackupPattern = RegExp(
    r'^expense_backup_\d{8}_\d{6}\.db(\.enc)?$',
  );

  final BackupService _backupService;
  final PassphraseReader _passphraseReader;

  static Future<void> setPassphrase(String passphrase) =>
      const FlutterSecureStorage().write(
        key: _passphraseKey,
        value: passphrase,
      );

  static Future<String?> _secureStoragePassphraseReader() =>
      const FlutterSecureStorage().read(key: _passphraseKey);

  Future<String?> readPassphrase() => _passphraseReader();

  /// Creates a backup when one is due. Returns the file written, or null when
  /// nothing was due / the configuration is incomplete.
  Future<File?> runIfDue({
    required AutoBackupSettings settings,
    required SharedPreferences prefs,
    DateTime? now,
  }) async {
    if (!settings.enabled) return null;
    final dirPath = settings.directoryPath;
    if (dirPath == null || dirPath.isEmpty) return null;

    final at = now ?? DateTime.now();
    final lastRun = prefs.getInt(_lastRunKey);
    if (lastRun != null) {
      final last = DateTime.fromMillisecondsSinceEpoch(lastRun);
      if (at.difference(last).inDays < settings.intervalDays) return null;
    }

    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final name = BackupService.timestampedBackupName(at);
    final File file;
    if (settings.encrypt) {
      final passphrase = await readPassphrase();
      if (passphrase == null || passphrase.isEmpty) {
        // A configured-but-unusable encrypted backup must be reported, not
        // silently skipped: the user believes they have backups that do not
        // exist.
        throw const AutoBackupException(
          'Automatic encrypted backup is on, but no passphrase is saved. '
          'Open Automatic Backup settings and save one.',
        );
      }
      file = await _backupService.createEncryptedSnapshot(
        p.join(dir.path, '$name.enc'),
        passphrase,
      );
    } else {
      file = await _backupService.createSnapshot(p.join(dir.path, name));
    }

    await prefs.setInt(_lastRunKey, at.millisecondsSinceEpoch);
    await _cleanupAbandonedTemporaries(dir);
    await _prune(dir);
    return file;
  }

  /// Deletes leftover staging files from interrupted earlier runs.
  ///
  /// Staged artifacts use names like `expense_backup_….tmp-<random>`; they are
  /// never counted as backups and are removed best-effort here. Deletion
  /// failures are logged and never fail the backup.
  Future<void> _cleanupAbandonedTemporaries(Directory dir) async {
    for (final entry in dir.listSync()) {
      if (entry is! File) continue;
      final name = p.basename(entry.path);
      if (name.startsWith('expense_backup_') && name.contains('.tmp')) {
        try {
          await entry.delete();
        } on FileSystemException catch (error) {
          AppLogger.warn(
            'Could not delete stale backup temp ${entry.path}',
            error,
          );
        }
      }
    }
  }

  /// Keeps only the [keepCount] most recent backups.
  Future<void> _prune(Directory dir) async {
    final backups =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => _publishedBackupPattern.hasMatch(p.basename(f.path)))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    while (backups.length > keepCount) {
      final oldest = backups.removeAt(0);
      try {
        await oldest.delete();
      } on FileSystemException catch (error) {
        // Best effort: a locked file should not fail the whole run.
        AppLogger.warn('Could not prune old backup ${oldest.path}', error);
      }
    }
  }
}
