import 'package:flutter/material.dart';

import 'plan_advice_page.dart';
import 'reminder_notifications.dart';
import 'reminder_settings_panel.dart';
import 'savings_forms.dart';
import 'savings_plan.dart';
import 'savings_store.dart';

const _weekdays = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ nhật',
];

String _date(DateTime day) =>
    '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year.toString().padLeft(4, '0')}';

PlanProgress _progress(PlanSnapshot snapshot, SavingsPlan plan) =>
    calculatePlan(
      target: snapshot.target,
      balance: snapshot.balance,
      today: snapshot.today,
      plan: plan,
    );

class PlanShortfall extends StatelessWidget {
  const PlanShortfall({super.key, required this.progress});

  final PlanProgress progress;

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFFFFEECF),
    margin: EdgeInsets.zero,
    child: ListTile(
      iconColor: const Color(0xFF784316),
      textColor: const Color(0xFF60370E),
      leading: const Icon(Icons.warning_amber_rounded),
      title: Text(
        'Dự kiến thiếu ${formatVnd(progress.shortfall)}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        progress.periods == 0
            ? 'Lịch hiện tại đã hết kỳ góp.'
            : 'Nếu góp theo mức hiện tại trong ${progress.periods} kỳ còn lại.',
      ),
    ),
  );
}

class SavingsPlanPage extends StatefulWidget {
  const SavingsPlanPage({
    super.key,
    required this.store,
    required this.jar,
    this.notifications,
  });

  final SavingsStore store;
  final SavingsJar jar;
  final ReminderNotifications? notifications;

  @override
  State<SavingsPlanPage> createState() => _SavingsPlanPageState();
}

class _SavingsPlanPageState extends State<SavingsPlanPage> {
  late Future<PlanSnapshot> _snapshot = widget.store.readPlanSnapshot(
    widget.jar.id,
  );

  void _refresh() {
    final snapshot = widget.store.readPlanSnapshot(widget.jar.id);
    setState(() {
      _snapshot = snapshot;
    });
  }

  Future<void> _edit(PlanSnapshot snapshot) async {
    final proposal = await Navigator.of(context).push<SavingsPlan>(
      MaterialPageRoute(builder: (_) => _EditPlanPage(snapshot: snapshot)),
    );
    if (!mounted || proposal == null) return;
    await _preview(snapshot, proposal);
  }

  Future<void> _preview(
    PlanSnapshot snapshot,
    SavingsPlan proposal, {
    PlanAdjustment? adjustment,
  }) async {
    final saved = await Navigator.of(context).push<SavingsPlan>(
      MaterialPageRoute(
        builder: (_) => _PlanPreviewPage(
          store: widget.store,
          snapshot: snapshot,
          proposal: proposal,
          adjustment: adjustment,
        ),
      ),
    );
    if (!mounted) return;
    _refresh();
    if (saved != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã áp dụng kế hoạch · ${_date(saved.deadline)} · ${formatVnd(saved.amount)}/kỳ. Số dư hũ giữ nguyên.',
          ),
        ),
      );
    }
  }

  Future<void> _openAdvice(PlanSnapshot snapshot, PlanProgress progress) async {
    final selected = await Navigator.of(context).push<PlanAdjustment>(
      MaterialPageRoute(
        builder: (_) => PlanAdvicePage(
          jarName: widget.jar.name,
          store: widget.store,
          progress: progress,
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final proposal = progress.option(selected);
    if (proposal != null) {
      await _preview(snapshot, proposal, adjustment: selected);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kế hoạch góp')),
    body: FutureBuilder<PlanSnapshot>(
      future: _snapshot,
      builder: (context, loaded) {
        if (loaded.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (loaded.hasError) {
          return Center(
            child: OutlinedButton(
              onPressed: _refresh,
              child: const Text('Thử tải kế hoạch'),
            ),
          );
        }
        final snapshot = loaded.data!;
        final plan = snapshot.plan;
        final progress = plan == null ? null : _progress(snapshot, plan);
        return _PlanContent(
          children: [
            Text(
              widget.jar.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (snapshot.archived) const Text('Hũ đang lưu trữ'),
            if (plan == null) ...[
              const Text(
                'Chọn ngày hạn và mức góp để dự báo khả năng đạt mục tiêu.',
              ),
              if (!snapshot.archived)
                FilledButton(
                  onPressed: () => _edit(snapshot),
                  child: const Text('Tạo kế hoạch góp'),
                ),
            ] else ...[
              if (progress!.shortfall > 0)
                PlanShortfall(progress: progress)
              else if (progress.remaining == 0)
                const Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(Icons.check_circle_outline),
                    title: Text('Đã đạt mục tiêu'),
                  ),
                ),
              if (!snapshot.archived)
                FilledButton.tonalIcon(
                  onPressed: () => _openAdvice(snapshot, progress),
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('AI hỗ trợ chọn'),
                ),
              _PlanCard(
                key: const Key('current-plan'),
                title: 'Kế hoạch hiện tại',
                plan: plan,
                progress: progress,
              ),
              if (!snapshot.archived) ...[
                if (progress.shortfall > 0) ...[
                  Text(
                    'Phương án điều chỉnh',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final adjustment in PlanAdjustment.values)
                    _OptionCard(
                      adjustment: adjustment,
                      proposal: progress.option(adjustment),
                      onPreview: (proposal) =>
                          _preview(snapshot, proposal, adjustment: adjustment),
                    ),
                ],
                OutlinedButton.icon(
                  onPressed: () => _edit(snapshot),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Sửa kế hoạch'),
                ),
                ReminderSettingsPanel(
                  store: widget.store,
                  snapshot: snapshot,
                  progress: progress,
                  notifications: widget.notifications,
                ),
              ],
            ],
          ],
        );
      },
    ),
  );
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.adjustment,
    required this.proposal,
    required this.onPreview,
  });

  final PlanAdjustment adjustment;
  final SavingsPlan? proposal;
  final ValueChanged<SavingsPlan> onPreview;

  @override
  Widget build(BuildContext context) {
    final plan = proposal;
    final subtitle = plan == null
        ? switch (adjustment) {
            PlanAdjustment.keepDeadline =>
              'Đã hết kỳ góp. Hãy đổi lịch hoặc chọn ngày hạn mới.',
            PlanAdjustment.keepAmount =>
              'Cần tăng mức góp để đạt mục tiêu trong phạm vi ngày hỗ trợ.',
          }
        : switch (adjustment) {
            PlanAdjustment.keepDeadline =>
              'Góp ${formatVnd(plan.amount)} mỗi kỳ đến ${_date(plan.deadline)}.',
            PlanAdjustment.keepAmount =>
              'Góp ${formatVnd(plan.amount)} mỗi kỳ, dời hạn đến ${_date(plan.deadline)}.',
          };
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: plan == null ? null : () => onPreview(plan),
        title: Text(adjustment.label),
        subtitle: Text(subtitle),
        trailing: plan == null ? null : const Icon(Icons.chevron_right),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    super.key,
    required this.title,
    required this.plan,
    required this.progress,
    this.emphasized = false,
  });

  final String title;
  final SavingsPlan plan;
  final PlanProgress progress;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Card.outlined(
    margin: EdgeInsets.zero,
    color: emphasized ? Theme.of(context).colorScheme.secondaryContainer : null,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _Metric(
            'Lịch góp',
            plan.weekday == null
                ? 'Hằng ngày'
                : 'Hằng tuần · ${_weekdays[plan.weekday! - 1]}',
          ),
          _Metric('Ngày hạn', _date(plan.deadline)),
          _Metric('Mức góp mỗi kỳ', formatVnd(plan.amount)),
          _Metric('Số kỳ còn lại', '${progress.periods} kỳ'),
          _Metric('Còn thiếu đến mục tiêu', formatVnd(progress.remaining)),
          _Metric('Thiếu dự kiến khi đến hạn', formatVnd(progress.shortfall)),
          if (progress.requiredAmount case final amount?
              when progress.shortfall > 0)
            _Metric('Mức cần góp để kịp hạn', formatVnd(amount)),
          if (progress.finalAmount case final amount? when amount < plan.amount)
            _Metric('Mức góp kỳ cuối', formatVnd(amount)),
        ],
      ),
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      runSpacing: 2,
      children: [
        Text(label),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class _EditPlanPage extends StatefulWidget {
  const _EditPlanPage({required this.snapshot});

  final PlanSnapshot snapshot;

  @override
  State<_EditPlanPage> createState() => _EditPlanPageState();
}

class _EditPlanPageState extends State<_EditPlanPage> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.snapshot.plan?.amount.toString(),
  );
  late bool _weekly = widget.snapshot.plan?.isWeekly ?? false;
  late int _weekday =
      widget.snapshot.plan?.weekday ?? widget.snapshot.today.weekday;
  late DateTime? _deadline = widget.snapshot.plan?.deadline;
  String? _dateError;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = widget.snapshot.today;
    final existing = _deadline;
    final selected = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: lastPlanDay,
      currentDate: today,
      initialDate: existing != null && !existing.isBefore(today)
          ? existing
          : today,
      helpText: 'Chọn ngày hạn',
    );
    if (!mounted || selected == null) return;
    setState(() {
      _deadline = civilDay(selected);
      _dateError = null;
    });
  }

  void _preview() {
    final valid = _form.currentState!.validate();
    final deadline = _deadline;
    if (deadline == null || deadline.isBefore(widget.snapshot.today)) {
      setState(() {
        _dateError = 'Hãy chọn ngày hạn từ hôm nay trở đi.';
      });
      return;
    }
    if (!valid) return;
    Navigator.of(context).pop(
      SavingsPlan(
        deadline: deadline,
        amount: parseVnd(_amount.text)!,
        weekday: _weekly ? _weekday : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.snapshot.plan == null ? 'Tạo kế hoạch góp' : 'Sửa kế hoạch',
      ),
    ),
    body: Form(
      key: _form,
      child: _PlanContent(
        children: [
          Text('Lịch góp', style: Theme.of(context).textTheme.titleMedium),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Hằng ngày')),
              ButtonSegment(value: true, label: Text('Hằng tuần')),
            ],
            selected: {_weekly},
            onSelectionChanged: (value) => setState(() {
              _weekly = value.single;
            }),
          ),
          if (_weekly)
            DropdownButtonFormField<int>(
              key: const Key('plan-weekday'),
              initialValue: _weekday,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Ngày góp trong tuần',
              ),
              items: [
                for (var index = 0; index < _weekdays.length; index++)
                  DropdownMenuItem(
                    value: index + 1,
                    child: Text(_weekdays[index]),
                  ),
              ],
              onChanged: (day) => setState(() {
                _weekday = day!;
              }),
            ),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(
              _deadline == null
                  ? 'Chọn ngày hạn'
                  : 'Ngày hạn ${_date(_deadline!)}',
            ),
          ),
          if (_dateError case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          TextFormField(
            key: const Key('plan-amount'),
            controller: _amount,
            keyboardType: TextInputType.number,
            validator: validateVnd,
            decoration: const InputDecoration(
              labelText: 'Mức góp mỗi kỳ',
              suffixText: 'đ',
            ),
          ),
          FilledButton(
            onPressed: _preview,
            child: const Text('Xem trước kế hoạch'),
          ),
        ],
      ),
    ),
  );
}

class _PlanPreviewPage extends StatefulWidget {
  const _PlanPreviewPage({
    required this.store,
    required this.snapshot,
    required this.proposal,
    this.adjustment,
  });

  final SavingsStore store;
  final PlanSnapshot snapshot;
  final SavingsPlan proposal;
  final PlanAdjustment? adjustment;

  @override
  State<_PlanPreviewPage> createState() => _PlanPreviewPageState();
}

class _PlanPreviewPageState extends State<_PlanPreviewPage> {
  late PlanSnapshot _snapshot = widget.snapshot;
  late SavingsPlan? _proposal = widget.proposal;
  bool _saving = false;
  String? _message;

  Future<void> _save() async {
    final proposal = _proposal;
    if (_saving || proposal == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.store.savePlan(expected: _snapshot, proposal: proposal);
      if (mounted) Navigator.of(context).pop(proposal);
    } on PlanChanged catch (change) {
      if (!mounted) return;
      final latest = change.current;
      final adjustment = widget.adjustment;
      final current = latest.plan;
      final updated = latest.archived
          ? null
          : adjustment == null
          ? (proposal.deadline.isBefore(latest.today) ? null : proposal)
          : (current == null
                ? null
                : _progress(latest, current).option(adjustment));
      setState(() {
        _saving = false;
        _snapshot = latest;
        _proposal = updated;
        _message = updated == null
            ? 'Phương án đã thay đổi. Hãy quay lại để xem kế hoạch hiện tại.'
            : 'Dữ liệu đã thay đổi. Hãy xem lại số liệu mới rồi xác nhận.';
      });
    } on SavingsException catch (error) {
      _showError(error.message);
    } catch (error, stackTrace) {
      debugPrint('Không thể lưu kế hoạch: $error\n$stackTrace');
      _showError('Không lưu được kế hoạch. Vui lòng thử lại.');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final previous = _snapshot.plan;
    final proposal = _proposal;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Xem trước thay đổi')),
        body: _PlanContent(
          children: [
            if (_message case final message?)
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (widget.adjustment case final adjustment?)
              Text(
                adjustment.label,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            if (previous != null)
              _PlanCard(
                title: 'Trước thay đổi',
                plan: previous,
                progress: _progress(_snapshot, previous),
              ),
            if (proposal != null)
              _PlanCard(
                key: const Key('preview-plan'),
                title: 'Sau thay đổi',
                plan: proposal,
                progress: _progress(_snapshot, proposal),
                emphasized: true,
              ),
            _Metric('Số dư hũ', formatVnd(_snapshot.balance)),
            const Text('Xác nhận chỉ lưu kế hoạch và giữ nguyên số dư.'),
            FilledButton(
              onPressed: _saving || proposal == null ? null : _save,
              child: Text(_saving ? 'Đang lưu…' : 'Xác nhận kế hoạch'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanContent extends StatelessWidget {
  const _PlanContent({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
        ],
      ),
    ),
  );
}
