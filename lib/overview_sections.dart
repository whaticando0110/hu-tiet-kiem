import 'package:flutter/material.dart';

import 'savings_forms.dart';
import 'savings_plan.dart';
import 'savings_store.dart';

class OverviewSections extends StatelessWidget {
  const OverviewSections({
    super.key,
    required this.jars,
    required this.today,
    required this.onCreate,
    required this.onOpenJar,
    required this.onOpenPlan,
  });

  final List<SavingsJar> jars;
  final DateTime today;
  final VoidCallback onCreate;
  final ValueChanged<SavingsJar> onOpenJar;
  final ValueChanged<SavingsJar> onOpenPlan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = MaterialLocalizations.of(context);
    final active = jars.where((jar) => !jar.archived).toList();
    final finished = active
        .where((jar) => jar.balance >= jar.targetAmount)
        .length;
    final scheduled =
        <({SavingsJar jar, DateTime first, PlanProgress progress})>[];
    for (final jar in active) {
      final plan = jar.plan;
      if (plan == null || jar.balance >= jar.targetAmount) continue;
      scheduled.add((
        jar: jar,
        first: plan.firstScheduledDay(today),
        progress: calculatePlan(
          target: jar.targetAmount,
          balance: jar.balance,
          today: today,
          plan: plan,
        ),
      ));
    }
    scheduled.sort((a, b) => a.first.compareTo(b.first));
    final atRisk =
        scheduled.where((item) => item.progress.shortfall > 0).toList()..sort(
          (a, b) => a.jar.plan!.deadline.compareTo(b.jar.plan!.deadline),
        );
    final next = scheduled
        .where((item) => item.progress.periods > 0)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Tiến độ mục tiêu', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        if (active.isEmpty)
          Card.outlined(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Bắt đầu với một mục tiêu'),
              subtitle: const Text('Tạo hũ và chọn ngày bạn muốn hoàn thành.'),
              trailing: const Icon(Icons.add),
              onTap: onCreate,
            ),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: _Count(label: 'Hũ hoạt động', value: active.length),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Count(label: 'Đã đạt', value: finished),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Count(label: 'Cần xem lại', value: atRisk.length),
              ),
            ],
          ),
          if (atRisk.firstOrNull case final risk?) ...[
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              color: const Color(0xFFFFEECF),
              child: ListTile(
                key: const Key('overview-risk'),
                iconColor: const Color(0xFF784316),
                textColor: const Color(0xFF60370E),
                leading: const Icon(Icons.warning_amber_rounded),
                title: Text('${risk.jar.name} cần xem lại'),
                subtitle: Text(
                  'Dự kiến thiếu ${formatVnd(risk.progress.shortfall)} · Hạn ${locale.formatCompactDate(risk.jar.plan!.deadline)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onOpenPlan(risk.jar),
              ),
            ),
          ],
          if (next != null) ...[
            const SizedBox(height: 12),
            Card.outlined(
              margin: EdgeInsets.zero,
              child: ListTile(
                key: const Key('overview-next'),
                leading: const Icon(Icons.event_available_outlined),
                title: const Text('Kỳ góp tiếp theo'),
                subtitle: Text(
                  '${next.jar.name} · ${locale.formatCompactDate(next.first)}\n${formatVnd(next.jar.plan!.amount < next.progress.remaining ? next.jar.plan!.amount : next.progress.remaining)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onOpenJar(next.jar),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(
          children: [
            Text(value.toString(), style: theme.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
