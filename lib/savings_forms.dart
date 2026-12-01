import 'package:flutter/material.dart';

import 'savings_plan.dart';
import 'savings_store.dart';

String formatVnd(int amount) {
  final digits = amount.abs().toString();
  final buffer = StringBuffer(amount < 0 ? '−' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '$buffer đ';
}

final _vndPattern = RegExp(r'^(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)$');

int? parseVnd(String text) {
  final value = text.trim();
  if (!_vndPattern.hasMatch(value)) return null;
  return int.tryParse(value.replaceAll('.', ''));
}

String? validateVnd(String? text) {
  final amount = parseVnd(text ?? '');
  if (amount == null || amount < 1) return 'Nhập số nguyên dương.';
  if (amount > maxEntryAmount) return 'Tối đa ${formatVnd(maxEntryAmount)}.';
  return null;
}

Future<bool> showAmountSheet(
  BuildContext context, {
  required String title,
  required String action,
  required Future<void> Function(int, String, String) onSubmit,
  String noteLabel = 'Ghi chú (không bắt buộc)',
  String? Function(int)? preview,
  String? details,
  DateTime? postingDay,
  int? initialAmount,
  List<BudgetCategory> categories = const [],
  String? optionLabel,
  String? Function(int amount, bool selected)? featurePreview,
  Future<void> Function(int, String, String, String?, bool)? submitFeatures,
  List<int> suggestedAmounts = const [],
}) => _showEntrySheet(
  context,
  _EntrySheet(
    title: title,
    action: action,
    details: details,
    postingDay: postingDay,
    initialAmount: initialAmount,
    amountLabel: 'Số tiền',
    noteLabel: noteLabel,
    preview: preview,
    onSubmit: onSubmit,
    categories: categories,
    optionLabel: optionLabel,
    featurePreview: featurePreview,
    submitFeatures: submitFeatures,
    suggestedAmounts: suggestedAmounts,
  ),
);

Future<int?> showNewJarSheet(
  BuildContext context,
  SavingsStore store,
  int walletBalance,
) async {
  int? createdId;
  final saved = await _showEntrySheet(
    context,
    _EntrySheet(
      title: 'Tạo hũ tiết kiệm',
      action: 'Tạo hũ',
      amountLabel: 'Số tiền mục tiêu',
      jarStore: store,
      walletBalance: walletBalance,
      onJarCreated: (id) => createdId = id,
    ),
  );
  return saved ? createdId : null;
}

Future<bool> showJarAppearanceSheet(
  BuildContext context,
  SavingsStore store,
  SavingsJar jar,
) => _showEntrySheet(
  context,
  _EntrySheet(
    title: 'Sửa thông tin hũ',
    action: 'Lưu thông tin',
    amountLabel: 'Số tiền mục tiêu',
    jarStore: store,
    editingJar: jar,
  ),
);

IconData jarIconData(JarIcon icon) => switch (icon) {
  JarIcon.savings => Icons.savings_outlined,
  JarIcon.laptop => Icons.laptop_outlined,
  JarIcon.travel => Icons.flight_outlined,
  JarIcon.home => Icons.home_outlined,
  JarIcon.gift => Icons.card_giftcard_outlined,
};

Color jarColorValue(JarColor color) => switch (color) {
  JarColor.green => const Color(0xFF08756B),
  JarColor.blue => const Color(0xFF3968AB),
  JarColor.purple => const Color(0xFF8350AB),
  JarColor.orange => const Color(0xFFAB601F),
};

Future<bool> showTargetSheet(
  BuildContext context,
  SavingsStore store,
  SavingsJar jar,
) => _showEntrySheet(
  context,
  _EntrySheet(
    title: 'Sửa mục tiêu',
    action: 'Lưu mục tiêu',
    details: jar.name,
    amountLabel: 'Số tiền mục tiêu',
    initialAmount: jar.targetAmount,
    onSubmit: (amount, _, _) => store.updateTarget(jar.id, amount),
    preview: (amount) {
      final plan = jar.plan;
      final left = (amount - jar.balance).clamp(0, amount);
      if (plan == null) return 'Còn thiếu sau khi sửa ${formatVnd(left)}';
      final current = calculatePlan(
        target: jar.targetAmount,
        balance: jar.balance,
        today: store.today,
        plan: plan,
      );
      final proposed = calculatePlan(
        target: amount,
        balance: jar.balance,
        today: store.today,
        plan: plan,
      );
      final before = current.requiredAmount;
      final after = proposed.requiredAmount;
      return [
        'Còn thiếu ${formatVnd(current.remaining)} → ${formatVnd(proposed.remaining)}',
        '${proposed.periods} kỳ góp còn lại',
        if (before != null && after != null)
          'Mức cần góp ${formatVnd(before)} → ${formatVnd(after)} mỗi kỳ',
      ].join('\n');
    },
  ),
);

Future<bool> _showEntrySheet(BuildContext context, _EntrySheet sheet) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => sheet,
  );
  return result == true;
}

class _EntrySheet extends StatefulWidget {
  const _EntrySheet({
    required this.title,
    required this.action,
    required this.amountLabel,
    this.onSubmit,
    this.details,
    this.postingDay,
    this.jarStore,
    this.editingJar,
    this.walletBalance,
    this.initialAmount,
    this.noteLabel,
    this.preview,
    this.onJarCreated,
    this.categories = const [],
    this.optionLabel,
    this.featurePreview,
    this.submitFeatures,
    this.suggestedAmounts = const [],
  });

  final String title;
  final String action;
  final String amountLabel;
  final String? details;
  final DateTime? postingDay;
  final SavingsStore? jarStore;
  final SavingsJar? editingJar;
  final int? walletBalance;
  final int? initialAmount;
  final String? noteLabel;
  final String? Function(int)? preview;
  final ValueChanged<int>? onJarCreated;
  final Future<void> Function(int, String, String)? onSubmit;
  final List<BudgetCategory> categories;
  final String? optionLabel;
  final String? Function(int, bool)? featurePreview;
  final Future<void> Function(int, String, String, String?, bool)?
  submitFeatures;
  final List<int> suggestedAmounts;

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.editingJar?.name);
  final _initialContribution = TextEditingController();
  final _note = TextEditingController();
  late var _icon = widget.editingJar?.icon ?? JarIcon.savings;
  late var _color = widget.editingJar?.color ?? JarColor.green;
  late DateTime _deadline = _defaultDeadline();
  late final _amount = TextEditingController(
    text: widget.initialAmount?.toString(),
  );
  String? _requestId;
  int? _lastSubmittedAmount;
  bool _saving = false;
  bool _applyFeature = false;
  String? _category;
  String? _error;
  bool get _creatingJar => widget.walletBalance != null;

  DateTime _defaultDeadline() {
    final proposed = widget.jarStore!.today.add(const Duration(days: 30));
    return proposed.isAfter(lastPlanDay) ? lastPlanDay : proposed;
  }

  Future<void> _pickDeadline() async {
    final first = widget.jarStore!.today;
    final selected = await showDatePicker(
      context: context,
      initialDate: _deadline.isBefore(first) ? first : _deadline,
      firstDate: first,
      lastDate: lastPlanDay,
      helpText: 'Chọn ngày hạn',
    );
    if (mounted && selected != null) setState(() => _deadline = selected);
  }

  int? get _initialAmount {
    final input = _initialContribution.text.trim();
    return input.isEmpty ? 0 : parseVnd(input);
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _initialContribution.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    final amount = parseVnd(_amount.text) ?? 0;
    if (_requestId == null || _lastSubmittedAmount != amount) {
      _lastSubmittedAmount = amount;
      _requestId = newLedgerRequestId();
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_creatingJar) {
        final id = await widget.jarStore!.createJar(
          _name.text,
          amount,
          icon: _icon,
          color: _color,
          initialContribution: _initialAmount!,
          deadline: _deadline,
          requestId: _requestId!,
        );
        widget.onJarCreated?.call(id);
      } else if (widget.editingJar case final jar?) {
        await widget.jarStore!.updateJarAppearance(
          jar.id,
          _name.text,
          _icon,
          _color,
        );
      } else {
        final submit = widget.submitFeatures;
        if (submit != null) {
          await submit(
            amount,
            _requestId!,
            _note.text,
            _category,
            _applyFeature,
          );
        } else {
          await widget.onSubmit!(amount, _requestId!, _note.text);
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } on SavingsException catch (error) {
      _showError(error.message);
    } catch (error, stackTrace) {
      debugPrint('Không thể ghi sổ tiết kiệm: $error\n$stackTrace');
      _showError('Không lưu được. Vui lòng thử lại.');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = parseVnd(_amount.text) ?? 0;
    final preview = amount > 0 && amount <= maxEntryAmount
        ? widget.featurePreview?.call(amount, _applyFeature) ??
              widget.preview?.call(amount)
        : null;
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.title,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (widget.details case final details?) ...[
                    Text(details, style: theme.textTheme.bodyMedium),
                    if (widget.postingDay case final day?)
                      Text(
                        'Ngày ghi sổ · ${MaterialLocalizations.of(context).formatShortDate(day)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: 12),
                  ],
                  if (widget.jarStore != null) ...[
                    TextFormField(
                      key: const Key('jar-name'),
                      controller: _name,
                      enabled: !_saving,
                      maxLength: 60,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Tên hũ'),
                      validator: (text) => (text ?? '').trim().isEmpty
                          ? 'Vui lòng nhập tên hũ.'
                          : null,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<JarIcon>(
                      key: const Key('jar-icon'),
                      initialValue: _icon,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Biểu tượng',
                      ),
                      items: [
                        for (final icon in JarIcon.values)
                          DropdownMenuItem(
                            value: icon,
                            child: Row(
                              children: [
                                Icon(
                                  jarIconData(icon),
                                  color: jarColorValue(_color),
                                ),
                                const SizedBox(width: 8),
                                Text(icon.label),
                              ],
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _icon = value!),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<JarColor>(
                      key: const Key('jar-color'),
                      initialValue: _color,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Màu biểu tượng',
                      ),
                      items: [
                        for (final color in JarColor.values)
                          DropdownMenuItem(
                            value: color,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 16,
                                  color: jarColorValue(color),
                                ),
                                const SizedBox(width: 8),
                                Text(color.label),
                              ],
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _color = value!),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (widget.editingJar == null)
                    TextFormField(
                      key: const Key('entry-amount'),
                      controller: _amount,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      textInputAction: _creatingJar || widget.noteLabel != null
                          ? TextInputAction.next
                          : TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: widget.amountLabel,
                        suffixText: 'đ',
                      ),
                      validator: validateVnd,
                      onChanged:
                          !_creatingJar &&
                              widget.preview == null &&
                              widget.featurePreview == null
                          ? null
                          : (_) => setState(() {}),
                      onFieldSubmitted: _creatingJar || widget.noteLabel != null
                          ? null
                          : (_) => _submit(),
                    ),
                  if (widget.noteLabel case final label?) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('entry-note'),
                      controller: _note,
                      enabled: !_saving,
                      maxLength: 240,
                      decoration: InputDecoration(
                        labelText: label,
                        counterText: '',
                      ),
                    ),
                  ],
                  if (widget.suggestedAmounts.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final value in widget.suggestedAmounts)
                          ActionChip(
                            label: Text(formatVnd(value)),
                            onPressed: _saving
                                ? null
                                : () => setState(
                                    () => _amount.text = value.toString(),
                                  ),
                          ),
                      ],
                    ),
                  ],
                  if (widget.categories.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _category,
                      decoration: const InputDecoration(
                        labelText: 'Danh mục chi',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('Chưa phân loại'),
                        ),
                        for (final category in widget.categories)
                          DropdownMenuItem(
                            value: category.id,
                            child: Text(category.name),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (id) => setState(() {
                              _category = id;
                              _requestId = null;
                            }),
                    ),
                  ],
                  if (widget.optionLabel case final label?)
                    SwitchListTile(
                      title: Text(label),
                      value: _applyFeature,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                              _applyFeature = value;
                              _requestId = null;
                            }),
                    ),
                  if (preview != null) ...[
                    const SizedBox(height: 8),
                    Text(preview),
                  ],
                  if (_creatingJar) ...[
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _pickDeadline,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        'Ngày hạn ${MaterialLocalizations.of(context).formatShortDate(_deadline)}',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('jar-initial-amount'),
                      controller: _initialContribution,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Tiền góp ban đầu',
                        hintText: '0',
                        suffixText: 'đ',
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (_) {
                        final amount = _initialAmount;
                        return amount == null || amount > maxEntryAmount
                            ? 'Hãy nhập số tiền hợp lệ hoặc để trống.'
                            : null;
                      },
                    ),
                    const SizedBox(height: 8),
                    Text('Ví hiện có ${formatVnd(widget.walletBalance!)}'),
                    if (_initialAmount case final amount?)
                      Text(
                        amount <= widget.walletBalance!
                            ? 'Ví sau khi góp ${formatVnd(widget.walletBalance! - amount)}'
                            : 'Khoản góp vượt số dư ví đã hiển thị.',
                      ),
                    if (amount > 0 &&
                        amount <= maxEntryAmount &&
                        _initialAmount != null)
                      Text(
                        amount <= _initialAmount!
                            ? 'Khoản góp ban đầu đã đủ mục tiêu.'
                            : 'Gợi ý kế hoạch: ${formatVnd(suggestedDailyContribution(amount, _initialAmount!, widget.jarStore!.today, _deadline))} mỗi ngày.',
                      ),
                  ],
                  if (_error case final error?) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('save-entry'),
                    onPressed: _saving ? null : _submit,
                    child: Text(_saving ? 'Đang lưu…' : widget.action),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> showActionDialog(
  BuildContext context, {
  required String title,
  required String details,
  required String action,
  bool archive = false,
  bool reversal = false,
  bool editNote = false,
  String? initialNote,
  required Future<void> Function(ArchiveReason?, String?) onConfirm,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ActionDialog(
      title: title,
      details: details,
      action: action,
      onConfirm: onConfirm,
      archive: archive,
      reversal: reversal,
      editNote: editNote,
      initialNote: initialNote,
    ),
  );
  return result == true;
}

class _ActionDialog extends StatefulWidget {
  const _ActionDialog({
    required this.title,
    required this.details,
    required this.action,
    required this.onConfirm,
    required this.archive,
    required this.reversal,
    required this.editNote,
    this.initialNote,
  });

  final String title;
  final String details;
  final String action;
  final Future<void> Function(ArchiveReason?, String?) onConfirm;
  final bool archive;
  final bool reversal;
  final bool editNote;
  final String? initialNote;

  @override
  State<_ActionDialog> createState() => _ActionDialogState();
}

class _ActionDialogState extends State<_ActionDialog> {
  final _form = GlobalKey<FormState>();
  late final _note = TextEditingController(text: widget.initialNote);
  ArchiveReason? _reason;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onConfirm(_reason, _note.text);
      if (mounted) Navigator.of(context).pop(true);
    } on SavingsException catch (error) {
      _showError(error.message);
    } catch (error, stackTrace) {
      debugPrint('Không thể cập nhật dữ liệu tiết kiệm: $error\n$stackTrace');
      _showError('Không lưu được. Vui lòng thử lại.');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.details),
            if (widget.archive) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<ArchiveReason>(
                key: const Key('archive-reason'),
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Lý do lưu trữ'),
                items: [
                  for (final reason in ArchiveReason.values)
                    DropdownMenuItem(value: reason, child: Text(reason.label)),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _reason = value),
                validator: (value) =>
                    value == null ? 'Hãy chọn lý do lưu trữ.' : null,
              ),
            ],
            if (widget.reversal ||
                widget.editNote ||
                _reason == ArchiveReason.other) ...[
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('action-note'),
                controller: _note,
                enabled: !_saving,
                maxLength: 240,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: widget.reversal
                      ? 'Lý do hủy'
                      : widget.editNote
                      ? 'Ghi chú'
                      : 'Nhập lý do lưu trữ',
                ),
                validator: (value) =>
                    !widget.editNote && (value ?? '').trim().isEmpty
                    ? 'Vui lòng nhập lý do.'
                    : null,
              ),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Quay lại'),
        ),
        FilledButton(
          onPressed: _saving ? null : _confirm,
          child: Text(_saving ? 'Đang lưu…' : widget.action),
        ),
      ],
    ),
  );
}
