import 'package:vittix_wallet/features/accounts/domain/account_repository.dart';

class SetAccountArchived {
  final AccountRepository repository;

  SetAccountArchived(this.repository);

  Future<void> call(int id, {required bool archived}) =>
      repository.setAccountArchived(id, archived);
}
