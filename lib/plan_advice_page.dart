import 'package:flutter/material.dart';

import 'plan_advice.dart';
import 'savings_plan.dart';
import 'savings_store.dart';

class PlanAdvicePage extends StatefulWidget {
  const PlanAdvicePage({
    super.key,
    required this.store,
    required this.progress,
  });

  final SavingsStore store;
  final PlanProgress progress;

  @override
  State<PlanAdvicePage> createState() => _PlanAdvicePageState();
}

class _PlanAdvicePageState extends State<PlanAdvicePage> {
  final _note = TextEditingController();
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
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('AI hỗ trợ chọn')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              Text('Ưu tiên của bạn', style: theme.textTheme.titleLarge),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final priority in PlanAdvicePriority.values)
                    ChoiceChip(
                      label: Text(priority.label),
                      selected: _priority == priority,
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
                  maxLines: 3,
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
                    hintText: 'Ví dụ, mình có thể dời ngày để giữ mức góp.',
                    errorText: _noteError,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadingSettings || _requesting ? null : _request,
                child: const Text('Nhận gợi ý'),
              ),
              if (_requesting) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(semanticsLabel: 'Đang lấy gợi ý'),
              ],
              if (_result case final result?) ...[
                const SizedBox(height: 16),
                Card.outlined(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          result.fromAi ? 'Gợi ý từ AI' : 'Gợi ý trên thiết bị',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        if (result.choice case final choice?)
                          Text(choice.label, style: theme.textTheme.titleLarge),
                        Text(result.explanation),
                        if (result.choice case final choice?) ...[
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(choice),
                            child: const Text('Xem trước phương án'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (!_loadingSettings && _endpoint == null)
                const Text('Thêm địa chỉ dịch vụ để nhận gợi ý từ AI.'),
              if (_endpoint != null && _priority != PlanAdvicePriority.both)
                const Text(
                  'Khi bạn nhấn Nhận gợi ý, app gửi ưu tiên và số liệu của các phương án đến dịch vụ AI đã cấu hình.',
                ),
              TextButton(
                onPressed: _loadingSettings || _requesting ? null : _configure,
                child: const Text('Cấu hình dịch vụ AI'),
              ),
            ],
          ),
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
    title: const Text('Cấu hình dịch vụ AI'),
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
