/// Restore flow: file selection → format detection → metadata preview →
library;

/// confirmation → progress → result.
///
/// All decryption, validation and SQLCipher conversion are delegated to the
/// existing services. This screen never exposes internal paths or raw crypto details.

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:vittix_wallet/core/database/app_database.dart' hide Column;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_providers.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_state.dart';

class RestoreBackupScreen extends ConsumerStatefulWidget {
  const RestoreBackupScreen({super.key});

  @override
  ConsumerState<RestoreBackupScreen> createState() =>
      _RestoreBackupScreenState();
}

class _RestoreBackupScreenState extends ConsumerState<RestoreBackupScreen> {
  String? _selectedPath;
  String? _formatLabel;
  String? _unverifiedPayloadType;
  bool _busy = false;
  RestoreProgressStage? _stage;
  String? _errorMessage;

  // Password entry state
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  // Confirmation state
  bool _showConfirmation = false;

  // Recovery-required state
  bool _needsRecovery = false;

  Future<void> _pickFile() async {
    setState(() {
      _selectedPath = null;
      _formatLabel = null;
      _unverifiedPayloadType = null;
      _errorMessage = null;
    });
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(type: FileType.any);
    } on Object catch (e) {
      // A platform picker failure (e.g. missing permission) must not crash
      // the flow; report it in the same place other restore errors appear.
      if (!mounted) return;
      setState(() => _errorMessage = 'Cannot open file picker: $e');
      return;
    }
    if (!mounted) return;
    final path = result?.files.single.path;
    if (path == null) return;

    setState(() => _selectedPath = path);
    await _detectFormat(File(path));
  }

  Future<void> _detectFormat(File file) async {
    try {
      // 16 bytes so the plaintext SQLite-header check below is reachable;
      // magic-prefix checks only need the first 10.
      final head = await file.openRead(0, 16).first;
      final isV2Magic = BackupContainerCodec.startsWithMagic(
        head,
        utf8.encode('VITTIXENC2'),
      );
      final isEncrypted = BackupService.isEncryptedFile(file);

      setState(() {
        _formatLabel = isV2Magic
            ? 'VITTIXENC2'
            : (isEncrypted ? 'VITTIXENC1' : 'Unknown');
        _unverifiedPayloadType = null;
        _errorMessage = null;

        if (isV2Magic) {
          // Try to decrypt just enough to read manifest without full decode.
          // We do a lightweight pass here; full decode happens on confirm.
          try {
            // We'll defer full metadata display until password + confirm,
            // but show that it's V2 Portable vs device-bound at preview time.
            // Actually we can't determine portable vs device-bound without
            // decrypting → show generic V2 message pending auth.
            _unverifiedPayloadType = 'V2 (password required)';
          } on Object {
            _unverifiedPayloadType = 'V2 (authentication required)';
          }
        } else if (isEncrypted) {
          _unverifiedPayloadType = 'Device-bound backup';
        } else {
          // Plaintext: can detect payload type from SQLite header
          if (head.length >= 16 &&
              String.fromCharCodes(head.sublist(0, 16)).startsWith('SQLite')) {
            _unverifiedPayloadType = 'Plain SQLite';
          }
        }

        // If encrypted, ask for password now for confirmation flow.
        if (isEncrypted || isV2Magic) {
          _askPasswordAndConfirm();
        } else {
          _showConfirmation = true;
        }
      });
    } on FileSystemException catch (e) {
      setState(() => _errorMessage = 'Cannot read file: ${e.message}');
    } on FormatException catch (e) {
      setState(() => _errorMessage = 'Malformed file: ${e.message}');
    }
  }

  void _askPasswordAndConfirm() {
    // A previous attempt's password must not linger in the field: the
    // controller outlives the dialog (it is a screen state field), so
    // without an explicit clear each retry would silently retype on top of
    // the old value and send the concatenation to the restore pipeline.
    _passwordController.clear();
    showDialog<String>(
      context: context,
      // StatefulBuilder so the visibility toggle rebuilds the dialog itself;
      // the screen's setState does not rebuild this modal route.
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Backup passphrase'),
          content: TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () =>
                    setDialogState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(_passwordController.text),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    ).then((pw) {
      if (!mounted || pw == null) return;
      _performRestore(pw);
    });
  }

  Future<void> _performRestore(String password) async {
    final path = _selectedPath;
    if (path == null) return;

    setState(() {
      _busy = true;
      _showConfirmation = false;
      _errorMessage = null;
      _needsRecovery = false;
      _stage = RestoreProgressStage.preparing;
    });

    final liveDbFile = File(
      p.join(
        (await getApplicationDocumentsDirectory()).path,
        kDatabaseFileName,
      ),
    );

    try {
      final controller = ref.read(backupRecoveryControllerProvider);
      final schemaVersion = ref.read(databaseProvider).schemaVersion;
      // Await the key provider instead of reading its current AsyncValue:
      // it is lazy, and valueOrNull here raced its first computation — a
      // cold restore would silently run without the destination key, skip
      // the SQLCipher conversion, and then fail the reopen proof.
      final dbKey = await ref.read(databaseKeyProvider.future);

      final result = await controller.restoreFromBackup(
        backupFile: File(path),
        liveDbFile: liveDbFile,
        password: password,
        destinationKey: dbKey,
        currentSchemaVersion: schemaVersion,
      );

      if (!mounted) return;

      // Map the result to stages/messages through the coordinator pipeline.
      switch (result) {
        case RestoreSuccess():
          setState(() {
            _busy = false;
            _stage = RestoreProgressStage.cleaningUp;
            // Invalidate all database providers so restored data is visible.
            ref.invalidate(databaseProvider);
            ref.invalidate(databaseOpenPlanProvider);
          });
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (!mounted) return;
          setState(() {
            _errorMessage = 'Database restored successfully.';
            _needsRecovery = false;
          });
          await Future<void>.delayed(const Duration(seconds: 2));
          if (!mounted) return;
          Navigator.of(context).pop(true);

        case RollbackRecovered():
          setState(() {
            _busy = false;
            _errorMessage =
                'Restore could not complete, but your previous wallet was safely recovered.';
            _needsRecovery = false;
          });

        case RollbackFailed():
          setState(() {
            _busy = false;
            _errorMessage =
                'Restore failed and the previous wallet could not be verified.\nPlease recover from an external backup manually.';
            _needsRecovery = true;
          });

        case RestoreFailure(:final message):
          setState(() {
            _busy = false;
            _errorMessage = message;
            _needsRecovery = false;
          });
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorMessage = 'Restore failed: $e';
        _needsRecovery = false;
      });
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Restore Backup')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // File selection
            if (!_busy && !(_errorMessage != null && _needsRecovery)) ...[
              OutlinedButton.icon(
                onPressed: _pickFile,
                icon: const Icon(Icons.file_copy_outlined),
                label: const Text('Select backup file'),
              ),
              if (_selectedPath != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(
                      alpha: 0.4,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Format: ${_formatLabel ?? "Detecting…"}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (_unverifiedPayloadType != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Type: $_unverifiedPayloadType',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],

            // Confirmation (for unencrypted backups where no password dialog appeared)
            if (_showConfirmation) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This will replace the current application database.',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: colors.onErrorContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Current data may be lost if not backed up first. '
                      'The backup file will be validated before replacement.',
                      style: TextStyle(
                        color: colors.onErrorContainer.withValues(alpha: 0.9),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: () {
                            setState(() => _showConfirmation = false);
                          },
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => _askPasswordAndConfirm(),
                          child: const Text('Restore'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],

            // Progress indicator
            if (_busy) ...[
              const SizedBox(height: 24),
              Center(
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(
                      _stage?.userMessage ?? 'Processing…',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],

            // Error messages
            if (_errorMessage != null && _needsRecovery) ...[
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.orange.shade100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recovery required',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.orange.shade900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _errorMessage!,
                      style: TextStyle(color: Colors.orange.shade900),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your previous database was preserved on disk. '
                      'You can attempt another restore using this screen.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.orange.shade700,
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (_errorMessage != null) ...[
              const SizedBox(height: 24),
              Text(_errorMessage!, style: TextStyle(color: colors.error)),
              if (_errorMessage!.contains('cannot be proved')) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Return to app'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
