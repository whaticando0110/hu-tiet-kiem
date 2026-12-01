import 'package:flutter/material.dart';

import 'savings_forms.dart';
import 'savings_store.dart';

class LedgerPage extends StatefulWidget {
  const LedgerPage({
    super.key,
    required this.store,
    this.jar,
    this.initialRange,
    this.externalOnly = false,
    this.embedded = false,
    this.onChanged,
    this.expenseCategory,
    this.expenseCategoryName,
  });

  final SavingsStore store;
  final SavingsJar? jar;
  final DateTimeRange? initialRange;
  final bool externalOnly;
  final bool embedded;
  final VoidCallback? onChanged;
  final String? expenseCategory;
  final String? expenseCategoryName;

  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> {
  late _LedgerFilters _filters = _LedgerFilters(range: widget.initialRange);
  late Future<List<LedgerEntry>> _entries = _read();
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<LedgerEntry>> _read() => widget.store.readTransactions(
    jarId: widget.jar?.id ?? _filters.jar?.id,
    kind: _filters.kind,
    from: _filters.range?.start,
    through: _filters.range?.end,
    externalOnly: widget.externalOnly,
    onlyExpenses: widget.expenseCategoryName != null,
    expenseCategory: widget.expenseCategory,
  );

  void _refresh() {
    final entries = _read();
    setState(() {
      _entries = entries;
    });
  }

  Future<void> _reverse(LedgerEntry entry) async {
    SavingsOverview overview;
    try {
      overview = await widget.store.readOverview();
    } catch (_) {
      if (mounted) _notice('Không đọc được số dư để xem trước.');
      return;
    }
    if (!mounted) return;
    final sourceBalance = overview.balanceForAccount(
      entry.destinationAccountId,
    );
    final destinationBalance = overview.balanceForAccount(
      entry.sourceAccountId,
    );
    final saved = await showActionDialog(
      context,
      title: 'Hủy giao dịch này?',
      details: [
        'Ghi bút toán đảo ${formatVnd(entry.amount)} từ ${entry.destination} đến ${entry.source}.',
        if (sourceBalance != null && sourceBalance < entry.amount)
          'Số dư ${entry.destination} hiện có ${formatVnd(sourceBalance)}, không đủ để hủy.'
        else ...[
          if (sourceBalance != null)
            '${entry.destination} sau khi hủy: ${formatVnd(sourceBalance - entry.amount)}',
          if (destinationBalance != null)
            '${entry.source} sau khi hủy: ${formatVnd(destinationBalance + entry.amount)}',
        ],
      ].join('\n'),
      action: 'Xác nhận hủy',
      reversal: true,
      onConfirm: (_, reason) => widget.store.reverse(entry.id, reason: reason),
    );
    if (mounted && saved) {
      _refresh();
      widget.onChanged?.call();
    }
  }

  Future<void> _editNote(LedgerEntry entry) async {
    final saved = await showActionDialog(
      context,
      title: 'Sửa ghi chú giao dịch',
      details: '${entry.kind.label} · ${formatVnd(entry.amount)}',
      action: 'Lưu ghi chú',
      editNote: true,
      initialNote: entry.note,
      onConfirm: (_, note) => widget.store.updateLedgerNote(entry.id, note),
    );
    if (mounted && saved) _refresh();
  }

  Future<void> _openRelated(LedgerEntry entry) async {
    try {
      final related = await widget.store.readTransactions(
        jarId: widget.jar?.id ?? _filters.jar?.id,
        relatedTo: entry.reversalOf ?? entry.id,
        externalOnly: widget.externalOnly,
      );
      if (!mounted) return;
      final other = related.where((item) => item.id != entry.id).firstOrNull;
      if (other == null) {
        _notice('Không tìm thấy giao dịch liên quan.');
        return;
      }
      final locale = MaterialLocalizations.of(context);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(other.kind.label),
          content: Text(
            [
              '${other.source} → ${other.destination}',
              formatVnd(other.amount),
              locale.formatShortDate(other.createdAt),
              if (other.reversalReason case final reason?) 'Lý do hủy: $reason',
            ].join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) _notice('Không mở được giao dịch liên quan.');
    }
  }

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _openFilters() async {
    try {
      final jars =
          widget.jar == null &&
              !widget.externalOnly &&
              widget.expenseCategoryName == null
          ? (await widget.store.readOverview()).jars
          : <SavingsJar>[];
      if (!mounted) return;
      final selected = await showModalBottomSheet<_LedgerFilters>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _FilterSheet(
          filters: _filters,
          jars: jars,
          showAccount:
              widget.jar == null &&
              !widget.externalOnly &&
              widget.expenseCategoryName == null,
          today: widget.store.today,
        ),
      );
      if (mounted && selected != null) _applyFilters(selected);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Không mở được bộ lọc.')));
      }
    }
  }

  void _applyFilters(_LedgerFilters selected) {
    setState(() {
      _filters = selected;
      _entries = _read();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.expenseCategoryName ??
            (widget.externalOnly
                ? 'Nạp và chi theo kỳ'
                : widget.embedded
                ? 'Lịch sử giao dịch'
                : widget.jar == null
                ? 'Giao dịch của ví'
                : 'Giao dịch của hũ'),
      ),
      actions: [
        IconButton(
          onPressed: _openFilters,
          tooltip: 'Bộ lọc',
          icon: const Icon(Icons.filter_list_rounded),
        ),
      ],
    ),
    body: FutureBuilder<List<LedgerEntry>>(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: OutlinedButton(
              onPressed: _refresh,
              child: const Text('Thử tải giao dịch'),
            ),
          );
        }
        final term = _search.text.trim().toLowerCase();
        final entries = snapshot.data!.where((entry) {
          if (term.isEmpty) return true;
          return [
            entry.note ?? '',
            entry.reversalReason ?? '',
            entry.kind.label,
            entry.source,
            entry.destination,
            entry.amount.toString(),
            formatVnd(entry.amount),
          ].any((value) => value.toLowerCase().contains(term));
        }).toList();
        final locale = MaterialLocalizations.of(context);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                  child: TextField(
                    key: const Key('ledger-search'),
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Tìm ghi chú, hũ hoặc số tiền',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Xóa tìm kiếm',
                              onPressed: () => setState(_search.clear),
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  ),
                ),
                if (_filters.active)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _filters.summary(context),
                            key: const Key('ledger-filter-summary'),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Xóa bộ lọc',
                          onPressed: () =>
                              _applyFilters(const _LedgerFilters()),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: entries.isEmpty
                      ? Center(
                          child: Text(
                            _filters.active || term.isNotEmpty
                                ? 'Không có giao dịch phù hợp.'
                                : 'Chưa có giao dịch.',
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                          itemCount: entries.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemBuilder: (context, index) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (index == 0 ||
                                  !DateUtils.isSameDay(
                                    entries[index - 1].createdAt,
                                    entries[index].createdAt,
                                  ))
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 4,
                                    bottom: 6,
                                  ),
                                  child: Text(
                                    locale.formatFullDate(
                                      entries[index].createdAt,
                                    ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge,
                                  ),
                                ),
                              _LedgerCard(
                                entry: entries[index],
                                onReverse: _reverse,
                                onEditNote: _editNote,
                                onRelated: _openRelated,
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _LedgerFilters {
  const _LedgerFilters({this.jar, this.kind, this.range});

  final SavingsJar? jar;
  final LedgerKind? kind;
  final DateTimeRange? range;

  bool get active => jar != null || kind != null || range != null;

  String summary(BuildContext context) => [
    if (jar case final jar?) jar.name,
    if (kind case final kind?) kind.label,
    if (range case final range?) _formatRange(context, range),
  ].join(' · ');
}

String _formatRange(BuildContext context, DateTimeRange range) {
  final localizations = MaterialLocalizations.of(context);
  return '${localizations.formatShortDate(range.start)} – ${localizations.formatShortDate(range.end)}';
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.filters,
    required this.jars,
    required this.showAccount,
    required this.today,
  });

  final _LedgerFilters filters;
  final List<SavingsJar> jars;
  final bool showAccount;
  final DateTime today;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late int? _account = widget.filters.jar?.id;
  late LedgerKind? _kind = widget.filters.kind;
  late DateTimeRange? _range = widget.filters.range;

  Future<void> _pickRange() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(9999, 12, 31),
      currentDate: widget.today,
      initialDateRange: _range,
      helpText: 'Khoảng ngày giao dịch',
    );
    if (mounted && selected != null) {
      setState(() {
        _range = selected;
      });
    }
  }

  void _apply() {
    SavingsJar? jar;
    for (final item in widget.jars) {
      if (item.id == _account) jar = item;
    }
    Navigator.of(context)
        .pop(_LedgerFilters(jar: jar, kind: _kind, range: _range));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Bộ lọc giao dịch',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          if (widget.showAccount) ...[
            DropdownButtonFormField<int>(
              key: const Key('ledger-account-filter'),
              initialValue: _account,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tài khoản'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Ví mô phỏng')),
                for (final jar in widget.jars)
                  DropdownMenuItem(
                    value: jar.id,
                    child: Text(
                      jar.archived ? '${jar.name} · Đã lưu trữ' : jar.name,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() {
                _account = id;
              }),
            ),
            const SizedBox(height: 12),
          ],
          DropdownButtonFormField<LedgerKind>(
            key: const Key('ledger-kind-filter'),
            initialValue: _kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Loại giao dịch'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Tất cả loại')),
              for (final kind in LedgerKind.values)
                DropdownMenuItem(value: kind, child: Text(kind.label)),
            ],
            onChanged: (kind) => setState(() {
              _kind = kind;
            }),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range_outlined),
            label: Text(
              _range == null
                  ? 'Chọn khoảng ngày'
                  : _formatRange(context, _range!),
            ),
          ),
          if (_range != null)
            TextButton(
              onPressed: () => setState(() {
                _range = null;
              }),
              child: const Text('Bỏ khoảng ngày'),
            ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _apply, child: const Text('Áp dụng bộ lọc')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(const _LedgerFilters()),
            child: const Text('Xóa bộ lọc'),
          ),
        ],
      ),
    ),
  );
}

class _LedgerCard extends StatelessWidget {
  const _LedgerCard({
    required this.entry,
    required this.onReverse,
    required this.onEditNote,
    required this.onRelated,
  });

  final LedgerEntry entry;
  final ValueChanged<LedgerEntry> onReverse;
  final ValueChanged<LedgerEntry> onEditNote;
  final ValueChanged<LedgerEntry> onRelated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = MaterialLocalizations.of(context);
    final date = locale.formatShortDate(entry.createdAt);
    final time = locale.formatTimeOfDay(
      TimeOfDay.fromDateTime(entry.createdAt),
    );
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              runSpacing: 4,
              children: [
                Text(entry.kind.label, style: theme.textTheme.titleMedium),
                Text(
                  formatVnd(entry.amount),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('${entry.source} → ${entry.destination}'),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$date · $time',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Sửa ghi chú',
                  icon: const Icon(Icons.edit_note),
                  onPressed: () => onEditNote(entry),
                ),
                if (entry.reversed || entry.reversalOf != null)
                  IconButton(
                    tooltip: entry.reversed
                        ? 'Xem bút toán đảo'
                        : 'Xem giao dịch gốc',
                    icon: const Icon(Icons.link),
                    onPressed: () => onRelated(entry),
                  ),
              ],
            ),
            if (entry.note case final note?) Text('Ghi chú: $note'),
            if (entry.reversalReason case final reason?)
              Text('Lý do hủy: $reason'),
            if (entry.reversed)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Đã hủy'),
              )
            else if (entry.canReverse)
              TextButton(
                onPressed: () => onReverse(entry),
                child: const Text('Hủy giao dịch'),
              )
            else if (entry.hasArchivedJar && entry.reversalOf == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Hũ đang lưu trữ'),
              ),
          ],
        ),
      ),
    );
  }
}
