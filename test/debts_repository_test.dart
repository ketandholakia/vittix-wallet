import 'package:shared_preferences/shared_preferences.dart';
import 'support/wallet_actor_fixtures.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNull, isNotNull;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/features/debts/data/debts_repository.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';

void main() {
  late AppDatabase db;
  late DebtsRepository repo;
  late ProviderContainer container;
  late int bank2;
  late int owner2;
  late int viewer2;
  late int wallet1;
  late int wallet2;

  Future<int> account(int walletId, String name) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          walletId: Value(walletId),
          name: name,
          type: AccountType.bank,
          icon: 0,
          color: '000000',
        ),
      );

  Future<int> loan(DebtsRepository repository, {String name = 'Loan'}) =>
      repository.createLoan(
        name: name,
        principal: 1200,
        rate: 0,
        tenure: 12,
        startDate: DateTime(2026, 1, 1),
        emi: 100,
        accountIcon: 0,
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    wallet1 = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('One')));
    wallet2 = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Two')));
    bank2 = await account(wallet2, 'Bank Two');
    owner2 = bank2;
    viewer2 = await account(wallet2, 'Viewer');
    for (final member in [
      (owner2, WalletRole.owner),
      (viewer2, WalletRole.viewer),
    ]) {
      await db
          .into(db.walletMembers)
          .insert(
            WalletMembersCompanion.insert(
              walletId: wallet2,
              accountId: member.$1,
              role: member.$2,
            ),
          );
    }
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        currentWalletIdProvider.overrideWith(
          (ref) => CurrentWalletIdNotifier(null)..forceSetStateForTest(wallet2),
        ),
      ],
    );
    await container.read(sharedPreferencesProvider.future);
    final member = (await db.walletDao.getMembersForWallet(
      wallet2,
    )).firstWhere((m) => m.accountId == owner2);
    container.read(selectedActorMemberIdProvider(wallet2).notifier).state =
        member.id;
    await container.read(activeActorProvider.future);
    repo = container.read(debtsRepositoryProvider);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test(
    'active wallet 2 owns loans, accounts and linked debt transactions',
    () async {
      expect(wallet1, 1);
      expect(wallet2, 2);
      final beforeAccounts = await (db.select(
        db.accounts,
      )..where((a) => a.walletId.equals(wallet1))).get();
      final id = await loan(repo);
      final row = await (db.select(
        db.loans,
      )..where((l) => l.id.equals(id))).getSingle();
      final loanAccount = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(row.accountId))).getSingle();
      expect(row.walletId, wallet2);
      expect(loanAccount.walletId, wallet2);
      final debtId = await repo.createPeerDebt(
        name: 'Peer',
        type: PeerDebtType.lent,
        amount: 50,
        date: DateTime(2026),
        note: '',
        accountId: bank2,
      );
      final debt = await db.walletDao.getPeerDebtById(debtId, wallet2);
      expect(debt, isNotNull);
      final tx = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(debt!.transactionId!))).getSingle();
      expect(debt!.walletId, wallet2);
      expect(tx.walletId, wallet2);
      expect(
        await (db.select(
          db.accounts,
        )..where((a) => a.walletId.equals(wallet1))).get(),
        beforeAccounts,
      );
      expect(
        await (db.select(
          db.loans,
        )..where((l) => l.walletId.equals(wallet1))).get(),
        isEmpty,
      );
      expect(
        await (db.select(
          db.peerDebts,
        )..where((d) => d.walletId.equals(wallet1))).get(),
        isEmpty,
      );
      expect(
        await (db.select(
          db.transactions,
        )..where((t) => t.walletId.equals(wallet1))).get(),
        isEmpty,
      );
    },
  );

  test('repayment, closure and settlement stay in wallet 2', () async {
    final id = await loan(repo);
    await repo.repayLoan(loanId: id, sourceAccountId: bank2, amount: 100);
    final row = await (db.select(
      db.loans,
    )..where((l) => l.id.equals(id))).getSingle();
    expect(row.nextEmiDate, DateTime(2026, 3, 1));
    expect(await repo.closeLoan(id), isTrue);
    expect(
      (await (db.select(
        db.loans,
      )..where((l) => l.id.equals(id))).getSingle()).isActive,
      isFalse,
    );
    final debtId = await repo.createPeerDebt(
      name: 'Peer',
      type: PeerDebtType.borrowed,
      amount: 50,
      date: DateTime(2026),
      note: '',
      accountId: bank2,
    );
    await repo.settlePeerDebt(debtId, accountId: bank2);
    expect(
      (await db.walletDao.getPeerDebtById(debtId, wallet2))!.isSettled,
      isTrue,
    );
    final txs = await db.select(db.transactions).get();
    expect(txs, hasLength(4));
    expect(txs.every((t) => t.walletId == wallet2), isTrue);
  });

  test(
    'foreign loan, debt and account references cannot write anything',
    () async {
      final foreign = DebtsRepository(
        db,
        wallet1,
        walletDao: await ownerFixtureDao(db, wallet1),
      );
      final foreignLoan = await loan(foreign);
      final foreignDebt = await foreign.createPeerDebt(
        name: 'Other',
        type: PeerDebtType.lent,
        amount: 50,
        date: DateTime(2026),
        note: '',
      );
      final foreignAccount = await account(wallet1, 'Foreign');
      await expectLater(
        repo.closeLoan(foreignLoan),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        repo.repayLoan(loanId: foreignLoan, sourceAccountId: bank2, amount: 10),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        repo.settlePeerDebt(foreignDebt, accountId: bank2),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        repo.createPeerDebt(
          name: 'Bad',
          type: PeerDebtType.lent,
          amount: 10,
          date: DateTime(2026),
          note: '',
          accountId: foreignAccount,
        ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      final ownLoan = await loan(repo);
      await expectLater(
        repo.repayLoan(
          loanId: ownLoan,
          sourceAccountId: foreignAccount,
          amount: 10,
        ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(
        (await (db.select(
          db.loans,
        )..where((l) => l.id.equals(foreignLoan))).getSingle()).isActive,
        isTrue,
      );
      expect(
        (await db.walletDao.getPeerDebtById(foreignDebt, wallet1))!.isSettled,
        isFalse,
      );
    },
  );

  test('DAO updates require both id and wallet and cannot move rows', () async {
    final id = await loan(repo);
    final debtId = await repo.createPeerDebt(
      name: 'Peer',
      type: PeerDebtType.lent,
      amount: 50,
      date: DateTime(2026),
      note: '',
    );
    expect(
      await db.debtsDao.updateLoan(
        LoansCompanion(id: Value(id), name: const Value('Changed')),
        wallet1,
      ),
      isFalse,
    );
    expect(
      await db.debtsDao.updatePeerDebt(
        PeerDebtsCompanion(
          id: Value(debtId),
          personName: const Value('Changed'),
        ),
        wallet1,
      ),
      isFalse,
    );
    await db.debtsDao.updateLoan(
      LoansCompanion(id: Value(id), walletId: Value(wallet1)),
      wallet2,
    );
    await db.debtsDao.updatePeerDebt(
      PeerDebtsCompanion(id: Value(debtId), walletId: Value(wallet1)),
      wallet2,
    );
    expect(
      (await (db.select(
        db.loans,
      )..where((l) => l.id.equals(id))).getSingle()).walletId,
      wallet2,
    );
    expect(await db.walletDao.getPeerDebtById(debtId, wallet2), isNotNull);
  });

  test(
    'WalletDao peer debt updates cannot move a row to a foreign wallet',
    () async {
      final id = await repo.createPeerDebt(
        name: 'Peer',
        type: PeerDebtType.lent,
        amount: 50,
        date: DateTime(2026),
        note: '',
      );
      final dao = container.read(activeWalletDaoProvider);
      final row = (await dao.getPeerDebtById(id, wallet2))!;
      for (final payload in <Insertable<PeerDebtDb>>[
        PeerDebtsCompanion(
          id: Value(id),
          walletId: Value(wallet1),
          personName: const Value('Updated companion'),
        ),
        row.copyWith(walletId: wallet1, personName: 'Updated row'),
      ]) {
        expect(await dao.updatePeerDebt(payload, wallet2), isTrue);
        expect((await dao.getPeerDebtById(id, wallet2))!.walletId, wallet2);
        expect(await dao.getPeerDebtById(id, wallet1), isNull);
      }
      expect(
        (await dao.getPeerDebtById(id, wallet2))!.personName,
        'Updated row',
      );
    },
  );

  test('viewer and non-member are denied all mutation paths', () async {
    final id = await loan(repo);
    final debtId = await repo.createPeerDebt(
      name: 'Peer',
      type: PeerDebtType.lent,
      amount: 50,
      date: DateTime(2026),
      note: '',
    );
    final beforeAccounts = await db.select(db.accounts).get();
    for (final actor in [viewer2, 99999]) {
      final denied = DebtsRepository(db, wallet2, actorAccountId: actor);
      await expectLater(
        loan(denied),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        denied.closeLoan(id),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        denied.repayLoan(loanId: id, sourceAccountId: bank2, amount: 10),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        denied.createPeerDebt(
          name: 'Denied',
          type: PeerDebtType.lent,
          amount: 10,
          date: DateTime(2026),
          note: '',
          accountId: bank2,
        ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        denied.settlePeerDebt(debtId, accountId: bank2),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
    }
    expect(await db.select(db.accounts).get(), beforeAccounts);
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test(
    'owner can create debts and a failed linked operation is atomic',
    () async {
      final owner = DebtsRepository(db, wallet2, actorAccountId: owner2);
      await loan(owner);
      final before = await db.select(db.transactions).get();
      // Force the final debt insert to fail after the transaction insert.
      await db.customStatement(
        "CREATE TRIGGER reject_debt BEFORE INSERT ON peer_debts BEGIN SELECT RAISE(ABORT, 'test rejection'); END",
      );
      await expectLater(
        owner.createPeerDebt(
          name: 'Peer',
          type: PeerDebtType.lent,
          amount: 10,
          date: DateTime(2026),
          note: '',
          accountId: bank2,
        ),
        throwsA(isA<Exception>()),
      );
      expect(await db.select(db.transactions).get(), before);
      expect(await db.select(db.peerDebts).get(), isEmpty);
    },
  );
}
