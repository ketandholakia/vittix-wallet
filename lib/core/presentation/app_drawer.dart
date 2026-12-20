import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/calendar/subscription_calendar_screen.dart';
import 'package:vittix_wallet/core/domain/brand_assets.dart';
import 'package:vittix_wallet/features/accounts/presentation/account_screen.dart';
import 'package:vittix_wallet/features/categories/presentation/category_screen.dart';
import 'package:vittix_wallet/features/debts/presentation/debts_loans_screen.dart';
import 'package:vittix_wallet/features/family/presentation/wallet_members_screen.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_screen.dart';
import 'package:vittix_wallet/features/transactions/presentation/add_transaction_screen.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_prompt.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';
import 'package:vittix_wallet/receipt/receipt_scanner_screen.dart';

const _navy = Color(0xFF0A1E3D);
const _navyLight = Color(0xFF10315E);
const _teal = Color(0xFF1BC5BD);

class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Drawer(
      backgroundColor: const Color(0xFFF3F6FA),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Column(
          children: [
            const _DrawerHeader(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                children: [
                  const _SectionLabel('Quick actions'),
                  _DrawerItem(
                    icon: Icons.add_circle_outline_rounded,
                    title: 'New transaction',
                    color: const Color(0xFF10B981),
                    builder: (_) => const AddTransactionScreen(),
                  ),
                  _DrawerItem(
                    icon: Icons.document_scanner_outlined,
                    title: 'Scan receipt',
                    color: const Color(0xFF6366F1),
                    builder: (_) => const ReceiptScannerScreen(),
                  ),
                  const _SectionLabel('Manage'),
                  _DrawerItem(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Accounts',
                    color: const Color(0xFF3B82F6),
                    builder: (_) => const AccountScreen(),
                  ),
                  _DrawerItem(
                    icon: Icons.category_outlined,
                    title: 'Categories',
                    color: const Color(0xFFF59E0B),
                    builder: (_) => const CategoryScreen(),
                  ),
                  _DrawerItem(
                    icon: Icons.calendar_month_outlined,
                    title: 'Subscriptions',
                    color: const Color(0xFFEC4899),
                    builder: (_) => const SubscriptionCalendarScreen(),
                  ),
                  _DrawerItem(
                    icon: Icons.handshake_outlined,
                    title: 'Debts & loans',
                    color: const Color(0xFFEF4444),
                    builder: (_) => const DebtsLoansScreen(),
                  ),
                  _DrawerItem(
                    icon: Icons.groups_outlined,
                    title: 'Wallet members',
                    color: _teal,
                    builder: (_) => const WalletMembersScreen(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: _DrawerItem(
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  color: const Color(0xFF64748B),
                  builder: (_) => const SettingsScreen(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Navy header matching the dashboard: logo on a light tile, then the active
/// wallet and member so the user can see who they are acting as.
class _DrawerHeader extends ConsumerWidget {
  const _DrawerHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final walletId = ref.watch(currentWalletIdProvider);
    final wallets = ref.watch(availableWalletsProvider).asData?.value ?? [];
    final walletName = wallets
        .where((w) => w.id == walletId)
        .map((w) => w.name)
        .firstOrNull;
    final actor = ref.watch(activeActorProvider).asData?.value;
    final names = ref.watch(actorNamesProvider).asData?.value ?? {};
    final memberName = actor == null
        ? null
        : '${names[actor.userId] ?? 'Local member ${actor.id}'} '
              '(${actor.role.name})';

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_navy, _navyLight],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.only(bottomRight: Radius.circular(28)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BrandLogo(
                size: 56,
                backgroundColor: Colors.white.withValues(alpha: 0.95),
              ),
              const SizedBox(height: 14),
              const Text(
                'Vittix Wallet',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 10),
              _HeaderChip(
                icon: Icons.account_balance_wallet_rounded,
                text: walletName ?? 'No wallet selected',
              ),
              const SizedBox(height: 6),
              _HeaderChip(
                icon: Icons.person_outline_rounded,
                text: memberName ?? 'No member selected',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderChip extends StatelessWidget {
  const _HeaderChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: Colors.white70),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: Color(0xFF64748B),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.icon,
    required this.title,
    required this.color,
    required this.builder,
  });

  final IconData icon;
  final String title;
  final Color color;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            final navigator = Navigator.of(context);
            // Close the drawer first, then open the destination on the
            // navigator that owned the drawer.
            navigator.pop();
            navigator.push(MaterialPageRoute<void>(builder: builder));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: color, size: 21),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF94A3B8),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
