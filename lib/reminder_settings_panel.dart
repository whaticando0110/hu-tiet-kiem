import 'dart:async';

import 'package:flutter/material.dart';

import 'reminder_notifications.dart';
import 'savings_plan.dart';
import 'savings_store.dart';

class ReminderSettingsPanel extends StatefulWidget {
  const ReminderSettingsPanel({
    super.key,
    required this.store,
    required this.snapshot,
    required this.progress,
    this.notifications,
  });

  final SavingsStore store;
  final PlanSnapshot snapshot;
  final PlanProgress progress;
  final ReminderNotifications? notifications;

  @override
  State<ReminderSettingsPanel> createState() => _ReminderSettingsPanelState();
}

class _ReminderSettingsPanelState extends State<ReminderSettingsPanel> {
  late ReminderSettings _settings =
      widget.snapshot.reminder ??
      const ReminderSettings(enabled: false, minuteOfDay: 19 * 60);
  bool? _allowed;
  bool _syncFailed = false;
  bool _saving = false;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    if (widget.notifications != null) {
      _lifecycle = AppLifecycleListener(
        onResume: () => unawaited(_readPermission()),
      );
      unawaited(_readPermission());
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _readPermission() async {
    final allowed = await widget.notifications?.allowed();
    if (mounted) {
      setState(() {
        _allowed = allowed;
        _syncFailed = widget.notifications?.syncFailed ?? false;
      });
    }
  }

  Future<void> _save(
    ReminderSettings settings, {
    bool requestPermission = false,
  }) async {
    if (_saving) return;
    setState(() {
      _saving = true;
    });
    try {
      if (requestPermission) await widget.notifications?.requestPermission();
      await widget.store.saveReminder(widget.snapshot.jarId, settings);
      if (!mounted) return;
      setState(() {
        _settings = settings;
      });
      await _readPermission();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is SavingsException
                  ? error.message
                  : 'Không lưu được nhắc góp.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  TimeOfDay get _time => TimeOfDay(
    hour: _settings.minuteOfDay ~/ 60,
    minute: _settings.minuteOfDay % 60,
  );

  Future<void> _pickTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: _time,
      helpText: 'Chọn giờ nhắc góp',
    );
    if (mounted && selected != null) {
      await _save(
        ReminderSettings(
          enabled: _settings.enabled,
          minuteOfDay: selected.hour * 60 + selected.minute,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeLabel = MaterialLocalizations.of(context)
        .formatTimeOfDay(_time, alwaysUse24HourFormat: true);
    final progress = widget.progress;
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            title: const Text('Nhắc góp'),
            subtitle: Text(
              _settings.enabled ? 'Theo lịch góp đã lưu' : 'Đang tắt',
            ),
            value: _settings.enabled,
            onChanged: _saving
                ? null
                : (enabled) => _save(
                    ReminderSettings(
                      enabled: enabled,
                      minuteOfDay: _settings.minuteOfDay,
                    ),
                    requestPermission: enabled,
                  ),
          ),
          if (_settings.enabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickTime,
                    icon: const Icon(Icons.schedule_outlined),
                    label: Text('Giờ nhắc $timeLabel'),
                  ),
                  if (_allowed == false) ...[
                    const Text('Android đang chặn thông báo.'),
                    TextButton(
                      onPressed: widget.notifications?.openSettings,
                      child: const Text('Mở cài đặt thông báo'),
                    ),
                  ],
                  if (_syncFailed) ...[
                    const Text(
                      'Đã lưu thiết lập. Lịch nhắc chưa được đồng bộ với Android.',
                    ),
                    TextButton(
                      onPressed: () async {
                        await widget.notifications?.sync(widget.snapshot.jarId);
                        await _readPermission();
                      },
                      child: const Text('Thử đồng bộ lại'),
                    ),
                  ],
                  if (progress.remaining == 0)
                    const Text('Tạm dừng vì hũ đã đạt mục tiêu.')
                  else if (progress.periods == 0)
                    const Text('Lịch hiện tại đã hết kỳ góp.'),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
