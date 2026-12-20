part of '../app_database.dart';

@DriftAccessor(
  tables: [
    Categories,
    Accounts,
    Transactions,
    Budgets,
    RecurringTransactions,
    TransactionTemplates,
  ],
)
class CategoryDao extends DatabaseAccessor<AppDatabase>
    with _$CategoryDaoMixin {
  CategoryDao(super.db);

  // Get All: Returns a stream that automatically updates when the data changes.
  Stream<List<Category>> watchAllCategories({bool includeArchived = true}) {
    final query = select(categories);
    if (!includeArchived) query.where((c) => c.isArchived.equals(false));
    return query.watch();
  }

  /// Archives or restores several categories (a subtree) in one statement.
  Future<int> setArchived(Iterable<int> ids, bool archived) {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return Future<int>.value(0);
    return (update(categories)..where((c) => c.id.isIn(list))).write(
      CategoriesCompanion(
        isArchived: Value(archived),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  // Create
  Future<int> insertCategory(Insertable<Category> category) =>
      into(categories).insert(category);

  // Update
  Future<bool> updateCategory(Insertable<Category> category) =>
      update(categories).replace(category);

  // Delete
  Future<int> deleteCategory(int id) =>
      (delete(categories)..where((c) => c.id.equals(id))).go();

  /// Deletes several categories in one statement.
  ///
  /// `PRAGMA foreign_keys` is not enabled, so the self-referencing
  /// `parentId` cascade never runs and a parent delete would leave its
  /// subcategories behind. Callers delete the whole subtree explicitly,
  /// deepest first.
  Future<int> deleteCategories(Iterable<int> ids) {
    final list = ids.toList(growable: false);
    if (list.isEmpty) return Future<int>.value(0);
    return transaction(() async {
      // Templates pointing at a deleted category would dangle.
      await (delete(
        transactionTemplates,
      )..where((t) => t.categoryId.isIn(list))).go();
      return (delete(categories)..where((c) => c.id.isIn(list))).go();
    });
  }

  /// All categories, unordered. Used to resolve a category subtree.
  Future<List<Category>> getAllCategories() => select(categories).get();

  // Get by ID
  Future<Category?> getCategoryById(int id) =>
      (select(categories)..where((c) => c.id.equals(id))).getSingleOrNull();
}
