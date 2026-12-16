import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/sms/data/sms_parsing_dao.dart';

/// Explicit local actor selection, independent of money-account selection.
/// Store a member id per wallet; revalidate it against live membership rows.
final selectedActorMemberIdProvider = StateProvider.family<int?, int>((
  ref,
  walletId,
) {
  return ref
      .watch(sharedPreferencesProvider)
      .asData
      ?.value
      .getInt('activeActorMemberId.$walletId');
});

final activeActorProvider = StreamProvider<WalletMember?>((ref) {
  final walletId = ref.watch(currentWalletIdProvider);
  final memberId = ref.watch(selectedActorMemberIdProvider(walletId));
  final db = ref.watch(databaseProvider);
  return (db.select(db.walletMembers)..where(
        (m) =>
            m.walletId.equals(walletId) &
            m.id.equals(memberId ?? -1) &
            m.isActive.equals(true),
      ))
      .watchSingleOrNull();
});

final activeWalletDaoProvider = Provider<WalletDao>((ref) {
  return WalletDao.forActor(
    ref.watch(databaseProvider),
    ref.watch(currentWalletIdProvider),
    ref.watch(activeActorProvider).asData?.value,
  );
});

final activeSmsParsingDaoProvider = Provider<SmsParsingDao>((ref) {
  return SmsParsingDao(
    ref.watch(databaseProvider),
    walletDao: ref.watch(activeWalletDaoProvider),
  );
});

Future<void> selectActiveActor(WidgetRef ref, int memberId) async {
  final walletId = ref.read(currentWalletIdProvider);
  final db = ref.read(databaseProvider);
  final member =
      await (db.select(db.walletMembers)..where(
            (m) =>
                m.id.equals(memberId) &
                m.walletId.equals(walletId) &
                m.isActive.equals(true),
          ))
          .getSingleOrNull();
  if (member == null) {
    throw const WalletPermissionDeniedException(
      'Select an active member of this wallet.',
    );
  }
  final prefs = await ref.read(sharedPreferencesProvider.future);
  await prefs.setInt('activeActorMemberId.$walletId', member.id);
  if (ref.read(currentWalletIdProvider) == walletId) {
    ref.read(selectedActorMemberIdProvider(walletId).notifier).state =
        member.id;
  }
}
