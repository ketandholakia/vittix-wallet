import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/features/categories/data/category_repository.dart';

class UpdateCategory {
  final CategoryRepository repository;

  UpdateCategory(this.repository);

  Future<void> call(Category category) {
    return repository.updateCategory(category);
  }
}
