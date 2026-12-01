import 'package:flutter/material.dart';

import 'plan_advice.dart';
import 'savings_forms.dart';
import 'savings_plan.dart';
import 'savings_store.dart';

class PlanAdvicePage extends StatefulWidget {
  const PlanAdvicePage({
    super.key,
    required this.jarName,
    required this.store,
    required this.progress,
  });

  final String jarName;
  final SavingsStore store;
  final PlanProgress progress;

  @override
  State<PlanAdvicePage> createState() => _PlanAdvicePageState();
}

class _PlanAdvicePageState extends State<PlanAdvicePage> {
  final _note = TextEditingController();
  final _resultKey = GlobalKey();
  PlanAdvicePriority _priority = PlanAdvicePriority.amount;
  PlanAdviceResult? _result;
  Uri? _endpoint;
  bool _loadingSettings = true;
  bool _requesting = false;
  String? _noteError;

  @override
  void initState() {
    super.initState();
    _loadEndpoint();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadEndpoint() async {
    Uri? endpoint;
    try {
      final stored = await widget.store.readAdviceEndpoint();
      endpoint = parsePlanAdviceEndpoint(stored ?? defaultPlanAdviceUrl);
    } catch (_) {
      // Settings failure leaves local recommendations available.
    }
    if (!mounted) return;
    setState(() {
      _endpoint = endpoint;
      _loadingSettings = false;
    });
  }

  Future<void> _configure() async {
    final entered = await showDialog<String>(
      context: context,
      builder: (_) => _AdviceEndpointDialog(endpoint: _endpoint),
    );
    if (entered == null || !mounted) return;
    try {
      await widget.store.saveAdviceEndpoint(entered);
      if (!mounted) return;
      setState(() {
        _endpoint = parsePlanAdviceEndpoint(entered);
        _result = null;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không lưu được địa chỉ dịch vụ.')),
        );
      }
    }
  }

  Future<void> _request() async {
    if (_requesting || _loadingSettings) return;
    final note = _note.text.trim();
    if (_priority == PlanAdvicePriority.describe && note.isEmpty) {
      setState(() {
        _noteError = 'Hãy mô tả điều bạn muốn ưu tiên.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _requesting = true;
      _noteError = null;
      _result = null;
    });
    final result = await const PlanAdviceService().request(
      endpoint: _endpoint,
      progress: widget.progress,
      priority: _priority,
      note: note,
    );
    if (!mounted) return;
    setState(() {
      _result = result;
      _requesting = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _resultKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: .12,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasApi = _endpoint != null;
    final request = _loadingSettings || _requesting ? null : _request;
    return Scaffold(
      appBar: AppBar(title: const Text('AI hỗ trợ chọn')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _AdviceOverview(
                  jarName: widget.jarName,
                  progress: widget.progress,
                  hasApi: hasApi,
                ),
                const SizedBox(height: 16),
                Card.outlined(
                  margin: EdgeInsets.zero,
                  color: colors.surface,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Ưu tiên của bạn',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final priority in PlanAdvicePriority.values)
                              ChoiceChip(
                                label: Text(priority.label),
                                selected: _priority == priority,
                                selectedColor: colors.primaryContainer,
                                onSelected: _requesting
                                    ? null
                                    : (_) => setState(() {
                                        _priority = priority;
                                        _result = null;
                                        _noteError = null;
                                      }),
                              ),
                          ],
                        ),
                        if (_priority == PlanAdvicePriority.describe) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _note,
                            enabled: !_requesting,
                            maxLength: planAdviceMaxNote,
                            minLines: 2,
                            maxLines: 4,
                            onChanged: (_) {
                              if (_result != null || _noteError != null) {
                                setState(() {
                                  _result = null;
                                  _noteError = null;
                                });
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'Mô tả ưu tiên',
                              hintText: 'Ví dụ, mình có thể mua muộn hơn và góp tối đa 500.000 đ mỗi tuần.',
                              errorText: _noteError,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        if (_result == null)
                          FilledButton.icon(
                            onPressed: request,
                            icon: const Icon(Icons.auto_awesome_outlined),
                            label: Text(
                              _requesting ? 'Đang lấy gợi ý…' : 'Nhận gợi ý',
                            ),
                          )
                        else
                          OutlinedButton.icon(
                            onPressed: request,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Nhận gợi ý'),
                          ),
                        if (_requesting) ...[
                          const SizedBox(height: 12),
                          const LinearProgressIndicator(
                            semanticsLabel: 'Đang lấy gợi ý',
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_result case final result?) ...[
                  const SizedBox(height: 16),
                  _AdviceRecommendation(
                    key: _resultKey,
                    result: result,
                    progress: widget.progress,
                  ),
                ],
                const SizedBox(height: 16),
                if (hasApi && _priority != PlanAdvicePriority.both)
                  Text(
                    'Khi bạn nhấn Nhận gợi ý, app gửi ưu tiên và số liệu của các phương án đến API đã cấu hình.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _loadingSettings || _requesting
                        ? null
                        : _configure,
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: Text(
                      hasApi ? 'Chỉnh API riêng' : 'Kết nối API riêng',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AdviceOverview extends StatelessWidget {
  const _AdviceOverview({
    required this.jarName,
    required this.progress,
    required this.hasApi,
  });

  final String jarName;
  final PlanProgress progress;
  final bool hasApi;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shortfall = progress.shortfall;
    return Card.filled(
      color: colors.secondaryContainer,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: colors.surface,
                  foregroundColor: colors.primary,
                  child: Icon(
                    hasApi ? Icons.cloud_outlined : Icons.auto_awesome_outlined,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hasApi ? 'API riêng đang bật' : 'AI tích hợp',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(jarName, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 2),
            Text(
              hasApi
                  ? 'AI tích hợp hỗ trợ khi API mất kết nối.'
                  : 'Tư vấn ngay cả khi tắt mạng.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (progress.remaining == 0)
              const Text('Đã đạt mục tiêu')
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _AdviceMetric(
                    label: shortfall > 0 ? 'Dự kiến thiếu' : 'Còn cần góp',
                    value: formatVnd(
                      shortfall > 0 ? shortfall : progress.remaining,
                    ),
                  ),
                  _AdviceMetric(
                    label: 'Kỳ góp còn lại',
                    value: '${progress.periods} kỳ',
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _AdviceRecommendation extends StatelessWidget {
  const _AdviceRecommendation({
    super.key,
    required this.result,
    required this.progress,
  });

  final PlanAdviceResult result;
  final PlanProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final choice = result.choice;
    final plan = choice == null ? null : progress.option(choice);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Card.outlined(
        color: plan == null ? colors.surface : colors.surfaceContainerLow,
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    result.fromApi
                        ? Icons.cloud_outlined
                        : Icons.auto_awesome_outlined,
                    color: colors.primary,
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      result.fromApi
                          ? 'Gợi ý từ API riêng'
                          : 'Gợi ý từ AI tích hợp',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (choice != null) ...[
                Text(choice.label, style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
              ],
              Text(result.explanation, style: theme.textTheme.bodyMedium),
              if (plan != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _AdviceMetric(
                      label: 'Mức góp mỗi kỳ',
                      value: formatVnd(plan.amount),
                    ),
                    _AdviceMetric(
                      label: 'Ngày hạn',
                      value: MaterialLocalizations.of(context)
                          .formatCompactDate(plan.deadline),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(choice),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Xem trước phương án'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AdviceMetric extends StatelessWidget {
  const _AdviceMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.bodySmall),
            Text(value, style: theme.textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}

class _AdviceEndpointDialog extends StatefulWidget {
  const _AdviceEndpointDialog({this.endpoint});

  final Uri? endpoint;

  @override
  State<_AdviceEndpointDialog> createState() => _AdviceEndpointDialogState();
}

class _AdviceEndpointDialogState extends State<_AdviceEndpointDialog> {
  final _form = GlobalKey<FormState>();
  late final _url = TextEditingController(text: widget.endpoint?.toString());

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('API riêng cho trợ lý'),
    content: Form(
      key: _form,
      child: TextFormField(
        key: const Key('plan-advice-url'),
        controller: _url,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: const InputDecoration(
          labelText: 'Địa chỉ dịch vụ',
          hintText: 'https://…/v1/plan-advice',
          helperText: 'Nhập URL của dịch vụ tư vấn tương thích.',
        ),
        validator: (text) {
          final value = text?.trim() ?? '';
          return value.isEmpty || parsePlanAdviceEndpoint(value) != null
              ? null
              : 'Hãy nhập địa chỉ HTTPS hợp lệ.';
        },
      ),
    ),
    actions: [
      if (widget.endpoint != null)
        TextButton(
          onPressed: () => Navigator.of(context).pop(''),
          child: const Text('Dùng AI tích hợp'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Quay lại'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.of(context).pop(_url.text.trim());
          }
        },
        child: const Text('Lưu địa chỉ'),
      ),
    ],
  );
}
