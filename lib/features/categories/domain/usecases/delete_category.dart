import 'package:vittix_wallet/features/categories/data/category_repository.dart';

class DeleteCategory {
  final CategoryRepository repository;

  DeleteCategory(this.repository);

  Future<void> call(int id) {
    return repository.deleteCategory(id);
  }
}
