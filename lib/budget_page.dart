import 'package:flutter/material.dart';

import 'ledger_page.dart';
import 'savings_forms.dart';
import 'savings_store.dart';

Future<void> showBudgetPage(BuildContext context, SavingsStore store) =>
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => _BudgetPage(store: store)));

class _BudgetPage extends StatefulWidget {
  const _BudgetPage({required this.store});
  final SavingsStore store;

  @override
  State<_BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<_BudgetPage> {
  late DateTime _month = DateTime(
    widget.store.today.year,
    widget.store.today.month,
  );
  late Future<List<BudgetLine>> _lines = widget.store.readBudgetMonth(_month);

  void _reload([int offset = 0]) {
    setState(() {
      _month = DateTime(_month.year, _month.month + offset);
      _lines = widget.store.readBudgetMonth(_month);
    });
  }

  Future<void> _edit([BudgetLine? line]) async {
    final form = GlobalKey<FormState>();
    var name = line?.name ?? '';
    var limit = line?.limit?.toString() ?? '';
    try {
      final data = await showDialog<({String name, int? limit})>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: Text(line == null ? 'Thêm danh mục' : 'Sửa ngân sách'),
            content: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: name,
                    onChanged: (value) => name = value,
                    maxLength: 64,
                    decoration: const InputDecoration(
                      labelText: 'Tên danh mục',
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Nhập tên danh mục.'
                        : null,
                  ),
                  TextFormField(
                    initialValue: limit,
                    onChanged: (value) => limit = value,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Hạn mức tháng (đ)',
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? null
                        : validateVnd(value),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () {
                  if (form.currentState!.validate()) {
                    Navigator.pop(context, (
                      name: name,
                      limit: parseVnd(limit),
                    ));
                  }
                },
                child: const Text('Lưu'),
              ),
            ],
          );
        },
      );
      if (data == null || !mounted) return;
      await widget.store.saveBudgetCategory(
        data.name,
        id: line?.id,
        budget: (month: _month, limit: data.limit),
      );
      if (mounted) _reload();
    } on SavingsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _remove(BudgetLine line) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Xóa danh mục ${line.name}?'),
        content: const Text(
          'App sẽ xóa các hạn mức của danh mục khi chưa có giao dịch liên kết.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa danh mục'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await widget.store.removeBudgetCategory(line.id!);
      if (mounted) _reload();
    } on SavingsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _open(BudgetLine line) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LedgerPage(
          store: widget.store,
          expenseCategory: line.id,
          expenseCategoryName: line.name,
          initialRange: DateTimeRange(
            start: _month,
            end: DateTime(_month.year, _month.month + 1, 0),
          ),
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ngân sách theo danh mục'),
        actions: [
          IconButton(
            tooltip: 'Thêm danh mục',
            onPressed: _edit,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Tháng trước',
                onPressed: () => _reload(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                MaterialLocalizations.of(context).formatMonthYear(_month),
                style: theme.textTheme.titleLarge,
              ),
              IconButton(
                tooltip: 'Tháng sau',
                onPressed: () => _reload(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<BudgetLine>>(
            future: _lines,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: _reload,
                  child: const Text('Thử tải ngân sách'),
                );
              }
              final lines = snapshot.data;
              if (lines == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (lines.length == 1)
                    OutlinedButton.icon(
                      onPressed: _edit,
                      icon: const Icon(Icons.add),
                      label: const Text('Tạo danh mục đầu tiên'),
                    ),
                  for (final line in lines)
                    Card.outlined(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              onTap: () => _open(line),
                              title: Text(line.name),
                              subtitle: Text('Đã chi ${formatVnd(line.spent)}'),
                              trailing: line.id == null
                                  ? const Icon(Icons.chevron_right)
                                  : PopupMenuButton<bool>(
                                      tooltip: 'Tùy chọn danh mục',
                                      onSelected: (remove) =>
                                          remove ? _remove(line) : _edit(line),
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: false,
                                          child: Text(
                                            'Sửa danh mục và hạn mức',
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: true,
                                          child: Text('Xóa danh mục'),
                                        ),
                                      ],
                                    ),
                            ),
                            if (line.limit case final limit?)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  10,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    InkWell(
                                      onTap: () => _open(line),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        child: LinearProgressIndicator(
                                          semanticsLabel:
                                              'Xem giao dịch ${line.name}',
                                          value: (line.spent / limit).clamp(
                                            0.0,
                                            1.0,
                                          ),
                                          color: line.spent >= limit
                                              ? theme.colorScheme.error
                                              : null,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      line.spent > limit
                                          ? 'Vượt ${formatVnd(line.spent - limit)}'
                                          : (line.spent * 5 >= limit * 4
                                                    ? 'Sắp chạm hạn mức · còn '
                                                    : 'Còn ') +
                                                formatVnd(limit - line.spent),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
