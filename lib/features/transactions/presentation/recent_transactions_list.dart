import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/transactions/presentation/transaction_list_item.dart';
import 'package:vittix_wallet/core/presentation/empty_state_widget.dart';
import 'package:flutter/material.dart';

class RecentTransactionsList extends StatelessWidget {
  final List<domain.Transaction> transactions;

  const RecentTransactionsList({super.key, required this.transactions});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (transactions.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32.0),
              child: EmptyStateWidget(
                icon: Icons.history_toggle_off,
                message: 'No recent activity',
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: transactions.length,
              itemBuilder: (ctx, index) =>
                  TransactionListItem(transaction: transactions[index]),
            ),
        ],
      ),
    );
  }
}
