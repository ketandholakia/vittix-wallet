import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:vittix_wallet/core/database/app_database.dart' hide Column;

import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';

// Repayment calculation helper
double calculateEmi(double principal, double annualRate, int tenureMonths) {
  if (annualRate == 0 || tenureMonths == 0) {
    return principal / (tenureMonths > 0 ? tenureMonths : 1);
  }
  final double r = annualRate / 12 / 100;
  return principal *
      (r * math.pow(1 + r, tenureMonths)) /
      (math.pow(1 + r, tenureMonths) - 1);
}

// Stream providers for dynamic updates
final loansStreamProvider = StreamProvider<List<LoanDb>>((ref) {
  return ref.watch(debtsRepositoryProvider).watchLoans();
});

final peerDebtsStreamProvider = StreamProvider<List<PeerDebtDb>>((ref) {
  return ref.watch(debtsRepositoryProvider).watchPeerDebts();
});

class DebtsLoansScreen extends ConsumerStatefulWidget {
  const DebtsLoansScreen({super.key});

  @override
  ConsumerState<DebtsLoansScreen> createState() => _DebtsLoansScreenState();
}

class _DebtsLoansScreenState extends ConsumerState<DebtsLoansScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Debts & Loans'),
        bottom: TabBar(
          controller: _tabController,
          // The app bar is dark navy, which is also the theme's primary
          // colour, so the default selected-tab colour is invisible.
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          indicatorColor: const Color(0xFF1BC5BD),
          indicatorWeight: 3,
          tabs: const [
            Tab(icon: Icon(Icons.account_balance), text: 'Institutional Loans'),
            Tab(icon: Icon(Icons.people), text: 'Peer Debts'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [_LoansTab(), _PeerDebtsTab()],
      ),
    );
  }
}

// ==========================================
// LOANS TAB
// ==========================================
class _LoansTab extends ConsumerWidget {
  const _LoansTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loansAsync = ref.watch(loansStreamProvider);
    final currencyFormatter = ref.watch(currencyFormatProvider);
    final repository = ref.watch(debtsRepositoryProvider);

    return Scaffold(
      body: loansAsync.when(
        data: (loans) {
          final activeLoans = loans.where((l) => l.isActive).toList();
          final inactiveLoans = loans.where((l) => !l.isActive).toList();

          return ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              if (activeLoans.isEmpty) ...[
                const SizedBox(height: 64),
                const Center(
                  child: Column(
                    children: [
                      Icon(Icons.account_balance, size: 64, color: Colors.grey),
                      SizedBox(height: 16),
                      Text(
                        'No active institutional loans',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.grey,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Create a loan to start tracking principal remaining and EMIs.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Text(
                  'Active Loans',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                ...activeLoans.map((loan) {
                  return FutureBuilder<double>(
                    future: repository.getAccountBalance(loan.accountId),
                    builder: (context, snapshot) {
                      final outstanding = snapshot.data ?? loan.principalAmount;
                      final repaid = math.max(
                        0.0,
                        loan.principalAmount - outstanding,
                      );
                      final progress = loan.principalAmount > 0
                          ? repaid / loan.principalAmount
                          : 0.0;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: Theme.of(
                              context,
                            ).dividerColor.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      loan.name,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    currencyFormatter.format(outstanding),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.redAccent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Principal: ${currencyFormatter.format(loan.principalAmount)} @ ${loan.interestRate}% APR',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                              const SizedBox(height: 16),

                              // Repayment Progress Bar
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Repaid: ${currencyFormatter.format(repaid)} (${(progress * 100).toStringAsFixed(1)}%)',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey,
                                    ),
                                  ),
                                  Text(
                                    'Remaining: ${currencyFormatter.format(outstanding)}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 8,
                                  color: Colors.teal,
                                  backgroundColor: Colors.teal.withValues(
                                    alpha: 0.1,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),

                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'EMI: ${currencyFormatter.format(loan.emiAmount)} / mo',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (loan.nextEmiDate != null)
                                        Text(
                                          'Next Due: ${DateFormat('yyyy-MM-dd').format(loan.nextEmiDate!)}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey,
                                          ),
                                        ),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      TextButton.icon(
                                        icon: const Icon(
                                          Icons.payment,
                                          size: 16,
                                        ),
                                        label: const Text('Log Repayment'),
                                        onPressed: () => _showRepaymentDialog(
                                          context,
                                          ref,
                                          loan,
                                          outstanding,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.check_circle_outline,
                                          color: Colors.grey,
                                        ),
                                        tooltip: 'Close Loan',
                                        onPressed: () => _confirmCloseLoan(
                                          context,
                                          ref,
                                          loan,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                }),
              ],

              if (inactiveLoans.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  'Closed Loans',
                  style: Theme.of(
                    context,
                  ).textTheme.titleMedium?.copyWith(color: Colors.grey),
                ),
                const SizedBox(height: 8),
                ...inactiveLoans.map((loan) {
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    color: Theme.of(
                      context,
                    ).disabledColor.withValues(alpha: 0.02),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: Theme.of(
                          context,
                        ).dividerColor.withValues(alpha: 0.04),
                      ),
                    ),
                    child: ListTile(
                      title: Text(
                        loan.name,
                        style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: Colors.grey,
                        ),
                      ),
                      subtitle: Text(
                        'Paid off principal: ${currencyFormatter.format(loan.principalAmount)}',
                        style: const TextStyle(color: Colors.grey),
                      ),
                      trailing: const Icon(Icons.check, color: Colors.teal),
                    ),
                  );
                }),
              ],

              const SizedBox(height: 80),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Error: $err')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Add Loan'),
        onPressed: () => _showAddLoanSheet(context, ref),
      ),
    );
  }

  void _showAddLoanSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => const _AddLoanSheet(),
    );
  }

  void _showRepaymentDialog(
    BuildContext context,
    WidgetRef ref,
    LoanDb loan,
    double outstanding,
  ) {
    showDialog<void>(
      context: context,
      builder: (context) =>
          _RepaymentDialog(loan: loan, outstanding: outstanding),
    );
  }

  void _confirmCloseLoan(BuildContext context, WidgetRef ref, LoanDb loan) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Close Loan?'),
        content: Text(
          'Are you sure you want to mark "${loan.name}" as closed/fully repaid? This will set its status to inactive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              await ref.read(debtsRepositoryProvider).closeLoan(loan.id);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text(
              'Close Loan',
              style: TextStyle(color: Colors.teal),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddLoanSheet extends ConsumerStatefulWidget {
  const _AddLoanSheet();

  @override
  ConsumerState<_AddLoanSheet> createState() => _AddLoanSheetState();
}

class _AddLoanSheetState extends ConsumerState<_AddLoanSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _principalController = TextEditingController();
  final _rateController = TextEditingController();
  final _tenureController = TextEditingController();
  DateTime _startDate = DateTime.now();

  double _calculatedEmi = 0;

  @override
  void initState() {
    super.initState();
    _principalController.addListener(_updateCalculatedEmi);
    _rateController.addListener(_updateCalculatedEmi);
    _tenureController.addListener(_updateCalculatedEmi);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _principalController.dispose();
    _rateController.dispose();
    _tenureController.dispose();
    super.dispose();
  }

  void _updateCalculatedEmi() {
    final double p = double.tryParse(_principalController.text) ?? 0;
    final double r = double.tryParse(_rateController.text) ?? 0;
    final int n = int.tryParse(_tenureController.text) ?? 0;
    setState(() {
      _calculatedEmi = calculateEmi(p, r, n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final currencyFormatter = ref.watch(currencyFormatProvider);

    return Padding(
      padding: EdgeInsets.only(
        left: 16.0,
        right: 16.0,
        top: 20.0,
        bottom: mediaQuery.viewInsets.bottom + 20.0,
      ),
      child: Form(
        key: _formKey,
        child: ListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Add Institutional Loan',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Loan Name',
                hintText: 'e.g. Home Loan, Car Loan',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.label_outline),
              ),
              validator: (val) => val == null || val.trim().isEmpty
                  ? 'Please enter a loan name'
                  : null,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _principalController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Principal Amount',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.monetization_on_outlined),
                    ),
                    validator: (val) =>
                        val == null ||
                            double.tryParse(val) == null ||
                            double.parse(val) <= 0
                        ? 'Enter valid principal'
                        : null,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextFormField(
                    controller: _rateController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Interest Rate (%)',
                      hintText: 'Annual %',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.percent),
                    ),
                    validator: (val) =>
                        val == null ||
                            double.tryParse(val) == null ||
                            double.parse(val) < 0
                        ? 'Enter valid rate'
                        : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _tenureController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Tenure (Months)',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.calendar_today_outlined),
                    ),
                    validator: (val) =>
                        val == null ||
                            int.tryParse(val) == null ||
                            int.parse(val) <= 0
                        ? 'Enter valid tenure'
                        : null,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.all(16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.calendar_month),
                    label: Text(
                      'Start: ${DateFormat('yyyy-MM-dd').format(_startDate)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _startDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setState(() {
                          _startDate = picked;
                        });
                      }
                    },
                  ),
                ),
              ],
            ),

            // EMI Calculator Preview Card
            if (_calculatedEmi > 0) ...[
              const SizedBox(height: 20),
              Card(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: 0.05),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.1),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Calculated Monthly EMI:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        currencyFormatter.format(_calculatedEmi),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 24),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _submit,
              child: const Text('Save & Create Loan Account'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    await ref
        .read(debtsRepositoryProvider)
        .createLoan(
          name: _nameController.text.trim(),
          principal: double.parse(_principalController.text),
          rate: double.parse(_rateController.text),
          tenure: int.parse(_tenureController.text),
          startDate: _startDate,
          emi: _calculatedEmi,
          accountIcon: Icons.account_balance.codePoint,
        );
    if (mounted) Navigator.of(context).pop();
  }
}

class _RepaymentDialog extends ConsumerStatefulWidget {
  final LoanDb loan;
  final double outstanding;
  const _RepaymentDialog({required this.loan, required this.outstanding});

  @override
  ConsumerState<_RepaymentDialog> createState() => _RepaymentDialogState();
}

class _RepaymentDialogState extends ConsumerState<_RepaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  Account? _selectedAccount;
  List<Account> _accounts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _amountController.text = widget.loan.emiAmount.toStringAsFixed(2);
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final list = await ref.read(debtsRepositoryProvider).getAccounts();
    setState(() {
      // Repayments should come from bank, cash, or credit accounts (not loan accounts themselves)
      _accounts = list.where((a) => a.type != AccountType.loan).toList();
      if (_accounts.isNotEmpty) {
        _selectedAccount = _accounts.firstWhere(
          (a) => a.isDefault,
          orElse: () => _accounts.first,
        );
      }
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const AlertDialog(
        content: SizedBox(
          height: 80,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return AlertDialog(
      title: const Text('Log Repayment'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Make repayment for: ${widget.loan.name}'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
              ],
              decoration: const InputDecoration(
                labelText: 'Repayment Amount',
                border: OutlineInputBorder(),
              ),
              validator: (val) =>
                  val == null ||
                      double.tryParse(val) == null ||
                      double.parse(val) <= 0
                  ? 'Enter valid amount'
                  : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<Account>(
              initialValue: _selectedAccount,
              decoration: const InputDecoration(
                labelText: 'Pay From Account',
                border: OutlineInputBorder(),
              ),
              items: _accounts.map((acc) {
                return DropdownMenuItem(value: acc, child: Text(acc.name));
              }).toList(),
              onChanged: (val) {
                setState(() {
                  _selectedAccount = val;
                });
              },
              validator: (val) =>
                  val == null ? 'Please select an account' : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _submit, child: const Text('Submit Payment')),
      ],
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _selectedAccount == null) return;
    await ref
        .read(debtsRepositoryProvider)
        .repayLoan(
          loanId: widget.loan.id,
          sourceAccountId: _selectedAccount!.id,
          amount: double.parse(_amountController.text),
        );
    if (mounted) Navigator.of(context).pop();
  }
}

// ==========================================
// PEER DEBTS TAB
// ==========================================
class _PeerDebtsTab extends ConsumerStatefulWidget {
  const _PeerDebtsTab();

  @override
  ConsumerState<_PeerDebtsTab> createState() => _PeerDebtsTabState();
}

class _PeerDebtsTabState extends ConsumerState<_PeerDebtsTab> {
  bool _showSettled = false;

  @override
  Widget build(BuildContext context) {
    final debtsAsync = ref.watch(peerDebtsStreamProvider);
    final currencyFormatter = ref.watch(currencyFormatProvider);

    return Scaffold(
      body: debtsAsync.when(
        data: (debts) {
          final filteredDebts = debts
              .where((d) => d.isSettled == _showSettled)
              .toList();

          // Calculate summary cards
          double totalOwedToYou = 0; // Lent and active
          double totalYouOwe = 0; // Borrowed and active
          for (final d in debts.where((d) => !d.isSettled)) {
            if (d.type == PeerDebtType.lent) {
              totalOwedToYou += d.amount;
            } else {
              totalYouOwe += d.amount;
            }
          }

          return ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              // Net balance card
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: Theme.of(
                      context,
                    ).dividerColor.withValues(alpha: 0.08),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      const Text(
                        'Peer Net Balances',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Column(
                            children: [
                              Text(
                                currencyFormatter.format(totalOwedToYou),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.teal,
                                ),
                              ),
                              const Text(
                                'Owed to You',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 32, child: VerticalDivider()),
                          Column(
                            children: [
                              Text(
                                currencyFormatter.format(totalYouOwe),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.deepOrange,
                                ),
                              ),
                              const Text(
                                'You Owe',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Toggle row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _showSettled ? 'Settled History' : 'Active Peer Debts',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  TextButton.icon(
                    icon: Icon(
                      _showSettled ? Icons.history : Icons.check_circle,
                    ),
                    label: Text(_showSettled ? 'Show Active' : 'Show Settled'),
                    onPressed: () {
                      setState(() {
                        _showSettled = !_showSettled;
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (filteredDebts.isEmpty) ...[
                const SizedBox(height: 48),
                Center(
                  child: Text(
                    _showSettled
                        ? 'No settled debts history'
                        : 'No active peer debts',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ),
              ] else ...[
                ...filteredDebts.map((debt) {
                  final isLent = debt.type == PeerDebtType.lent;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: Theme.of(
                          context,
                        ).dividerColor.withValues(alpha: 0.06),
                      ),
                    ),
                    child: ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: isLent
                              ? Colors.teal.withValues(alpha: 0.08)
                              : Colors.deepOrange.withValues(alpha: 0.08),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isLent ? Icons.arrow_outward : Icons.arrow_downward,
                          color: isLent ? Colors.teal : Colors.deepOrange,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        debt.personName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if ((debt.note ?? '').isNotEmpty) ...[
                            Text(
                              (debt.note ?? ''),
                              style: const TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 2),
                          ],
                          Text(
                            '${DateFormat('yyyy-MM-dd').format(debt.date)} • ${isLent ? 'Lent' : 'Borrowed'}',
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            currencyFormatter.format(debt.amount),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: isLent ? Colors.teal : Colors.deepOrange,
                            ),
                          ),
                          if (!debt.isSettled) ...[
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(
                                Icons.done_all,
                                color: Colors.teal,
                              ),
                              tooltip: 'Settle Up',
                              onPressed: () => _settleDebt(context, debt),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              ],

              const SizedBox(height: 80),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Error: $err')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Log Peer Debt'),
        onPressed: () => _showAddPeerDebtSheet(context),
      ),
    );
  }

  void _showAddPeerDebtSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => const _AddPeerDebtSheet(),
    );
  }

  void _settleDebt(BuildContext context, PeerDebtDb debt) {
    showDialog<void>(
      context: context,
      builder: (context) => _SettlePeerDebtDialog(debt: debt),
    );
  }
}

class _AddPeerDebtSheet extends ConsumerStatefulWidget {
  const _AddPeerDebtSheet();

  @override
  ConsumerState<_AddPeerDebtSheet> createState() => _AddPeerDebtSheetState();
}

class _AddPeerDebtSheetState extends ConsumerState<_AddPeerDebtSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  PeerDebtType _debtType = PeerDebtType.lent;
  DateTime _debtDate = DateTime.now();

  bool _linkAccount = true;
  Account? _selectedAccount;
  List<Account> _accounts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final list = await ref.read(debtsRepositoryProvider).getAccounts();
    setState(() {
      _accounts = list.where((a) => a.type != AccountType.loan).toList();
      if (_accounts.isNotEmpty) {
        _selectedAccount = _accounts.firstWhere(
          (a) => a.isDefault,
          orElse: () => _accounts.first,
        );
      }
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);

    if (_isLoading) {
      return const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 16.0,
        right: 16.0,
        top: 20.0,
        bottom: mediaQuery.viewInsets.bottom + 20.0,
      ),
      child: Form(
        key: _formKey,
        child: ListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Log Peer Debt',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SegmentedButton<PeerDebtType>(
              segments: const [
                ButtonSegment(
                  value: PeerDebtType.lent,
                  label: Text('Lent (Owed to me)'),
                  icon: Icon(Icons.arrow_outward),
                ),
                ButtonSegment(
                  value: PeerDebtType.borrowed,
                  label: Text('Borrowed (I owe)'),
                  icon: Icon(Icons.arrow_downward),
                ),
              ],
              selected: {_debtType},
              onSelectionChanged: (set) {
                setState(() {
                  _debtType = set.first;
                });
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Person Name',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (val) => val == null || val.trim().isEmpty
                  ? 'Please enter a name'
                  : null,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Amount',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.monetization_on_outlined),
                    ),
                    validator: (val) =>
                        val == null ||
                            double.tryParse(val) == null ||
                            double.parse(val) <= 0
                        ? 'Enter valid amount'
                        : null,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.all(16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.calendar_month),
                    label: Text(DateFormat('yyyy-MM-dd').format(_debtDate)),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _debtDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setState(() {
                          _debtDate = picked;
                        });
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: 'Note (Optional)',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.note),
              ),
            ),
            const SizedBox(height: 16),

            // Link account switch
            SwitchListTile(
              title: const Text('Adjust Account Balance'),
              subtitle: const Text(
                'Log a transaction to track the actual cash movement',
              ),
              value: _linkAccount,
              onChanged: (val) {
                setState(() {
                  _linkAccount = val;
                });
              },
            ),
            if (_linkAccount && _selectedAccount != null) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<Account>(
                initialValue: _selectedAccount,
                decoration: const InputDecoration(
                  labelText: 'Account to Adjust',
                  border: OutlineInputBorder(),
                ),
                items: _accounts.map((acc) {
                  return DropdownMenuItem(value: acc, child: Text(acc.name));
                }).toList(),
                onChanged: (val) {
                  setState(() {
                    _selectedAccount = val;
                  });
                },
                validator: (val) => _linkAccount && val == null
                    ? 'Please select an account'
                    : null,
              ),
            ],

            const SizedBox(height: 24),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _submit,
              child: const Text('Save Peer Debt'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    await ref
        .read(debtsRepositoryProvider)
        .createPeerDebt(
          name: _nameController.text.trim(),
          type: _debtType,
          amount: double.parse(_amountController.text),
          date: _debtDate,
          note: _noteController.text.trim(),
          accountId: _linkAccount ? _selectedAccount?.id : null,
        );
    if (mounted) Navigator.of(context).pop();
  }
}

class _SettlePeerDebtDialog extends ConsumerStatefulWidget {
  final PeerDebtDb debt;
  const _SettlePeerDebtDialog({required this.debt});

  @override
  ConsumerState<_SettlePeerDebtDialog> createState() =>
      _SettlePeerDebtDialogState();
}

class _SettlePeerDebtDialogState extends ConsumerState<_SettlePeerDebtDialog> {
  bool _linkAccount = true;
  Account? _selectedAccount;
  List<Account> _accounts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final list = await ref.read(debtsRepositoryProvider).getAccounts();
    setState(() {
      _accounts = list.where((a) => a.type != AccountType.loan).toList();
      if (_accounts.isNotEmpty) {
        _selectedAccount = _accounts.firstWhere(
          (a) => a.isDefault,
          orElse: () => _accounts.first,
        );
      }
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const AlertDialog(
        content: SizedBox(
          height: 80,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final isLent = widget.debt.type == PeerDebtType.lent;

    return AlertDialog(
      title: const Text('Settle Debt?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isLent
                ? 'Mark that ${widget.debt.personName} paid you back?'
                : 'Mark that you paid back ${widget.debt.personName}?',
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('Log Repayment Transaction'),
            subtitle: const Text(
              'Record cash receipt/payment inside an account',
            ),
            contentPadding: EdgeInsets.zero,
            value: _linkAccount,
            onChanged: (val) {
              setState(() {
                _linkAccount = val;
              });
            },
          ),
          if (_linkAccount && _selectedAccount != null) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<Account>(
              initialValue: _selectedAccount,
              decoration: const InputDecoration(
                labelText: 'Account to Adjust',
                border: OutlineInputBorder(),
              ),
              items: _accounts.map((acc) {
                return DropdownMenuItem(value: acc, child: Text(acc.name));
              }).toList(),
              onChanged: (val) {
                setState(() {
                  _selectedAccount = val;
                });
              },
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text('Settle Up', style: TextStyle(color: Colors.teal)),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    await ref
        .read(debtsRepositoryProvider)
        .settlePeerDebt(
          widget.debt.id,
          accountId: _linkAccount ? _selectedAccount?.id : null,
        );
    if (mounted) Navigator.of(context).pop();
  }
}
