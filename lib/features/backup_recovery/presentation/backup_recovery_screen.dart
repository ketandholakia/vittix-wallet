import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/create_backup_screen.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/restore_backup_screen.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/verify_backup_screen.dart';
import 'package:vittix_wallet/features/settings/presentation/auto_backup_screen.dart';

/// The Backup & Recovery entry point displayed in the settings section.
class BackupRecoveryScreen extends ConsumerStatefulWidget {
  const BackupRecoveryScreen({super.key});

  @override
  ConsumerState<BackupRecoveryScreen> createState() =>
      _BackupRecoveryScreenState();
}

class _BackupRecoveryScreenState extends ConsumerState<BackupRecoveryScreen> {
  String? _lastResult;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & Recovery')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // --- Section 1: Backup status ---
          Text('Recent backup', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          _SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _lastResult ?? 'No backup created yet.',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // --- Section 2: Create portable encrypted backup ---
          Text('Create backup', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          _SectionCard(
            child: ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('Create encrypted backup'),
              subtitle: const Text(
                'Portable VITTIXENC2 backup with a password you choose.',
              ),
              onTap: () async {
                final result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => const CreateBackupScreen(),
                  ),
                );
                if (result == true && mounted) {
                  setState(() {
                    _lastResult = 'Backup created successfully.';
                    _busy = false;
                  });
                }
              },
            ),
          ),
          const SizedBox(height: 20),

          // --- Section 3: Restore from backup ---
          Text('Restore backup', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          _SectionCard(
            child: ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('Restore from backup'),
              subtitle: const Text(
                'Import a previously created backup file. This replaces the current database.',
              ),
              onTap: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const RestoreBackupScreen(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // --- Section 3b: Verify backup without restoring ---
          Text('Verify backup', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          _SectionCard(
            child: ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('Verify backup integrity'),
              subtitle: const Text(
                'Check that a backup file is valid before restoring it.',
              ),
              onTap: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const VerifyBackupScreen(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // --- Section 4: Automatic backup ---
          Text('Automatic backup', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          _SectionCard(
            child: ListTile(
              leading: const Icon(Icons.autorenew),
              title: const Text('Automatic backup settings'),
              subtitle: const Text(
                'Configure when automatic backups are written.',
              ),
              onTap: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const AutoBackupScreen(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // --- Section 5: Recovery information ---
          Text('Recovery information', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Portable encrypted backups can be restored on another device or a fresh installation using the same password.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Text(
                  'Device-bound backups require the original device\u2019s database key. Existing VITTIXENC1 backups remain supported.',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (_lastResult != null && !_busy) ...[
            const SizedBox(height: 16),
            Text(
              _lastResult!,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      // ListTile paints its ripple on the nearest Material ancestor; without
      // this wrapper the framework asserts that ink splashes may be hidden.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
