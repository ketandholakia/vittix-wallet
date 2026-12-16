import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNull, isNotNull;
import 'package:vittix_wallet/features/recurring/data/recurring_generation_service.dart';

void main() {
  late AppDatabase db;
  late WalletMember owner;
  late WalletMember other;
  late int category;
  final now = DateTime(2026, 1, 3, 12);

  Future<int> template({int? accountId, bool active = true}) => db
      .into(db.recurringTransactions)
      .insert(
        RecurringTransactionsCompanion.insert(
          walletId: Value(owner.walletId),
          name: 'Rent',
          amount: 10,
          type: TransactionType.expense,
          categoryId: category,
          accountId: accountId ?? owner.accountId,
          interval: 'daily',
          startDate: DateTime(2026, 1, 1),
          nextDueDate: DateTime(2026, 1, 1),
          isActive: Value(active),
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    owner = await db.walletDao.createLocalWallet(
      name: 'Two',
      ownerName: 'Alice',
    );
    other = await db.walletDao.createLocalWallet(
      name: 'Other',
      ownerName: 'Bob',
    );
    category = (await db.select(db.categories).get()).first.id;
  });
  tearDown(() => db.close());

  test(
    'trusted job needs no selected actor and derives all ledger data from due templates',
    () async {
      await template();
      final service = RecurringGenerationService(
        db,
        owner.walletId,
        clock: () => now,
      );
      final summaries = await service.generateDue();
      expect(summaries.single.count, 3);
      final rows = await db.select(db.transactions).get();
      expect(rows, hasLength(3));
      expect(
        rows.every(
          (r) => r.walletId == owner.walletId && r.accountId == owner.accountId,
        ),
        isTrue,
      );
      final audit = await db.walletDao.getActivityForWallet(
        owner.walletId,
        action: 'RECURRING_GENERATED',
      );
      expect(audit, hasLength(3));
      expect(
        audit.every(
          (e) =>
              e.source == 'recurring' &&
              e.actorAccountId == null &&
              e.actorUserId == null,
        ),
        isTrue,
      );
      expect(await service.generateDue(), isEmpty);
      expect(await db.select(db.transactions).get(), rows);
      expect(
        await (db.select(
          db.transactions,
        )..where((r) => r.walletId.equals(other.walletId))).get(),
        isEmpty,
      );
    },
  );

  test(
    'disabled templates do not execute and foreign account references reject atomically',
    () async {
      await template(active: false);
      final service = RecurringGenerationService(
        db,
        owner.walletId,
        clock: () => now,
      );
      expect(await service.generateDue(), isEmpty);
      await template(accountId: other.accountId);
      await expectLater(
        service.generateDue(),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      expect(await db.select(db.transactions).get(), isEmpty);
    },
  );

  test('a wallet with only viewers cannot execute scheduled writes', () async {
    await template();
    await (db.update(db.walletMembers)..where((m) => m.id.equals(owner.id)))
        .write(const WalletMembersCompanion(role: Value(WalletRole.viewer)));
    await expectLater(
      RecurringGenerationService(
        db,
        owner.walletId,
        clock: () => now,
      ).generateDue(),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test(
    'audit failure rolls back ledger rows and template advancement together',
    () async {
      final id = await template();
      await db.customStatement(
        "CREATE TRIGGER fail_recurring_audit BEFORE INSERT ON wallet_activities WHEN NEW.source = 'recurring' BEGIN SELECT RAISE(ABORT, 'test rejection'); END",
      );
      await expectLater(
        RecurringGenerationService(
          db,
          owner.walletId,
          clock: () => now,
        ).generateDue(),
        throwsA(isA<Exception>()),
      );
      expect(await db.select(db.transactions).get(), isEmpty);
      final row = await (db.select(
        db.recurringTransactions,
      )..where((r) => r.id.equals(id))).getSingle();
      expect(row.nextDueDate, DateTime(2026, 1, 1));
      expect(row.lastGeneratedDate, isNull);
    },
  );
}
