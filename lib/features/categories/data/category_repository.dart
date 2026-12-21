import 'package:vittix_wallet/features/categories/domain/category.dart';

abstract class CategoryRepository {
  /// Active categories only unless [includeArchived] is true.
  Stream<List<Category>> watchAllCategories({bool includeArchived = false});

  /// Archives or restores [id] and all of its subcategories. Existing
  /// transactions keep their category; archived ones are hidden from pickers.
  Future<void> setCategoryArchived(int id, bool archived);
  Future<void> addCategory(Category category);
  Future<void> updateCategory(Category category);
  Future<void> deleteCategory(int id);
  Future<Category?> getCategoryById(int id);

  /// Number of transactions filed under [categoryId] or any of its
  /// subcategories.
  Future<int> countTransactionsForCategory(int categoryId);

  /// Moves every transaction filed under [fromCategoryId] (and its
  /// subcategories) onto [toCategoryId], then deletes [fromCategoryId] and its
  /// subcategories, atomically.
  ///
  /// Returns the number of transactions moved. Throws [ArgumentError] when
  /// [toCategoryId] is inside the subtree being deleted.
  Future<int> reassignAndDeleteCategory(int fromCategoryId, int toCategoryId);
}
