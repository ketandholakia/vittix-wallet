import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/family/domain/wallet_permissions.dart';
import 'package:vittix_wallet/features/family/presentation/wallet_invitation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class WalletMembersScreen extends ConsumerWidget {
  const WalletMembersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membersAsync = ref.watch(currentWalletMembersProvider);
    final roleAsync = ref.watch(currentWalletRoleProvider);
    final permissions = ref.watch(walletPermissionServiceProvider);
    final canManage = permissions.canManageMembers(roleAsync.asData?.value);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Wallet members'),
        actions: [
          IconButton(
            tooltip: 'Invite member',
            onPressed: canManage
                ? () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const WalletInvitationScreen(),
                    ),
                  )
                : null,
            icon: const Icon(Icons.person_add),
          ),
        ],
      ),
      body: membersAsync.when(
        data: (members) {
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: members.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final member = members[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.person),
                  title: Text('Account ${member.accountId}'),
                  subtitle: Text('Joined ${member.joinedAt.toLocal()}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButton<WalletRole>(
                        value: member.role,
                        onChanged: canManage
                            ? (value) async {
                                if (value == null) return;
                                final walletId = ref.read(
                                  currentWalletIdProvider,
                                );
                                try {
                                  await ref
                                      .read(activeWalletDaoProvider)
                                      .updateMember(
                                        WalletMembersCompanion(
                                          id: Value(member.id),
                                          walletId: Value(walletId),
                                          accountId: Value(member.accountId),
                                          role: Value(value),
                                          joinedAt: Value(member.joinedAt),
                                          isActive: Value(member.isActive),
                                        ),
                                      );
                                  ref.invalidate(currentWalletMembersProvider);
                                } on LastOwnerException catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(e.message)),
                                    );
                                  }
                                }
                              }
                            : null,
                        items: WalletRole.values
                            .map(
                              (role) => DropdownMenuItem(
                                value: role,
                                child: Text(role.name.toUpperCase()),
                              ),
                            )
                            .toList(),
                      ),
                      IconButton(
                        onPressed:
                            canManage &&
                                permissions.canRemoveMembers(
                                  roleAsync.asData?.value,
                                )
                            ? () async {
                                final walletId = ref.read(
                                  currentWalletIdProvider,
                                );
                                try {
                                  await ref
                                      .read(activeWalletDaoProvider)
                                      .deactivateMember(
                                        walletId,
                                        member.accountId,
                                      );
                                  ref.invalidate(currentWalletMembersProvider);
                                } on LastOwnerException catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(e.message)),
                                    );
                                  }
                                }
                              }
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            Center(child: Text('Unable to load members: $error')),
      ),
    );
  }
}
