import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/features/categories/data/category_repository.dart';

class WatchAllCategories {
  final CategoryRepository repository;

  WatchAllCategories(this.repository);

  Stream<List<Category>> call({bool includeArchived = false}) {
    return repository.watchAllCategories(includeArchived: includeArchived);
  }
}
