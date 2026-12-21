import 'package:vittix_wallet/features/categories/data/category_repository.dart';

class SetCategoryArchived {
  final CategoryRepository repository;

  SetCategoryArchived(this.repository);

  Future<void> call(int id, {required bool archived}) =>
      repository.setCategoryArchived(id, archived);
}
