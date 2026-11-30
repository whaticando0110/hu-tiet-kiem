import 'package:flutter/material.dart';

import 'savings_forms.dart';
import 'savings_store.dart';

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key, required this.store});

  final SavingsStore store;

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  late Future<SavingsOverview> _overview = widget.store.readOverview();

  void _reload() {
    final overview = widget.store.readOverview();
    setState(() {
      _overview = overview;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Phân bổ tiền')),
    body: FutureBuilder<SavingsOverview>(
      future: _overview,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: OutlinedButton(
              onPressed: _reload,
              child: const Text('Thử tải thống kê'),
            ),
          );
        }
        return _Allocation(
          overview: snapshot.data!,
          onOpenPeriod: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => _WalletPeriodPage(store: widget.store),
            ),
          ),
        );
      },
    ),
  );
}

class _Allocation extends StatelessWidget {
  const _Allocation({required this.overview, required this.onOpenPeriod});

  final SavingsOverview overview;
  final VoidCallback onOpenPeriod;
  static const _colors = [
    Color(0xFF08756B),
    Color(0xFF3968AB),
    Color(0xFF8350AB),
    Color(0xFFAB601F),
    Color(0xFF498137),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = [
      (label: 'Ví mô phỏng', balance: overview.walletBalance, archived: false),
      for (final jar in overview.jars)
        (label: jar.name, balance: jar.balance, archived: jar.archived),
    ];
    final total = items.fold<int>(0, (sum, item) => sum + item.balance);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Card.outlined(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Tổng tiền mô phỏng'),
                    const SizedBox(height: 4),
                    Text(
                      formatVnd(total),
                      key: const Key('allocation-total'),
                      style: theme.textTheme.headlineMedium,
                    ),
                    if (total > 0) ...[
                      const SizedBox(height: 14),
                      ExcludeSemantics(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            height: 14,
                            child: Row(
                              key: const Key('allocation-bar'),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (index, item) in items.indexed)
                                  if (item.balance > 0)
                                    Expanded(
                                      flex: item.balance,
                                      child: ColoredBox(
                                        color: _colors[index % _colors.length],
                                      ),
                                    ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 8),
                      const Text('Chưa có tiền để phân bổ.'),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onOpenPeriod,
              icon: const Icon(Icons.bar_chart_outlined),
              label: const Text('Tổng nạp/chi theo kỳ'),
            ),
            const SizedBox(height: 16),
            for (final (index, item) in items.indexed)
              Card.outlined(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: ExcludeSemantics(
                    child: Icon(
                      index == 0
                          ? Icons.account_balance_wallet_outlined
                          : Icons.savings_outlined,
                      color: _colors[index % _colors.length],
                    ),
                  ),
                  title: Text(item.label),
                  subtitle: Text(
                    item.archived
                        ? '${formatVnd(item.balance)} · Đã lưu trữ'
                        : formatVnd(item.balance),
                  ),
                  trailing: Text(
                    _share(item.balance, total),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _share(int value, int total) {
    if (total == 0) return '—';
    final percent = (value / total * 1000).round();
    return percent % 10 == 0
        ? '${percent ~/ 10}%'
        : '${percent ~/ 10},${percent % 10}%';
  }
}

enum _WalletPeriod { currentMonth, lastMonth, custom }

class _WalletPeriodPage extends StatefulWidget {
  const _WalletPeriodPage({required this.store});

  final SavingsStore store;

  @override
  State<_WalletPeriodPage> createState() => _WalletPeriodPageState();
}

class _WalletPeriodPageState extends State<_WalletPeriodPage> {
  late final _today = widget.store.today;
  _WalletPeriod _period = _WalletPeriod.currentMonth;
  late var _range = _month(0);
  late var _totals = _read();

  DateTimeRange _month(int offset) => DateTimeRange(
    start: DateTime(_today.year, _today.month + offset, 1),
    end: DateTime(_today.year, _today.month + offset + 1, 0),
  );

  Future<WalletPeriodTotals> _read() =>
      widget.store.readWalletPeriod(from: _range.start, through: _range.end);

  Future<void> _select(_WalletPeriod period) async {
    final range = switch (period) {
      _WalletPeriod.currentMonth => _month(0),
      _WalletPeriod.lastMonth => _month(-1),
      _WalletPeriod.custom => await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(9999, 12, 31),
        currentDate: _today,
        initialDateRange: _range,
        helpText: 'Chọn kỳ thống kê',
      ),
    };
    if (!mounted || range == null) return;
    setState(() {
      _period = period;
      _range = range;
      _totals = _read();
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Tổng nạp/chi theo kỳ')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final (period, label) in const [
                    (_WalletPeriod.currentMonth, 'Tháng này'),
                    (_WalletPeriod.lastMonth, 'Tháng trước'),
                    (_WalletPeriod.custom, 'Chọn khoảng ngày'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _period == period,
                      onSelected: (_) => _select(period),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${locale.formatShortDate(_range.start)} – ${locale.formatShortDate(_range.end)}',
              ),
              const SizedBox(height: 12),
              FutureBuilder<WalletPeriodTotals>(
                future: _totals,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return OutlinedButton(
                      onPressed: () => setState(() => _totals = _read()),
                      child: const Text('Thử tải thống kê'),
                    );
                  }
                  final totals = snapshot.data!;
                  return Card.outlined(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.call_received),
                          title: const Text('Tổng nạp'),
                          trailing: Text(
                            formatVnd(totals.deposits),
                            key: const Key('period-deposits'),
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.call_made),
                          title: const Text('Tổng chi'),
                          trailing: Text(
                            formatVnd(totals.spending),
                            key: const Key('period-spending'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              const Text(
                'Số liệu gồm nạp và chi với bên ngoài. Bút toán đảo giảm khoản tương ứng trong kỳ ghi nhận hủy.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
