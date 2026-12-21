// BROKEN DEPENDENCY RESOLVED

import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/core/providers/usecase_providers.dart';
import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/core/domain/payee.dart' as domain_payee;
import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/features/transactions/domain/payment_method.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction_template.dart';
import 'package:vittix_wallet/core/domain/tag.dart' as domain_tag;
import 'package:vittix_wallet/core/domain/attachment.dart' as domain_attachment;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:currency_text_input_formatter/currency_text_input_formatter.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/receipt/receipt_scanner_screen.dart';
import 'package:vittix_wallet/pdf/pdf_transaction_candidate.dart';
import 'package:vittix_wallet/core/utils/app_logger.dart';
import 'package:vittix_wallet/core/utils/duplicate_detector.dart';

class AddTransactionScreen extends ConsumerStatefulWidget {
  final domain.Transaction? existingTransaction;
  final domain.TransactionType? initialType;
  final double? initialAmount;
  final String? initialMerchant;

  const AddTransactionScreen({
    super.key,
    this.existingTransaction,
    this.initialType,
    this.initialAmount,
    this.initialMerchant,
  });

  @override
  ConsumerState<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState extends ConsumerState<AddTransactionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  domain.TransactionType _selectedType = domain.TransactionType.expense;
  Category? _selectedCategory;
  Account? _selectedAccount;
  DateTime _selectedDate = DateTime.now();
  bool _categorySuggested = false;

  domain_payee.Payee? _selectedPayee;
  PaymentMethod? _paymentMethod;
  List<domain_tag.Tag> _selectedTags = [];
  List<domain_attachment.Attachment> _attachments = [];

  late final CurrencyTextInputFormatter _amountFormatter;

  bool get _isEditing => widget.existingTransaction != null;

  @override
  void initState() {
    super.initState();

    final currency = ref.read(currencyProvider);
    final info = currencyData[currency]!;
    _amountFormatter = CurrencyTextInputFormatter.currency(
      locale: info.locale,
      symbol: info.symbol,
      decimalDigits: 0,
    );

    final tx = widget.existingTransaction;
    if (tx != null) {
      _amountController.text = _amountFormatter.formatDouble(tx.amount);
      _noteController.text = tx.note ?? '';
      _selectedType = tx.type;
      _selectedCategory = tx.category;
      _selectedAccount = tx.account;
      _selectedDate = tx.date;
      _selectedPayee = tx.payee;
      _paymentMethod = tx.paymentMethod;
      _selectedTags = List.from(tx.tags);
      _attachments = List.from(tx.attachments);
    } else {
      if (widget.initialType != null) {
        _selectedType = widget.initialType!;
      } else if (ref.read(lastSelectedTypeIsIncomeProvider)) {
        _selectedType = domain.TransactionType.income;
      }
      if (widget.initialAmount != null) {
        _amountController.text = _amountFormatter.formatDouble(
          widget.initialAmount!,
        );
      }
      if (widget.initialMerchant != null) {
        _noteController.text = widget.initialMerchant!;
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (pickedDate != null && pickedDate != _selectedDate) {
      setState(() {
        _selectedDate = pickedDate;
      });
    }
  }

  /// Look up the most commonly used category for notes matching [noteText]
  /// from past transactions and suggest it.
  Future<void> _pickTemplate() async {
    final repo = ref.read(transactionTemplateRepositoryProvider);
    final templates = await repo.watchTemplates().first;
    if (!mounted) return;
    if (templates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No templates yet. Fill in a transaction and tap "Save as template".',
          ),
        ),
      );
      return;
    }
    final picked = await showModalBottomSheet<TransactionTemplate>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final t in templates)
              ListTile(
                leading: Icon(
                  t.type == domain.TransactionType.income
                      ? Icons.arrow_downward
                      : Icons.arrow_upward,
                ),
                title: Text(t.name),
                subtitle: Text(
                  t.amount > 0 ? t.amount.toStringAsFixed(2) : 'Any amount',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete template',
                  onPressed: () async {
                    await repo.deleteTemplate(t.id);
                    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                  },
                ),
                onTap: () => Navigator.of(sheetContext).pop(t),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final categories = await ref
        .read(watchAllCategoriesUseCaseProvider)
        .call()
        .first;
    final accounts = await ref
        .read(watchAllAccountsUseCaseProvider)
        .call()
        .first;
    if (!mounted) return;
    setState(() {
      _selectedType = picked.type;
      if (picked.amount > 0) {
        _amountController.text = _amountFormatter.formatDouble(picked.amount);
      }
      _noteController.text = picked.note ?? '';
      _paymentMethod = picked.paymentMethod;
      for (final c in categories) {
        if (c.id == picked.categoryId) _selectedCategory = c;
      }
      for (final a in accounts) {
        if (a.id == picked.accountId) _selectedAccount = a;
      }
    });
  }

  Future<void> _saveAsTemplate() async {
    final category = _selectedCategory;
    final account = _selectedAccount;
    if (category == null || account == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick a category and account first.')),
      );
      return;
    }
    final nameController = TextEditingController(text: category.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Save as template'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          maxLength: 50,
          decoration: const InputDecoration(labelText: 'Template name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(nameController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final amount = _amountController.text.trim().isEmpty
        ? 0.0
        : _amountFormatter.getDouble();
    await ref
        .read(transactionTemplateRepositoryProvider)
        .addTemplate(
          TransactionTemplate(
            id: 0,
            name: name,
            type: _selectedType,
            amount: amount,
            categoryId: category.id,
            accountId: account.id,
            note: _noteController.text.trim().isEmpty
                ? null
                : _noteController.text.trim(),
            paymentMethod: _paymentMethod,
          ),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Template "$name" saved')));
  }

  Future<void> _suggestCategoryFromNote(String noteText) async {
    if (noteText.length < 3 || _isEditing || _categorySuggested) return;
    final query = noteText.toLowerCase();
    try {
      final recentStream = ref
          .read(watchRecentTransactionsUseCaseProvider)
          .call(limit: 200);
      final recentList = await recentStream.first;
      // Find transactions with similar notes
      final matching = recentList.where((tx) {
        final txNote = tx.note?.toLowerCase() ?? '';
        return txNote.contains(query) || query.contains(txNote);
      }).toList();
      if (matching.isEmpty) return;
      // Count category frequency
      final categoryCount = <int, int>{};
      Category? bestCategory;
      int bestCount = 0;
      for (final tx in matching) {
        final count = (categoryCount[tx.category.id] ?? 0) + 1;
        categoryCount[tx.category.id] = count;
        if (count > bestCount) {
          bestCount = count;
          bestCategory = tx.category;
        }
      }
      if (bestCategory != null &&
          _selectedCategory?.id != bestCategory.id &&
          mounted) {
        setState(() {
          _selectedCategory = bestCategory;
          _categorySuggested = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Category auto-set to "${bestCategory.name}" based on similar notes',
            ),
            duration: const Duration(seconds: 2),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () {
                setState(() {
                  _selectedCategory = null;
                  _categorySuggested = false;
                });
              },
            ),
          ),
        );
      }
    } on Exception catch (error, stackTrace) {
      // Convenience feature: never block saving a transaction because of it,
      // but keep the failure visible in debug builds.
      AppLogger.warn('Category suggestion failed', error, stackTrace);
    }
  }

  void _saveForm() async {
    if (_formKey.currentState!.validate()) {
      final amount = _amountFormatter.getDouble();
      if (_selectedCategory == null || _selectedAccount == null) {
        return;
      }

      final existing = widget.existingTransaction;

      final transaction = domain.Transaction(
        id: existing?.id ?? 0,
        amount: amount,
        date: _selectedDate,
        note: _noteController.text.isEmpty ? null : _noteController.text,
        type: _selectedType,
        category: _selectedCategory!,
        account: _selectedAccount!,
        payee: _selectedPayee,
        tags: _selectedTags,
        attachments: _attachments,
        paymentMethod: _paymentMethod,
        createdAt: existing?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      if (_isEditing) {
        await ref.read(updateTransactionUseCaseProvider).call(transaction);
      } else {
        // Duplicate detection: check recent transactions for same amount, date, account
        final recentStream = ref
            .read(watchRecentTransactionsUseCaseProvider)
            .call(limit: 50);
        final recentList = await recentStream.first;
        // Shared rule (see duplicate_detector.dart) so manual, SMS and PDF entry
        // all warn about duplicates the same way.
        final isDuplicate = looksLikeDuplicate(transaction, recentList);

        if (isDuplicate && mounted) {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              icon: const Icon(
                Icons.warning_amber_rounded,
                color: Colors.orange,
                size: 40,
              ),
              title: const Text('Possible Duplicate'),
              content: const Text(
                'A transaction with the same amount, date, and account already exists. Add it anyway?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Add Anyway'),
                ),
              ],
            ),
          );
          if (confirmed != true) return;
        }

        await ref.read(addTransactionUseCaseProvider).call(transaction);
        ref
            .read(lastSelectedTypeIsIncomeProvider.notifier)
            .update(_selectedType == domain.TransactionType.income);
        ref
            .read(lastSelectedAccountIdProvider.notifier)
            .updateLastSelectedAccountId(_selectedAccount!.id);
        ref
            .read(lastSelectedCategoryIdProvider.notifier)
            .updateLastSelectedCategoryId(_selectedCategory!.id);
      }
      if (mounted) Navigator.of(context).pop();
    }
  }

  /// Opens the receipt scanner and, if a receipt is parsed, prefills this
  /// manual entry form with the extracted amount, merchant and type.
  Future<void> _scanReceipt() async {
    final candidate = await Navigator.of(context).push<PdfTransactionCandidate>(
      MaterialPageRoute<PdfTransactionCandidate>(
        builder: (_) => const ReceiptScannerScreen(returnResult: true),
      ),
    );
    if (candidate == null || !mounted) return;

    setState(() {
      if (candidate.amount > 0) {
        _amountController.text = _amountFormatter.formatDouble(
          candidate.amount,
        );
      }
      if (candidate.merchant.isNotEmpty) {
        _noteController.text = candidate.merchant;
      }
      _selectedType = candidate.type;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Receipt scanned. Review the details and save.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // An edited transaction may point at an archived account or category;
    // keep those selectable so the form can still show and save it.
    final categories = ref
        .watch(watchAllCategoriesUseCaseProvider)
        .call(includeArchived: _isEditing);
    final accounts = ref
        .watch(watchAllAccountsUseCaseProvider)
        .call(includeArchived: _isEditing);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Transaction' : 'Add Transaction'),
        actions: [
          if (!_isEditing)
            IconButton(
              icon: const Icon(Icons.bookmarks_outlined),
              tooltip: 'Use a template',
              onPressed: _pickTemplate,
            ),
          IconButton(
            icon: const Icon(Icons.bookmark_add_outlined),
            tooltip: 'Save as template',
            onPressed: _saveAsTemplate,
          ),
          IconButton(icon: const Icon(Icons.check), onPressed: _saveForm),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              // Type Toggle
              SegmentedButton<domain.TransactionType>(
                segments: const [
                  ButtonSegment(
                    value: domain.TransactionType.expense,
                    label: Text('Expense'),
                  ),
                  ButtonSegment(
                    value: domain.TransactionType.income,
                    label: Text('Income'),
                  ),
                ],
                selected: {_selectedType},
                onSelectionChanged: (newSelection) {
                  setState(() {
                    _selectedType = newSelection.first;
                  });
                },
              ),
              const SizedBox(height: 4),

              // Small link to scan a receipt instead of typing the details.
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _scanReceipt,
                  icon: const Icon(Icons.document_scanner_outlined, size: 16),
                  label: const Text('Scan Receipt'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Amount
              TextFormField(
                controller: _amountController,
                decoration: const InputDecoration(
                  labelText: 'Amount',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
                autofocus: !_isEditing,
                keyboardType: TextInputType.number,
                inputFormatters: [_amountFormatter],
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter an amount.';
                  }
                  final amount = _amountFormatter.getDouble();
                  if (amount <= 0) {
                    return 'Please enter a valid amount greater than 0.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Account
              StreamBuilder<List<Account>>(
                stream: accounts,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final accountList = snapshot.data!;

                  if (accountList.isEmpty) {
                    return DropdownButtonFormField<Account>(
                      initialValue: null,
                      decoration: const InputDecoration(
                        labelText: 'Account',
                        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                      ),
                      items: const [],
                      onChanged: null,
                      validator: (value) => 'Please create an account first.',
                    );
                  }

                  if (_selectedAccount == null) {
                    final lastId = ref.read(lastSelectedAccountIdProvider);
                    if (lastId != null) {
                      _selectedAccount = accountList
                          .where((a) => a.id == lastId)
                          .firstOrNull;
                    }
                    _selectedAccount ??=
                        accountList
                            .where((a) => a.type == AccountType.cash)
                            .firstOrNull ??
                        accountList.first;
                  }

                  // Ensure selected account is actually in the list, otherwise use the first available
                  Account? accountDropdownValue = _selectedAccount;
                  if (accountDropdownValue != null) {
                    accountDropdownValue = accountList
                        .where((a) => a.id == accountDropdownValue!.id)
                        .firstOrNull;
                    accountDropdownValue ??= accountList.first;
                  }

                  return DropdownButtonFormField<Account>(
                    initialValue: accountDropdownValue,
                    decoration: const InputDecoration(
                      labelText: 'Account',
                      prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                    ),
                    items: accountList.map((account) {
                      return DropdownMenuItem(
                        value: account,
                        child: Row(
                          children: [
                            Icon(account.icon, color: account.color),
                            const SizedBox(width: 8),
                            Text('${account.name} (${account.type.label})'),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (value) =>
                        setState(() => _selectedAccount = value),
                    validator: (value) =>
                        value == null ? 'Please select an account.' : null,
                  );
                },
              ),
              const SizedBox(height: 16),

              // Category
              StreamBuilder<List<Category>>(
                stream: categories,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final rawCategories = snapshot.data!;

                  if (rawCategories.isEmpty) {
                    return DropdownButtonFormField<Category>(
                      initialValue: null,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        prefixIcon: Icon(Icons.category),
                      ),
                      items: const [],
                      onChanged: null,
                      validator: (value) => 'Please create a category first.',
                    );
                  }

                  // Flatten categories hierarchically
                  final topLevel = rawCategories
                      .where((c) => c.parentId == null)
                      .toList();
                  final categoryList = <Category>[];
                  for (final parent in topLevel) {
                    categoryList.add(parent);
                    categoryList.addAll(
                      rawCategories.where((c) => c.parentId == parent.id),
                    );
                  }
                  for (final cat in rawCategories) {
                    if (cat.parentId != null &&
                        !topLevel.any((p) => p.id == cat.parentId)) {
                      categoryList.add(cat);
                    }
                  }

                  // Find active category matching the value
                  Category? dropdownValue;
                  if (_selectedCategory == null && !_isEditing) {
                    final lastId = ref.read(lastSelectedCategoryIdProvider);
                    if (lastId != null) {
                      _selectedCategory = categoryList
                          .where((c) => c.id == lastId)
                          .firstOrNull;
                    }
                  }

                  if (_selectedCategory != null) {
                    dropdownValue = categoryList
                        .where((c) => c.id == _selectedCategory!.id)
                        .firstOrNull;
                    if (dropdownValue == null && categoryList.isNotEmpty) {
                      // Fallback if the selected category is not in the list
                      dropdownValue = categoryList.first;
                    }
                  }

                  return DropdownButtonFormField<Category>(
                    initialValue: dropdownValue,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      prefixIcon: Icon(Icons.category),
                    ),
                    items: categoryList.map((category) {
                      final isSub = category.parentId != null;
                      return DropdownMenuItem(
                        value: category,
                        child: Row(
                          children: [
                            if (isSub) ...[
                              const SizedBox(width: 16),
                              Text(
                                '↳ ',
                                style: TextStyle(color: Colors.grey[500]),
                              ),
                            ],
                            Icon(
                              category.icon,
                              color: category.color,
                              size: isSub ? 16 : 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              category.name,
                              style: TextStyle(
                                fontWeight: isSub
                                    ? FontWeight.normal
                                    : FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      setState(() {
                        _selectedCategory = value;
                      });
                    },
                    validator: (value) =>
                        value == null ? 'Please select a category.' : null,
                  );
                },
              ),
              const SizedBox(height: 16),

              // Date
              TextFormField(
                readOnly: true,
                decoration: InputDecoration(
                  labelText: 'Date',
                  prefixIcon: const Icon(Icons.calendar_today),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.edit_calendar),
                    onPressed: _pickDate,
                  ),
                ),
                controller: TextEditingController(
                  text: DateFormat.yMMMd().format(_selectedDate),
                ),
                onTap: _pickDate,
              ),
              const SizedBox(height: 16),

              DropdownButtonFormField<PaymentMethod?>(
                initialValue: _paymentMethod,
                decoration: const InputDecoration(
                  labelText: 'Payment method (Optional)',
                  prefixIcon: Icon(Icons.payment),
                ),
                items: [
                  const DropdownMenuItem<PaymentMethod?>(
                    value: null,
                    child: Text('Not specified'),
                  ),
                  ...PaymentMethod.values.map(
                    (m) => DropdownMenuItem<PaymentMethod?>(
                      value: m,
                      child: Text(m.label),
                    ),
                  ),
                ],
                onChanged: (value) => setState(() => _paymentMethod = value),
              ),
              const SizedBox(height: 16),

              // Note
              TextFormField(
                controller: _noteController,
                decoration: const InputDecoration(
                  labelText: 'Note (Optional)',
                  prefixIcon: Icon(Icons.note),
                ),
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (value) {
                  _suggestCategoryFromNote(value);
                },
              ),
              const SizedBox(height: 16),
              // Payee and tag pickers are hidden until their data sources
              // exist (they only ever offered an empty list), and the mock
              // "Add Attachment" button that saved dummy file names is gone.
              // Existing values are preserved when editing.
              if (_attachments.isNotEmpty) ...[
                const SizedBox(height: 16),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Attachments',
                    prefixIcon: Icon(Icons.attachment),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _attachments
                        .map((a) => Text(a.filePath))
                        .toList(),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saveForm,
                icon: const Icon(Icons.check),
                label: Text(_isEditing ? 'Save changes' : 'Save transaction'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
