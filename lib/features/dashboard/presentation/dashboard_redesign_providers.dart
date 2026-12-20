// Providers used by the redesigned dashboard screen.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/providers/usecase_providers.dart';
import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';

/// Masks every amount on the dashboard. Session-only.
final hideAmountsProvider = StateProvider<bool>((ref) => false);

/// True once the user closes the "Get started" checklist. Session-only.
final getStartedDismissedProvider = StateProvider<bool>((ref) => false);

/// Member new entries are recorded under in the sidebar. Null means the
/// wallet owner (or the first member).
final activeMemberIdProvider = StateProvider<int?>((ref) => null);

/// Accounts of the current wallet with their balances.
final dashboardAccountsProvider =
    StreamProvider.autoDispose<List<AccountWithBalance>>((ref) {
      // Re-subscribe when the wallet changes.
      ref.watch(currentWalletIdProvider);
      return ref.watch(watchAccountsWithBalanceUseCaseProvider).call();
    });

/// Sum of account balances; cards and loans (amounts owed) are subtracted.
final totalBalanceProvider = Provider.autoDispose<AsyncValue<double>>((ref) {
  return ref
      .watch(dashboardAccountsProvider)
      .whenData(
        (accounts) => accounts.fold<double>(
          0,
          (sum, a) =>
              a.account.type.isLiability ? sum - a.balance : sum + a.balance,
        ),
      );
});

class DashboardMember {
  const DashboardMember({
    required this.memberId,
    required this.name,
    required this.roleLabel,
  });

  final int memberId;
  final String name;
  final String roleLabel;
}

/// Active members of the current wallet with a display name and role label.
final dashboardMembersProvider =
    FutureProvider.autoDispose<List<DashboardMember>>((ref) async {
      final walletId = ref.watch(currentWalletIdProvider);
      final db = ref.watch(databaseProvider);
      final members = await ref
          .watch(walletDaoProvider)
          .getMembersForWallet(walletId);

      final out = <DashboardMember>[];
      for (final m in members) {
        String? name;
        if (m.userId != null) {
          final user = await (db.select(
            db.users,
          )..where((u) => u.id.equals(m.userId!))).getSingleOrNull();
          name = user?.displayName;
        }
        if (name == null || name.isEmpty) {
          final account = await (db.select(
            db.accounts,
          )..where((a) => a.id.equals(m.accountId))).getSingleOrNull();
          name = account?.name;
        }
        final role = m.role.name;
        out.add(
          DashboardMember(
            memberId: m.id,
            name: (name == null || name.isEmpty) ? 'Member ${m.id}' : name,
            roleLabel: '${role[0].toUpperCase()}${role.substring(1)}',
          ),
        );
      }
      return out;
    });
