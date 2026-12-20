import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/features/debts/data/tables/loans_table.dart';
import 'package:vittix_wallet/features/debts/data/tables/peer_debts_table.dart';

part 'debts_dao.g.dart';

@DriftAccessor(tables: [Loans, PeerDebts])
class DebtsDao extends DatabaseAccessor<AppDatabase> with _$DebtsDaoMixin {
  DebtsDao(super.db);

  Stream<List<LoanDb>> watchActiveLoans(int walletId) {
    return (select(loans)
          ..where((l) => l.walletId.equals(walletId) & l.isActive.equals(true)))
        .watch();
  }

  Stream<List<LoanDb>> watchAllLoans(int walletId) {
    return (select(loans)..where((l) => l.walletId.equals(walletId))).watch();
  }

  Stream<List<PeerDebtDb>> watchPeerDebts(int walletId) {
    return (select(peerDebts)
          ..where((pd) => pd.walletId.equals(walletId))
          ..orderBy([(pd) => OrderingTerm.desc(pd.date)]))
        .watch();
  }

  Future<int> insertLoan(LoansCompanion companion, int walletId) {
    return into(loans).insert(companion.copyWith(walletId: Value(walletId)));
  }

  Future<bool> updateLoan(LoansCompanion companion, int walletId) async {
    if (!companion.id.present) return false;
    final count =
        await (update(loans)..where(
              (l) =>
                  l.id.equals(companion.id.value) & l.walletId.equals(walletId),
            ))
            .write(companion.copyWith(walletId: Value(walletId)));
    return count > 0;
  }

  Future<int> insertPeerDebt(PeerDebtsCompanion companion, int walletId) {
    return into(
      peerDebts,
    ).insert(companion.copyWith(walletId: Value(walletId)));
  }

  Future<bool> updatePeerDebt(
    PeerDebtsCompanion companion,
    int walletId,
  ) async {
    if (!companion.id.present) return false;
    final count =
        await (update(peerDebts)..where(
              (d) =>
                  d.id.equals(companion.id.value) & d.walletId.equals(walletId),
            ))
            .write(companion.copyWith(walletId: Value(walletId)));
    return count > 0;
  }
}
