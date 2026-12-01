import 'package:flutter/material.dart';

import 'savings_forms.dart';
import 'savings_store.dart';

Future<void> showSavingsRules(BuildContext context, SavingsStore store) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _SavingsRulesPage(store: store)),
    );

typedef _RulesData = ({
  List<SavingsJar> jars,
  List<SplitLine> split,
  Roundup? rounding,
  List<PeriodicRule> periodic,
  List<PeriodicDue> dues,
  int balance,
});

class _SavingsRulesPage extends StatefulWidget {
  const _SavingsRulesPage({required this.store});
  final SavingsStore store;

  @override
  State<_SavingsRulesPage> createState() => _SavingsRulesPageState();
}

class _SavingsRulesPageState extends State<_SavingsRulesPage> {
  late Future<_RulesData> _data = _load();
  bool _working = false;

  Future<_RulesData> _load() async {
    final overview = await widget.store.readOverview();
    return (
      jars: overview.jars.where((jar) => !jar.archived).toList(),
      balance: overview.walletBalance,
      split: await widget.store.readSplitRules(),
      rounding: await widget.store.readRoundup(),
      periodic: await widget.store.readPeriodicRules(),
      dues: await widget.store.readDues(),
    );
  }

  Future<void> _save(Future<void> Function() operation) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await operation();
    } on SavingsException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Chưa lưu được quy tắc.')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
          _data = _load();
        });
      }
    }
  }

  Future<void> _confirmDue(PeriodicDue due, int available) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Góp kỳ hôm nay?'),
        content: Text(
          '${due.jar.name} nhận ${formatVnd(due.amount)}. Ví còn ${formatVnd(available - due.amount)}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận góp'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _save(() => widget.store.postPeriodic(due));
    }
  }

  Future<void> _split(_RulesData data, [SplitLine? editing]) async {
    final options = data.jars
        .where(
          (jar) =>
              jar.id == editing?.jarId ||
              !data.split.any((rule) => rule.jarId == jar.id),
        )
        .toList();
    if (options.isEmpty) return;
    var amount = editing == null
        ? ''
        : (editing.percent > 0 ? editing.percent : editing.amount).toString();
    var jarId = options.any((jar) => jar.id == editing?.jarId)
        ? editing!.jarId
        : options.first.id;
    var percent = editing == null || editing.percent > 0;
    final rule = await showDialog<SplitLine>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Quy tắc chia tiền'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _jarPicker(options, jarId, (id) => change(() => jarId = id)),
              SwitchListTile(
                title: const Text('Theo tỷ lệ phần trăm'),
                value: percent,
                onChanged: (value) => change(() => percent = value),
              ),
              TextFormField(
                initialValue: amount,
                onChanged: (value) => amount = value,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: percent ? 'Tỷ lệ (%)' : 'Số tiền cố định (đ)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final value = parseVnd(amount) ?? 0;
                Navigator.pop(context, (
                  jarId: jarId,
                  amount: percent ? 0 : value,
                  percent: percent ? value : 0,
                ));
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (rule != null && mounted) {
      await _save(
        () => widget.store.saveSplitRules([
          ...data.split.where((part) => part.jarId != editing?.jarId),
          rule,
        ]),
      );
    }
  }

  Future<void> _roundup(_RulesData data) async {
    if (data.jars.isEmpty) return;
    final fallback = data.jars.first.id;
    var jarId = data.jars.any((jar) => jar.id == data.rounding?.jarId)
        ? data.rounding!.jarId
        : fallback;
    var unit = data.rounding?.unit ?? 10000;
    final rule = await showDialog<Roundup>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Làm tròn khoản chi'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _jarPicker(data.jars, jarId, (id) => change(() => jarId = id)),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: unit,
                decoration: const InputDecoration(labelText: 'Đơn vị làm tròn'),
                items: [
                  for (final item in [1000, 5000, 10000, 50000])
                    DropdownMenuItem(value: item, child: Text(formatVnd(item))),
                ],
                onChanged: (value) => change(() => unit = value!),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, (jarId: jarId, unit: unit)),
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (rule != null && mounted) {
      await _save(() => widget.store.saveRoundup(rule));
    }
  }

  Future<void> _periodic(_RulesData data, [PeriodicRule? editing]) async {
    final options = data.jars
        .where(
          (jar) =>
              jar.id == editing?.jarId ||
              !data.periodic.any((rule) => rule.jarId == jar.id),
        )
        .toList();
    if (options.isEmpty) return;
    var amount = editing?.amount.toString() ?? '';
    final today = widget.store.today;
    var jarId = options.any((jar) => jar.id == editing?.jarId)
        ? editing!.jarId
        : options.first.id;
    var monthly = editing?.monthly ?? true;
    var day = editing?.day ?? today.day;
    var auto = editing?.automatic ?? false;
    final rule = await showDialog<PeriodicRule>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: const Text('Góp định kỳ'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _jarPicker(options, jarId, (id) => change(() => jarId = id)),
              SwitchListTile(
                title: const Text('Theo tháng'),
                subtitle: const Text('Tắt để chọn theo tuần'),
                value: monthly,
                onChanged: (value) => change(() {
                  monthly = value;
                  day = value ? today.day : today.weekday;
                }),
              ),
              DropdownButtonFormField<int>(
                key: ValueKey(monthly),
                initialValue: day,
                decoration: InputDecoration(
                  labelText: monthly ? 'Ngày trong tháng' : 'Thứ trong tuần',
                ),
                items: [
                  for (var i = 1; i <= (monthly ? 31 : 7); i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        monthly
                            ? 'Ngày $i'
                            : (i == 7 ? 'Chủ nhật' : 'Thứ ${i + 1}'),
                      ),
                    ),
                ],
                onChanged: (value) => change(() => day = value!),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: amount,
                onChanged: (value) => amount = value,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Mức góp'),
              ),
              SwitchListTile(
                title: const Text('Tự góp khi mở app'),
                value: auto,
                onChanged: (value) => change(() => auto = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, (
                jarId: jarId,
                amount: parseVnd(amount) ?? 0,
                monthly: monthly,
                day: day,
                starts: editing?.starts ?? today,
                automatic: auto,
              )),
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (rule != null && mounted) {
      await _save(
        () => widget.store.savePeriodicRule(rule, replacing: editing?.jarId),
      );
    }
  }

  Widget _jarPicker(List<SavingsJar> jars, int id, ValueChanged<int> change) =>
      DropdownButtonFormField<int>(
        initialValue: id,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Hũ nhận'),
        items: [
          for (final jar in jars)
            DropdownMenuItem(
              value: jar.id,
              child: Text(jar.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) => change(value!),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quy tắc tiết kiệm')),
    body: FutureBuilder<_RulesData>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => _save(() async {}),
              child: const Text('Thử tải lại'),
            ),
          );
        }
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        String jarName(int id) =>
            data.jars.where((jar) => jar.id == id).firstOrNull?.name ??
            'Hũ đã lưu trữ';
        final title = Theme.of(context).textTheme.titleLarge;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (data.jars.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('Tạo một hũ đang hoạt động để đặt quy tắc.'),
              ),
            Text('Kỳ góp hôm nay', style: title),
            if (data.dues.isEmpty)
              const ListTile(title: Text('Hôm nay không có kỳ cần góp.')),
            for (final due in data.dues)
              Card.outlined(
                child: ListTile(
                  title: Text(due.jar.name),
                  subtitle: Text(
                    due.recorded
                        ? 'Đã ghi nhận'
                        : (due.amount > data.balance ? 'Ví chưa đủ · ' : '') +
                              formatVnd(due.amount),
                  ),
                  trailing: due.recorded
                      ? const Icon(Icons.check)
                      : TextButton(
                          onPressed: _working || due.amount > data.balance
                              ? null
                              : () => _confirmDue(due, data.balance),
                          child: const Text('Góp'),
                        ),
                ),
              ),
            const SizedBox(height: 16),
            Text('Chia tiền khi nạp', style: title),
            for (final rule in data.split)
              ListTile(
                onTap: _working ? null : () => _split(data, rule),
                title: Text(jarName(rule.jarId)),
                subtitle: Text(
                  rule.percent > 0
                      ? '${rule.percent}%'
                      : formatVnd(rule.amount),
                ),
                trailing: IconButton(
                  tooltip: 'Bỏ quy tắc',
                  onPressed: _working
                      ? null
                      : () => _save(
                          () => widget.store.saveSplitRules(
                            data.split
                                .where((r) => r.jarId != rule.jarId)
                                .toList(),
                          ),
                        ),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            OutlinedButton(
              onPressed:
                  _working ||
                      !data.jars.any(
                        (jar) =>
                            !data.split.any((rule) => rule.jarId == jar.id),
                      )
                  ? null
                  : () => _split(data),
              child: const Text('Thêm hũ nhận khoản nạp'),
            ),
            const SizedBox(height: 16),
            Text('Làm tròn khoản chi', style: title),
            if (data.rounding case final rounding?)
              ListTile(
                title: Text(jarName(rounding.jarId)),
                subtitle: Text('Làm tròn đến ${formatVnd(rounding.unit)}'),
                trailing: IconButton(
                  tooltip: 'Tắt làm tròn',
                  onPressed: _working
                      ? null
                      : () => _save(() => widget.store.saveRoundup(null)),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            OutlinedButton(
              onPressed: _working || data.jars.isEmpty
                  ? null
                  : () => _roundup(data),
              child: const Text('Chọn hũ nhận tiền lẻ'),
            ),
            const SizedBox(height: 16),
            Text('Lịch góp định kỳ', style: title),
            for (final rule in data.periodic)
              ListTile(
                title: Text(jarName(rule.jarId)),
                onTap: _working ? null : () => _periodic(data, rule),
                subtitle: Text(
                  formatVnd(rule.amount) +
                      (rule.monthly
                          ? ' · Ngày ${rule.day} hằng tháng'
                          : (rule.day == 7
                                ? ' · Chủ nhật'
                                : ' · Thứ ${rule.day + 1}')) +
                      (rule.automatic
                          ? ' · Tự góp khi mở app'
                          : ' · Xác nhận từng kỳ'),
                ),
                trailing: IconButton(
                  tooltip: 'Bỏ lịch',
                  onPressed: _working
                      ? null
                      : () => _save(
                          () => widget.store.removePeriodicRule(rule.jarId),
                        ),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            OutlinedButton(
              onPressed:
                  _working ||
                      !data.jars.any(
                        (jar) =>
                            !data.periodic.any((rule) => rule.jarId == jar.id),
                      )
                  ? null
                  : () => _periodic(data),
              child: const Text('Thêm lịch góp'),
            ),
          ],
        );
      },
    ),
  );
}
