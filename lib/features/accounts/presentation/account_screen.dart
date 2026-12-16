import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/accounts/presentation/account_form_dialog.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/core/providers/usecase_providers.dart';
import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/core/presentation/empty_state_widget.dart';
import 'package:vittix_wallet/core/presentation/reassign_delete_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the account list also shows archived accounts.
final showArchivedAccountsProvider = StateProvider<bool>((ref) => false);

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _showAddDialog(BuildContext context, WidgetRef ref) async {
    final account = await showAccountFormDialog(context, ref);
    if (account == null || !context.mounted) return;

    await ref.read(addAccountUseCaseProvider).call(account);
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Account "${account.name}" added')));
  }

  Future<void> _showEditDialog(
    BuildContext context,
    WidgetRef ref,
    Account account,
  ) async {
    final updated = await showAccountFormDialog(context, ref, account: account);
    if (updated == null || !context.mounted) return;

    await ref.read(updateAccountUseCaseProvider).call(updated);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Account "${updated.name}" updated')),
    );
  }

  Future<void> _showAdjustDialog(
    BuildContext context,
    WidgetRef ref,
    AccountWithBalance item,
  ) async {
    final currencyFormat = ref.read(currencyFormatProvider);
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Adjust balance'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Balance in the app: ${currencyFormat.format(item.balance)}',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(labelText: 'Actual balance'),
                validator: (value) =>
                    double.tryParse(value?.trim() ?? '') == null
                    ? 'Enter a number'
                    : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: noteController,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 8),
              Text(
                'A correcting entry is added. It does not count as income '
                'or spending.',
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: const Text('Adjust'),
          ),
        ],
      ),
    );

    final actual = double.tryParse(amountController.text.trim());
    final note = noteController.text;
    amountController.dispose();
    noteController.dispose();
    if (confirmed != true || actual == null || !context.mounted) return;

    try {
      final diff = await ref
          .read(adjustAccountBalanceUseCaseProvider)
          .call(
            item.account,
            currentBalance: item.balance,
            actualBalance: actual,
            note: note,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            diff == null
                ? 'Balance already matches.'
                : 'Balance adjusted by ${currencyFormat.format(diff)}',
          ),
        ),
      );
    } on Object catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not adjust balance: $error')),
      );
    }
  }

  Future<void> _toggleArchive(
    BuildContext context,
    WidgetRef ref,
    Account account,
  ) async {
    final archive = !account.isArchived;
    if (archive && account.isDefault) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Default accounts cannot be archived.')),
      );
      return;
    }
    try {
      await ref
          .read(setAccountArchivedUseCaseProvider)
          .call(account.id, archived: archive);
    } on Object catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update account: $error')),
      );
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          archive
              ? 'Account "${account.name}" archived'
              : 'Account "${account.name}" restored',
        ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    AccountWithBalance item,
    List<AccountWithBalance> allAccounts,
  ) async {
    if (item.account.isDefault) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Default accounts cannot be deleted.')),
      );
      return;
    }

    final repo = ref.read(accountRepositoryProvider);
    final txCount = await repo.countTransactionsForAccount(item.account.id);
    if (!context.mounted) return;

    // An account with history is deletable only if its transactions have
    // somewhere to go. Offer that target instead of refusing outright.
    if (txCount > 0) {
      final candidates = allAccounts
          .where((other) => other.account.id != item.account.id)
          .toList(growable: false);

      if (candidates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cannot delete "${item.account.name}" — it has $txCount '
              'transaction(s) and there is no other account to move them to.',
            ),
          ),
        );
        return;
      }

      final target = await showReassignDeleteDialog<AccountWithBalance>(
        context: context,
        title: 'Delete Account',
        sourceName: item.account.name,
        affectedCount: txCount,
        recordNoun: 'transaction',
        candidates: candidates,
        labelOf: (account) => account.account.name,
        subtitleOf: (account) => account.account.type.label,
        warning:
            'Transactions keep their amounts, dates and categories. '
            'This cannot be undone.',
      );
      if (target == null || !context.mounted) return;

      try {
        final moved = await repo.reassignAndDeleteAccount(
          item.account.id,
          target.account.id,
        );
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              moved == 1
                  ? 'Account "${item.account.name}" deleted, 1 transaction moved to "${target.account.name}"'
                  : 'Account "${item.account.name}" deleted, $moved transactions moved to "${target.account.name}"',
            ),
          ),
        );
      } on Object catch (error) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete account: $error')),
        );
      }
      return;
    }

    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Account'),
        content: Text('Delete "${item.account.name}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Delete', style: TextStyle(color: colorScheme.error)),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    await ref.read(deleteAccountUseCaseProvider).call(item.account.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Account "${item.account.name}" deleted')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showArchived = ref.watch(showArchivedAccountsProvider);
    final accountsStream = ref
        .watch(watchAccountsWithBalanceUseCaseProvider)
        .call(includeArchived: showArchived);
    final currencyFormat = ref.watch(currencyFormatProvider);
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts'),
        actions: [
          IconButton(
            tooltip: showArchived ? 'Hide archived' : 'Show archived',
            icon: Icon(
              showArchived ? Icons.inventory_2 : Icons.inventory_2_outlined,
            ),
            onPressed: () =>
                ref.read(showArchivedAccountsProvider.notifier).state =
                    !showArchived,
          ),
        ],
      ),
      body: StreamBuilder<List<AccountWithBalance>>(
        stream: accountsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }

          final accounts = snapshot.data ?? [];
          if (accounts.isEmpty) {
            return EmptyStateWidget(
              icon: Icons.account_balance_wallet_outlined,
              message: 'No accounts yet',
              subMessage: 'Add a bank account, credit card, or cash wallet.',
              action: FilledButton.icon(
                onPressed: () => _showAddDialog(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Add Account'),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: accounts.length,
            separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
            itemBuilder: (context, index) {
              final item = accounts[index];
              final account = item.account;
              final balanceLabel = account.type.isLiability
                  ? 'Owed'
                  : 'Balance';

              return Opacity(
                opacity: account.isArchived ? 0.55 : 1,
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: account.color.withValues(alpha: 0.2),
                    child: Icon(account.icon, color: account.color),
                  ),
                  title: Text(
                    '${account.name} (#${account.id})',
                    style: textTheme.bodyLarge,
                  ),
                  subtitle: Text(
                    [
                      account.type.label,
                      if (account.groupName != null) account.groupName!,
                      if (account.isDefault) 'Default',
                      if (account.isArchived) 'Archived',
                    ].join(' \u00b7 '),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(balanceLabel, style: textTheme.bodySmall),
                          Text(
                            currencyFormat.format(item.balance),
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color:
                                  account.type.isLiability && item.balance > 0
                                  ? colorScheme.error
                                  : colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _showEditDialog(context, ref, account),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'More',
                        onSelected: (value) {
                          if (value == 'adjust') {
                            _showAdjustDialog(context, ref, item);
                          } else {
                            _toggleArchive(context, ref, account);
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'adjust',
                            child: Text('Adjust balance'),
                          ),
                          PopupMenuItem(
                            value: 'archive',
                            child: Text(
                              account.isArchived ? 'Restore' : 'Archive',
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.delete_outline,
                          color: colorScheme.error,
                        ),
                        onPressed: account.isDefault
                            ? null
                            : () =>
                                  _confirmDelete(context, ref, item, accounts),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddDialog(context, ref),
        child: const Icon(Icons.add),
      ),
    );
  }
}
