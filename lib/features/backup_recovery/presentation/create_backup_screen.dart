/// Guided backup creation flow.
library;

///
/// Passwords are passed through exactly as the user types them — no trimming,
/// no normalization, no transformation. The same value is used at both entries
/// for confirmation, then forwarded unchanged to the backup service.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:vittix_wallet/core/providers/database_provider.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_providers.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_state.dart';

class CreateBackupScreen extends ConsumerStatefulWidget {
  const CreateBackupScreen({super.key});

  @override
  ConsumerState<CreateBackupScreen> createState() => _CreateBackupScreenState();
}

class _CreateBackupScreenState extends ConsumerState<CreateBackupScreen> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscurePassword = true;
  bool _showConfirm = false;
  bool _hasMismatch = false;
  String? _statusMessage;
  bool _creating = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _toggleShowConfirm() {
    setState(() => _showConfirm = !_showConfirm);
  }

  void _clearMismatch() {
    if (mounted) setState(() => _hasMismatch = false);
  }

  Future<void> _doBackup() async {
    setState(() {
      _creating = true;
      _statusMessage = null;
      _hasMismatch = false;
    });

    // Verify match before proceeding.
    if (_showConfirm && _confirmController.text != _passwordController.text) {
      setState(() {
        _creating = false;
        _hasMismatch = true;
        _statusMessage = null;
      });
      return;
    }

    final password = _passwordController.text;
    try {
      final tempDir = await getTemporaryDirectory();
      final timestamp = DateTime.now().toIso8601String().replaceAll(
        RegExp(r'[^\d]'),
        '',
      );
      final path = p.join(tempDir.path, 'vittix_backup_$timestamp.enc');

      final controller = ref.read(backupRecoveryControllerProvider);
      final schemaVersion = ref.read(databaseProvider).schemaVersion;

      final result = await controller.createPortableBackup(
        destinationPath: path,
        password: password,
        currentSchemaVersion: schemaVersion,
      );

      if (!mounted) return;

      setState(() => _creating = false);

      if (result is CreateSuccess) {
        // Share the encrypted backup file via the platform document provider.
        // A share-sheet failure must not be reported as a backup failure: the
        // encrypted artifact is already published on disk at this point.
        final file = File(result.file.path);
        if (await file.exists()) {
          try {
            await SharePlus.instance.share(
              ShareParams(files: [XFile(file.path)]),
            );
          } on Object catch (_) {
            // The artifact remains available in the temporary directory even
            // when sharing is declined or fails.
          }
        }
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } else {
        setState(() => _statusMessage = (result as CreateFailure).message);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _statusMessage = 'Backup failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Create Encrypted Backup')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Informational card
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'This creates a portable encrypted backup that can be restored on any device using your password.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 16),

            // Password input
            TextField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              onChanged: (_) => _clearMismatch(),
            ),
            const SizedBox(height: 12),

            // Confirm password (shown when user has typed anything)
            if (_showConfirm || _hasMismatch) ...[
              TextField(
                controller: _confirmController,
                obscureText: _obscurePassword,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Confirm password',
                  border: const OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.redAccent),
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                onChanged: (_) {
                  final mismatch =
                      _confirmController.text.isNotEmpty &&
                      _confirmController.text != _passwordController.text;
                  setState(() => _hasMismatch = mismatch);
                },
              ),
              if (_hasMismatch) ...[
                const SizedBox(height: 4),
                Text(
                  'Passwords do not match.',
                  style: TextStyle(color: colors.error, fontSize: 12),
                ),
              ],
            ],
            if (!_showConfirm && !_hasMismatch) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _toggleShowConfirm,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Confirm password'),
              ),
            ],
            const SizedBox(height: 24),

            // Submit button
            FilledButton.icon(
              onPressed: _creating ? null : _doBackup,
              icon: _creating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.backup_outlined),
              label: const Text('Create backup'),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(_statusMessage!, style: TextStyle(color: colors.error)),
            ],
          ],
        ),
      ),
    );
  }
}
