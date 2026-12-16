import 'package:vittix_wallet/features/recurring/data/recurring_generation_service.dart';
import 'package:vittix_wallet/features/notifications/data/notification_service.dart';

class ProcessRecurringTransactions {
  ProcessRecurringTransactions(this.generator, this.notificationService);
  final RecurringGenerationService generator;
  final NotificationService notificationService;

  Future<void> call() async {
    for (final generated in await generator.generateDue()) {
      await notificationService.showRecurringNotification(
        generated.name,
        '?${generated.amount.toStringAsFixed(2)}',
      );
    }
  }
}
