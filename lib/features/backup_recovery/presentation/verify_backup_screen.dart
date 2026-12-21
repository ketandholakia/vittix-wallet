/// Verify a backup file without replacing the live database.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_providers.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_state.dart';

class VerifyBackupScreen extends ConsumerStatefulWidget {
  const VerifyBackupScreen({super.key});

  @override
  ConsumerState<VerifyBackupScreen> createState() => _VerifyBackupScreenState();
}

class _VerifyBackupScreenState extends ConsumerState<VerifyBackupScreen> {
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _verifying = false;
  String? _resultMessage;
  List<String>? _warnings;
  String? _formatLabel;

  Future<void> _pickFile() async {
    setState(() {
      _resultMessage = null;
      _warnings = null;
      _formatLabel = null;
    });
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(type: FileType.any);
    } on Object catch (e) {
      // A platform picker failure must not crash the flow; report it in the
      // same place verification results appear.
      if (!mounted) return;
      setState(() => _resultMessage = 'Cannot open file picker: $e');
      return;
    }
    if (!mounted) return;
    final path = result?.files.single.path;
    if (path == null) return;

    setState(() {
      // Show format label from header detection.
      final file = File(path);
      BackupContainerCodec.startsWithMagic(
            file.openSync().readSync(10),
            utf8.encode('VITTIXENC2'),
          )
          ? (_formatLabel = 'VITTIXENC2')
          : (BackupService.isEncryptedFile(file)
                ? (_formatLabel = 'VITTIXENC1')
                : (_formatLabel = 'Unknown'));
    });
    // Ask password for encrypted or V2 files.
    if (_formatLabel != 'Unknown') {
      // Fire-and-forget: dialog manages its own state internally.
      _askPasswordForVerification(path);
    } else {
      // Fire-and-forget; _startVerification manages its own mounted checks.
      unawaited(_startVerification(path, ''));
    }
  }

  /// Starts verification in the background; manages its own mounted checks.
  Future<void> _startVerification(String path, String password) async {
    // Guard against duplicate submissions: the pick button is disabled
    // while a verification is in flight.
    if (mounted) setState(() => _verifying = true);
    final controller = ref.read(backupRecoveryControllerProvider);
    final schemaVersion = ref.read(databaseProvider).schemaVersion;
    try {
      final result = await controller.verifyBackup(
        backupFile: File(path),
        password: password.isEmpty ? null : password,
        currentSchemaVersion: schemaVersion,
      );
      if (!mounted) return;
      switch (result) {
        case VerifySuccess(
          :final format,
          :final schemaVersion,
          :final payloadType,
          :final createdAt,
          :final warningMessages,
        ):
          setState(() {
            _verifying = false;
            _resultMessage =
                'Backup is valid.\nFormat: $format\nSchema: v$schemaVersion\nPayload: $payloadType\nCreated: $createdAt';
            _warnings = warningMessages;
          });

        case VerifyFailure(:final message):
          setState(() {
            _verifying = false;
            _resultMessage = 'Verification failed: $message';
            _warnings = null;
          });
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _resultMessage = 'Verification error: $e';
      });
    }
  }

  void _askPasswordForVerification(String path) {
    // Clear any password left by a previous attempt: the controller outlives
    // this dialog, and a stale value would be sent to the verification
    // pipeline concatenated with whatever is typed next.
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
              child: const Text('Verify'),
            ),
          ],
        ),
      ),
    ).then((pw) {
      if (!mounted || pw == null) return;
      _startVerification(path, pw);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Verify Backup')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: _verifying ? null : _pickFile,
              icon: const Icon(Icons.security_outlined),
              label: const Text('Select backup to verify'),
            ),
            if (_verifying) ...[
              const SizedBox(height: 24),
              const Center(child: CircularProgressIndicator()),
            ],
            if (_resultMessage != null) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _warnings != null && _warnings!.isNotEmpty
                      ? Colors.amber.shade50
                      : _resultMessage!.contains('failed')
                      ? colors.errorContainer
                      : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _resultMessage!,
                      style: TextStyle(
                        color: _warnings != null && _warnings!.isNotEmpty
                            ? Colors.amber.shade900
                            : _resultMessage!.contains('failed')
                            ? colors.onErrorContainer
                            : Colors.green.shade900,
                      ),
                    ),
                    if (_warnings != null && _warnings!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Warnings: ${_warnings!.join("; ")}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.amber.shade800,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
