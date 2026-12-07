import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/statements/cleer_pdf.dart' deferred as pdf;
import 'package:cleer/ui/statements/pdf_actions.dart';
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

final _books = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((
  ref,
  month,
) async {
  final data = await runGrowth(
    ref.watch(growthRepositoryProvider),
    'businessBooks',
    {'month': month},
  );
  return Map<String, dynamic>.from(data as Map);
});

DateTime _lagosToday() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 1));
  return DateTime(now.year, now.month, now.day);
}

class BusinessBooksScreen extends HookConsumerWidget {
  const BusinessBooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = _lagosToday();
    final months = List.generate(
      12,
      (i) => DateTime(today.year, today.month - i),
    );
    final format = DateFormat('yyyy-MM', 'en');
    final selected = useState(format.format(months.first));
    final month = selected.value;
    final monthLabel = DateFormat(
      'MMMM yyyy',
    ).format(DateTime.parse('$month-01'));
    final books = ref.watch(_books(month));
    final account = ref.watch(userProfileProvider).value;
    final holder = [
      account?.firstName,
      account?.lastName,
    ].whereType<String>().join(' ').trim();

    return Scaffold(
      appBar: AppBar(title: Text(tr.businessMyBooks)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 630),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              DropdownButtonFormField<String>(
                initialValue: month,
                decoration: InputDecoration(labelText: tr.businessBooksMonth),
                items: [
                  for (final date in months)
                    DropdownMenuItem(
                      value: format.format(date),
                      child: Text(DateFormat('MMMM yyyy').format(date)),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) selected.value = value;
                },
              ),
              const SizedBox(height: 16),
              ...books.when(
                loading: () => [const LinearProgressIndicator()],
                error: (error, _) => [
                  Text(failureText(error)),
                  TextButton(
                    onPressed: () => ref.invalidate(_books(month)),
                    child: Text(tr.businessRetry),
                  ),
                ],
                data: (data) {
                  final sales = List<Map>.from(data['rows'] as List);
                  final expenses = List<Map>.from(data['expenses'] as List);
                  return [
                    Card(
                      child: Column(
                        children: [
                          ListTile(
                            title: Text(tr.businessSalesPaid),
                            trailing: Text(naira(data['moneyIn'] as num)),
                          ),
                          ListTile(
                            title: Text(tr.businessExpensesRecorded),
                            trailing: Text(naira(data['expenseTotal'] as num)),
                          ),
                          const Divider(height: 1),
                          // Profit is simply what was paid to you minus what you spent, both shown above.
                          Builder(builder: (context) {
                            final profit = (data['moneyIn'] as num) - (data['expenseTotal'] as num);
                            return ListTile(
                              key: const ValueKey('books-profit'),
                              title: Text(profit < 0 ? tr.businessBooksLoss : tr.businessBooksProfit, style: const TextStyle(fontWeight: FontWeight.w600)),
                              trailing: Text(
                                profit < 0 ? '-${naira(-profit)}' : naira(profit),
                                style: TextStyle(fontWeight: FontWeight.w700, color: profit < 0 ? Theme.of(context).colorScheme.error : null),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(tr.businessBooksScope),
                    if (data['hasEstimatedDates'] == true) ...[
                      const SizedBox(height: 6),
                      Text(tr.businessOlderPayoutDates),
                    ],
                    const SizedBox(height: 20),
                    if (sales.isNotEmpty)
                      PdfActions(
                        title: tr.businessSalesStatement,
                        filename: 'cleer-sales-$month.pdf',
                        buildPdf: () => pdf.loadLibrary().then((_) => pdf.CleerPdf.statement(
                          data,
                          holderName: holder.isEmpty ? tr.cleerAccount : holder,
                          monthLabel: monthLabel,
                          salesOnly: true,
                        )),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      tr.businessSalesPaid,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (sales.isEmpty)
                      ListTile(title: Text(tr.businessNoSales)),
                    for (final sale in sales)
                      ListTile(
                        title: Text(sale['title'] as String),
                        subtitle: Text(
                          DateFormat('d MMM').format(
                            DateTime.parse(
                              sale['at'] as String,
                            ).toUtc().add(const Duration(hours: 1)),
                          ),
                        ),
                        trailing: Text(naira(sale['amount'] as num)),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      tr.businessExpensesRecorded,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (expenses.isEmpty)
                      ListTile(title: Text(tr.businessNoExpenses)),
                    for (final expense in expenses)
                      ListTile(
                        title: Text(expense['description'] as String),
                        subtitle: Text(
                          DateFormat('d MMM').format(
                            DateTime.parse(expense['spentOn'] as String),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(naira(expense['amount'] as num)),
                            IconButton(
                              tooltip: tr.businessRemoveExpense,
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (dialog) => AlertDialog(
                                    title: Text(tr.businessRemoveExpense),
                                    content: Text(tr.businessRemoveExpenseHelp),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(dialog),
                                        child: Text(tr.cancel),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, true),
                                        child: Text(tr.remove),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed != true || !context.mounted)
                                  return;
                                try {
                                  await runGrowth(
                                    ref.read(growthRepositoryProvider),
                                    'removeBusinessExpense',
                                    {'id': expense['id']},
                                  );
                                  if (context.mounted)
                                    ref.invalidate(_books(month));
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(failureText(e))),
                                    );
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                  ];
                },
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: Text(tr.businessAddExpense),
                onPressed: () async {
                  final spentOn = await showDialog<DateTime>(
                    context: context,
                    builder: (_) =>
                        _ExpenseDialog(month: DateTime.parse('$month-01')),
                  );
                  if (spentOn != null && context.mounted) {
                    selected.value = format.format(spentOn);
                    ref.invalidate(_books(selected.value));
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpenseDialog extends HookConsumerWidget {
  const _ExpenseDialog({required this.month});

  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final description = useTextEditingController();
    final amount = useTextEditingController();
    useListenable(description);
    useListenable(amount);
    final today = _lagosToday();
    final lastDay = DateTime(month.year, month.month + 1, 0);
    final latest = lastDay.isAfter(today) ? today : lastDay;
    final date = useState(latest);
    final requestId = useRef(const Uuid().v4());
    final busy = useState(false);
    final error = useState<String?>(null);
    final value = amount.text.trim();
    final kobo = RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(value)
        ? (double.parse(value) * 100).round()
        : 0;
    final ready =
        description.text.trim().isNotEmpty && kobo > 0 && kobo <= 2147483647;

    return AlertDialog(
      scrollable: true,
      title: Text(tr.businessAddExpense),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: description,
            enabled: !busy.value,
            maxLength: 160,
            decoration: InputDecoration(
              labelText: tr.businessExpenseDescription,
            ),
          ),
          TextField(
            controller: amount,
            enabled: !busy.value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr.amount, prefixText: '₦'),
          ),
          TextButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(DateFormat('d MMM yyyy').format(date.value)),
            onPressed: busy.value
                ? null
                : () async {
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: month,
                      lastDate: latest,
                      initialDate: date.value,
                    );
                    if (picked != null && context.mounted) date.value = picked;
                  },
          ),
          if (error.value != null) Text(error.value!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy.value ? null : () => Navigator.pop(context),
          child: Text(tr.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: !ready || busy.value
              ? null
              : () async {
                  busy.value = true;
                  error.value = null;
                  try {
                    await runGrowth(
                      ref.read(growthRepositoryProvider),
                      'saveBusinessExpense',
                      {
                        'requestId': requestId.value,
                        'description': description.text.trim(),
                        'spentOn': DateFormat(
                          'yyyy-MM-dd',
                          'en',
                        ).format(date.value),
                        'amountKobo': kobo,
                      },
                    );
                    if (context.mounted) Navigator.pop(context, date.value);
                  } catch (e) {
                    if (context.mounted) error.value = failureText(e);
                  } finally {
                    if (context.mounted) busy.value = false;
                  }
                },
          child: Text(tr.save),
        ),
      ],
    );
  }
}
