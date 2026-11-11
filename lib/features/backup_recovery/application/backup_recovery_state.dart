/// UI-facing state values for the backup & recovery feature.
library;

import 'dart:io';

/// Result returned by [BackupRecoveryController.createPortableBackup].
sealed class CreateResult {
  const CreateResult();
}

class CreateSuccess extends CreateResult {
  const CreateSuccess(this.file, this.fileName, this.fileSize);
  final File file;
  final String fileName;
  final int fileSize;
}

class CreateFailure extends CreateResult {
  const CreateFailure(this.message);
  final String message;
}

/// Metadata about the most recent successful backup, if known.
final class LastBackupInfo {
  const LastBackupInfo({
    required this.fileName,
    required this.fileSize,
    required this.lastBackupTime,
    required this.backupFormat,
  });

  final String fileName;
  final int fileSize;
  final DateTime lastBackupTime;
  final String backupFormat;
}

/// State of an active restore operation.
enum RestoreProgressStage {
  preparing('Preparing restore'),
  detectingFormat('Checking backup format'),
  preparingCandidate('Preparing backup data'),
  validatingDatabase('Checking database integrity'),
  validatingFinancialIntegrity('Checking financial data'),
  convertingEncryption('Securing restored database'),
  closingLiveDatabase('Preparing current database'),
  staging('Preparing replacement'),
  replacing('Restoring database'),
  reopening('Reopening wallet'),
  cleaningUp('Finishing restore');

  const RestoreProgressStage(this.userMessage);
  final String userMessage;
}

sealed class RestoreResult {
  const RestoreResult();
}

class RestoreSuccess extends RestoreResult {
  const RestoreSuccess();
}

/// Indicates the previous database was safely recovered after a failed restore.
class RollbackRecovered extends RestoreResult {
  const RollbackRecovered();
}

/// The coordinator could not prove the previous database is usable.
class RollbackFailed extends RestoreResult {
  const RollbackFailed();
}

class RestoreFailure extends RestoreResult {
  const RestoreFailure(this.message);
  final String message;
}

/// Verification outcome for a selected backup file.
sealed class VerifyResult {
  const VerifyResult();
}

class VerifySuccess extends VerifyResult {
  const VerifySuccess(
    this.format,
    this.schemaVersion,
    this.payloadType,
    this.createdAt,
    this.warningMessages,
  );
  final String format;
  final int schemaVersion;
  final String payloadType;
  final String createdAt;

  /// Financial warnings (soft inconsistencies that do NOT block restoration).
  final List<String> warningMessages;
}

class VerifyFailure extends VerifyResult {
  const VerifyFailure(this.message);
  final String message;
}
