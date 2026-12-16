import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/database/app_database.dart' hide Column;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';

final actorChoicesProvider = StreamProvider<List<WalletMember>>((ref) {
  final db = ref.watch(databaseProvider);
  final walletId = ref.watch(currentWalletIdProvider);
  return (db.select(db.walletMembers)
        ..where((m) => m.walletId.equals(walletId) & m.isActive.equals(true)))
      .watch();
});

final actorNamesProvider = StreamProvider<Map<int, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .select(db.users)
      .watch()
      .map((users) => {for (final user in users) user.id: user.displayName});
});

final walletHasMembershipHistoryProvider = StreamProvider<bool>((ref) {
  final db = ref.watch(databaseProvider);
  final walletId = ref.watch(currentWalletIdProvider);
  return (db.select(db.walletMembers)
        ..where((m) => m.walletId.equals(walletId))
        ..limit(1))
      .watch()
      .map((members) => members.isNotEmpty);
});

Future<void> _setUpOwner(
  BuildContext context,
  WidgetRef ref,
  int walletId,
) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _OwnerSetupDialog(),
  );
  if (name == null ||
      !context.mounted ||
      ref.read(currentWalletIdProvider) != walletId) {
    return;
  }
  try {
    final member = await ref
        .read(databaseProvider)
        .walletDao
        .initializeLocalOwner(walletId: walletId, ownerName: name);
    if (!context.mounted || ref.read(currentWalletIdProvider) != walletId) {
      return;
    }
    await selectActiveActor(ref, member.id);
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not set up the owner: $error')),
      );
    }
  }
}

class _OwnerSetupDialog extends StatefulWidget {
  const _OwnerSetupDialog();

  @override
  State<_OwnerSetupDialog> createState() => _OwnerSetupDialogState();
}

class _OwnerSetupDialogState extends State<_OwnerSetupDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Set up owner for this wallet'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Your existing accounts and transactions will stay in this wallet. '
          'Confirm your name to manage it as a local owner.',
        ),
        TextField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Your name'),
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _name.text.trim()),
        child: const Text('Confirm owner setup'),
      ),
    ],
  );
}

/// Selection is local profile attribution, not remote authentication.
class ActiveActorPrompt extends ConsumerWidget {
  const ActiveActorPrompt({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actor = ref.watch(activeActorProvider).asData?.value;
    final names = ref.watch(actorNamesProvider).asData?.value ?? {};
    final choices = ref.watch(actorChoicesProvider).asData?.value ?? [];
    final walletId = ref.watch(currentWalletIdProvider);
    final hasHistory = ref
        .watch(walletHasMembershipHistoryProvider)
        .asData
        ?.value;
    final canSetUpOwner = walletId > 0 && hasHistory == false;
    return Column(
      children: [
        // The banner is only needed while no member is selected. Once one is
        // active, the dashboard header shows and changes it. The slot is kept
        // (as a SizedBox) so the child below is never remounted.
        if (actor != null)
          const SizedBox.shrink()
        else
          Material(
            child: SafeArea(
              bottom: false,
              child: ListTile(
                title: Text(
                  canSetUpOwner
                      ? 'Set up an owner for this wallet'
                      : 'Select who is using this wallet',
                ),
                subtitle: actor == null
                    ? Text(
                        walletId == 0
                            ? 'Create or select a wallet to continue.'
                            : hasHistory == true && choices.isEmpty
                            ? 'No active members. This wallet is read-only.'
                            : 'Your existing data is available. Select a local identity to make changes.',
                      )
                    : null,
                trailing: canSetUpOwner
                    ? TextButton(
                        onPressed: () => _setUpOwner(context, ref, walletId),
                        child: const Text('Set up owner'),
                      )
                    : DropdownButton<int>(
                        hint: const Text('Select member'),
                        value: choices.any((m) => m.id == actor?.id)
                            ? actor?.id
                            : null,
                        items: choices
                            .map(
                              (m) => DropdownMenuItem(
                                value: m.id,
                                child: Text(
                                  '${names[m.userId] ?? 'Local member ${m.id}'} (${m.role.name})',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (id) async {
                          if (id != null) await selectActiveActor(ref, id);
                        },
                      ),
              ),
            ),
          ),
        Expanded(child: child),
      ],
    );
  }
}
