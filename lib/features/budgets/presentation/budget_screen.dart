// BROKEN DEPENDENCY: Experimental

import 'package:vittix_wallet/features/budgets/presentation/budget_form_dialog.dart';
import 'package:vittix_wallet/core/providers/usecase_providers.dart';
import 'package:vittix_wallet/domain/entities/budget.dart';
import 'package:vittix_wallet/features/budgets/presentation/budget_list_item.dart';
import 'package:vittix_wallet/core/presentation/empty_state_widget.dart';
import 'package:vittix_wallet/core/presentation/shimmer_list.dart';
import 'package:vittix_wallet/features/budgets/domain/budget.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/presentation/app_drawer.dart';

class BudgetScreen extends ConsumerWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // For now, we'll just get budgets for the current month.
    // This can be enhanced with a date picker later.
    final rolloverMode = ref.watch(rolloverModeProvider);
    final budgetStatusStream = ref
        .watch(getBudgetStatusUseCaseProvider)
        .call(DateTime.now(), rolloverMode);

    Future<void> addBudget() async {
      final result = await showBudgetFormDialog(context, ref);
      if (result != null) {
        await ref.read(addBudgetUseCaseProvider).call(result);
      }
    }

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(title: const Text('Budgets')),
      body: StreamBuilder<List<Budget>>(
        stream: budgetStatusStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting ||
              !snapshot.hasData) {
            return const ShimmerList();
          }
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          final budgets = snapshot.data ?? [];
          if (budgets.isEmpty) {
            return EmptyStateWidget(
              icon: Icons.pie_chart_outline,
              message: 'No budgets yet',
              subMessage:
                  'Set a monthly limit for a category and Vittix will track '
                  'your spending against it.',
              action: FilledButton.icon(
                onPressed: addBudget,
                icon: const Icon(Icons.add),
                label: const Text('Create budget'),
              ),
            );
          }

          return ListView.builder(
            // Leave room so the + button never covers the last card.
            padding: const EdgeInsets.only(top: 8, bottom: 96),
            itemCount: budgets.length,
            itemBuilder: (context, index) {
              return BudgetListItem(budget: budgets[index]);
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: addBudget,
        tooltip: 'Add budget',
        child: const Icon(Icons.add),
      ),
    );
  }
}
