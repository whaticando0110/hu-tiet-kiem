import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'account_session.dart';
import 'financial_sync.dart';
import 'savings_forms.dart';
import 'savings_store.dart';

Future<void> showGroupJars(BuildContext context, BookSync sync) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => _Groups(sync: sync)));

class _Groups extends StatefulWidget {
  const _Groups({required this.sync});
  final BookSync sync;

  @override
  State<_Groups> createState() => _GroupsState();
}

class _GroupsState extends State<_Groups> {
  String? _group;
  late Future<Map<String, dynamic>> _data = _read();
  bool _sending = false;

  BookSync get _sync => widget.sync;
  String get _path => _group == null ? '' : '/$_group';

  Future<Map<String, dynamic>> _read() =>
      _sync.api.groupRequest(_sync.session, _path);

  void _open(String? id) {
    setState(() {
      _group = id;
      _data = _read();
    });
  }

  Future<void> _write(
    String path,
    Map<String, Object?> payload, {
    bool open = false,
    bool fromWallet = false,
    bool refreshWallet = false,
  }) async {
    if (_sending) return;
    setState(() => _sending = true);
    final key = jsonEncode([path, payload]);
    try {
      var pending = await _sync.store.pendingGroupCommand(key);
      if (pending == null && fromWallet) {
        if (!_sync.enabled) {
          throw const SavingsException(
            'Hãy bật đồng bộ sổ cá nhân ở Tổng quan trước khi góp.',
          );
        }
        await _sync.sync();
        if (_sync.value == BookStatus.remote) await _pullWallet();
        final local = await _sync.store.readBookSync();
        if (_sync.value != BookStatus.synced ||
            local.pending != null ||
            local.current != local.base.snapshot) {
          throw const SavingsException(
            'Đồng bộ hoặc xử lý xung đột sổ cá nhân rồi thử lại.',
          );
        }
        pending = (id: newLedgerRequestId(), revision: local.base.revision);
      }
      pending ??= (id: newLedgerRequestId(), revision: null);
      await _sync.store.saveGroupCommand(key, pending);
      final result = await _sync.api.groupRequest(
        _sync.session,
        path,
        command: {
          'operationId': pending.id,
          ...payload,
          'baseRevision': ?pending.revision,
        },
      );
      await _sync.store.clearGroupCommand(key);
      if (!mounted) return;
      if (fromWallet || refreshWallet) {
        await _sync.sync();
        if (fromWallet &&
            _sync.value == BookStatus.synced &&
            (await _sync.store.readBookSync()).base.revision <
                (result['revision'] as int)) {
          await _sync.sync();
        }
        if (_sync.value == BookStatus.remote) await _pullWallet();
      }
      if (mounted) _open(open ? result['id'] as String : _group);
    } on AccountFailure catch (error) {
      if (error.code != 'unavailable' && error.code != 'service_error') {
        await _sync.store.clearGroupCommand(key);
      }
      if (mounted) {
        _notice(switch (error.code) {
          'group_not_found' => 'Bạn không còn quyền truy cập hũ này.',
          'invalid_invitation' => 'Mã mời không hợp lệ hoặc đã được thay.',
          'group_owner_required' => 'Chỉ chủ hũ được duyệt hoặc thu hồi quyền.',
          'insufficient_wallet' => 'Số dư ví máy chủ không đủ để góp.',
          'insufficient_group' => 'Hũ nhóm không đủ số dư.',
          'revision_conflict' =>
            'Sổ cá nhân vừa đổi. Hãy kiểm tra đồng bộ rồi thử lại.',
          'already_reviewed' => 'Yêu cầu này đã được xử lý.',
          _ => error.message,
        });
      }
      if (mounted && error.code == 'group_not_found') _open(null);
    } on SavingsException catch (error) {
      if (mounted) _notice(error.message);
    } catch (_) {
      if (mounted) _notice('Không hoàn tất được thao tác hũ nhóm.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pullWallet() async {
    final remote = _sync.remote;
    if (remote != null) {
      await _sync.download(
        remote,
        await _sync.store.readBookSync(),
        keepDraft: false,
      );
    }
  }

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<String?> _ask(String title, String label, {bool amount = false}) {
    var entry = '';
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          onChanged: (value) => entry = value,
          keyboardType: amount ? TextInputType.number : TextInputType.text,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, entry.trim()),
            child: const Text('Tiếp tục'),
          ),
        ],
      ),
    );
  }

  Future<void> _create() async {
    final name = await _ask('Tạo hũ nhóm', 'Tên hũ');
    if (!mounted || name == null || name.isEmpty) return;
    final text = await _ask('Đặt mục tiêu', 'Số tiền mục tiêu', amount: true);
    if (!mounted || text == null) return;
    final goal = parseVnd(text);
    if (goal == null || goal <= 0 || goal > maxEntryAmount) {
      _notice('Nhập mục tiêu hợp lệ.');
      return;
    }
    await _write('', {'name': name, 'goal': goal}, open: true);
  }

  Future<void> _join() async {
    final code = await _ask('Tham gia hũ nhóm', 'Mã mời');
    if (mounted && code != null && code.isNotEmpty) {
      await _write('/join', {'code': code}, open: true);
    }
  }

  Future<void> _money(bool contribute) async {
    final text = await _ask(
      contribute ? 'Góp từ ví cá nhân' : 'Yêu cầu rút',
      'Số tiền',
      amount: true,
    );
    if (!mounted || text == null) return;
    final amount = parseVnd(text);
    if (amount == null || amount <= 0 || amount > maxEntryAmount) {
      _notice('Nhập số tiền hợp lệ.');
      return;
    }
    await _write(_path + (contribute ? '/contribute' : '/withdrawals'), {
      'amount': amount,
    }, fromWallet: contribute);
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _review(Map<String, dynamic> request, bool approve) async {
    final confirm = await _confirm(
      approve ? 'Duyệt rút tiền?' : 'Từ chối yêu cầu?',
      '${formatVnd(request['amount'] as int)} · ${request['name'] as String}',
    );
    if (mounted && confirm) {
      await _write('$_path/review', {
        'id': request['id'],
        'approve': approve,
      }, refreshWallet: true);
    }
  }

  Future<void> _revoke(Map<String, dynamic> member) async {
    final confirm = await _confirm(
      'Thu hồi quyền?',
      '${member['name'] as String} sẽ mất quyền truy cập. Mã mời cũ sẽ bị thay.',
    );
    if (mounted && confirm) {
      await _write('$_path/revoke', {'member': member['id']});
    }
  }

  Iterable<Map<String, dynamic>> _items(
    Map<String, dynamic> item,
    String key,
  ) => (item[key] as List? ?? []).cast<Map<String, dynamic>>();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_group == null ? 'Hũ nhóm' : 'Chi tiết hũ nhóm'),
      leading: _group == null ? null : BackButton(onPressed: () => _open(null)),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: _sending ? null : () => _open(_group),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data;
        if (data == null) {
          return Center(
            child: TextButton(
              onPressed: () => _open(_group),
              child: const Text('Chưa đọc được hũ nhóm. Thử lại'),
            ),
          );
        }
        if (_group == null) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              FilledButton(
                onPressed: _sending ? null : _create,
                child: const Text('Tạo hũ nhóm'),
              ),
              OutlinedButton(
                onPressed: _sending ? null : _join,
                child: const Text('Nhập mã mời'),
              ),
              if (_items(data, 'groups').isEmpty)
                const ListTile(title: Text('Bạn chưa tham gia hũ nhóm nào.')),
              for (final jar in _items(data, 'groups'))
                Card.outlined(
                  child: ListTile(
                    title: Text(jar['name'] as String),
                    subtitle: Text(
                      jar['is_owner'] == 1 ? 'Chủ hũ' : 'Thành viên',
                    ),
                    trailing: Text(formatVnd(jar['balance'] as int)),
                    onTap: () => _open(jar['id'] as String),
                  ),
                ),
            ],
          );
        }
        final owner = data['isOwner'] == true;
        final balance = data['balance'] as int;
        final goal = data['goal'] as int;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              data['name'] as String,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text('${formatVnd(balance)} / ${formatVnd(goal)}'),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: (balance / goal).clamp(0.0, 1.0)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _sending ? null : () => _money(true),
              child: const Text('Góp từ ví'),
            ),
            OutlinedButton(
              onPressed: _sending || balance == 0 ? null : () => _money(false),
              child: const Text('Yêu cầu rút'),
            ),
            if (data['invitation'] case final String invite)
              ListTile(
                title: const Text('Mã mời riêng'),
                subtitle: SelectableText(invite),
                trailing: IconButton(
                  tooltip: 'Sao chép mã',
                  icon: const Icon(Icons.copy),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: invite));
                    if (mounted) _notice('Đã sao chép mã mời.');
                  },
                ),
              ),
            const Divider(),
            const ListTile(title: Text('Thành viên')),
            for (final member in _items(data, 'members'))
              ListTile(
                title: Text(member['name'] as String),
                subtitle: Text(
                  member['owner'] == true ? 'Chủ hũ' : 'Thành viên',
                ),
                trailing: owner && member['owner'] != true
                    ? IconButton(
                        tooltip: 'Thu hồi quyền',
                        onPressed: _sending ? null : () => _revoke(member),
                        icon: const Icon(Icons.person_remove_outlined),
                      )
                    : null,
              ),
            const Divider(),
            const ListTile(title: Text('Yêu cầu rút')),
            for (final item in _items(data, 'withdrawals'))
              ListTile(
                title: Text(
                  '${item['name'] as String} · ${formatVnd(item['amount'] as int)}',
                ),
                subtitle: Text(switch (item['status']) {
                  'APPROVED' => 'Đã duyệt',
                  'REJECTED' => 'Đã từ chối',
                  _ => 'Đang chờ',
                }),
                trailing: owner && item['status'] == 'PENDING'
                    ? Wrap(
                        spacing: 6,
                        children: [
                          IconButton(
                            tooltip: 'Duyệt',
                            onPressed: _sending
                                ? null
                                : () => _review(item, true),
                            icon: const Icon(Icons.check),
                          ),
                          IconButton(
                            tooltip: 'Từ chối',
                            onPressed: _sending
                                ? null
                                : () => _review(item, false),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      )
                    : null,
              ),
            const Divider(),
            const ListTile(title: Text('Lịch sử hũ nhóm')),
            for (final entry in _items(data, 'events'))
              ListTile(
                title: Text(
                  (entry['name'] as String) +
                      (entry['kind'] == 'CONTRIBUTION' ? ' đã góp' : ' đã rút'),
                ),
                trailing: Text(formatVnd(entry['amount'] as int)),
              ),
          ],
        );
      },
    ),
  );
}
