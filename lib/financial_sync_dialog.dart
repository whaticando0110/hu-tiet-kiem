import 'dart:convert';

import 'package:flutter/material.dart';

import 'financial_sync.dart';
import 'savings_forms.dart';
import 'savings_store.dart';

Future<void> showBookSync(BuildContext context, BookSync sync) =>
    showDialog<void>(
      context: context,
      builder: (context) => _SyncDialog(sync: sync),
    );

String bookSyncLabel(BookStatus status) => switch (status) {
  BookStatus.disabled => 'Đồng bộ sổ',
  BookStatus.checking => 'Đang kiểm tra đồng bộ',
  BookStatus.synced => 'Sổ đã đồng bộ',
  BookStatus.offline => 'Đang dùng sổ trên thiết bị',
  BookStatus.remote => 'Có bản mới trên máy chủ',
  BookStatus.conflict => 'Hai thiết bị cùng sửa sổ',
  BookStatus.rejected => 'Cần kiểm tra đồng bộ',
};

class _SyncDialog extends StatelessWidget {
  const _SyncDialog({required this.sync});
  final BookSync sync;

  Future<void> _download(BuildContext context, bool keepDraft) async {
    try {
      final remote = sync.remote;
      if (remote == null) return;
      final local = await sync.store.readBookSync();
      if (!context.mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            keepDraft
                ? 'Giữ bản cục bộ và tải bản máy chủ?'
                : 'Tải sổ từ máy chủ?',
          ),
          content: Text(
            keepDraft
                ? 'App lưu sổ cục bộ vào mục Bản giữ lại trước khi mở sổ máy chủ. Hai bản có thể chứa giao dịch khác nhau. Bạn có thể xem lại bản cục bộ để đối chiếu và nhập lại phần cần giữ.'
                : 'App sẽ mở sổ máy chủ trong tài khoản này. Các cài đặt AI và nhắc góp theo thiết bị vẫn do máy này quản lý.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Tải sổ'),
            ),
          ],
        ),
      );
      if (proceed != true || !context.mounted) return;
      final applied = await sync.download(remote, local, keepDraft: keepDraft);
      if (!context.mounted) return;
      if (applied) {
        Navigator.pop(context);
      } else {
        _message(context, 'Sổ đã thay đổi. Hãy kiểm tra lại trước khi tải.');
      }
    } catch (_) {
      if (context.mounted) {
        _message(context, 'Chưa tải được sổ. Sổ cục bộ vẫn còn.');
      }
    }
  }

  Future<void> _drafts(BuildContext context) async {
    try {
      final drafts = await sync.store.readBookDrafts();
      if (!context.mounted) return;
      final local = MaterialLocalizations.of(context);
      await showDialog<void>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Bản sổ giữ trên thiết bị'),
          children: [
            if (drafts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Chưa có bản giữ lại.'),
              )
            else
              for (final draft in drafts)
                SimpleDialogOption(
                  onPressed: () => _showDraft(context, draft),
                  child: Text(
                    '${local.formatFullDate(draft.savedAt)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(draft.savedAt))}',
                  ),
                ),
          ],
        ),
      );
    } catch (_) {
      if (context.mounted) _message(context, 'Chưa đọc được bản giữ lại.');
    }
  }

  Future<void> _showDraft(BuildContext context, BookDraft draft) async {
    final book = parseBook(jsonDecode(draft.snapshot));
    final accounts = {
      for (final row in book['accounts']!) row['id']: row['name'] as String,
    };
    final amounts = {for (final id in accounts.keys) id: 0};
    final entries = book['ledger_events']!;
    for (final row in entries) {
      final from = row['sourceAccountId'];
      final to = row['destinationAccountId'];
      final amount = row['amount'] as int;
      if (from != null) amounts[from] = amounts[from]! - amount;
      if (to != null) amounts[to] = amounts[to]! + amount;
    }
    final locale = MaterialLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Đối chiếu bản sổ cục bộ'),
        content: SizedBox(
          width: 480,
          height: 440,
          child: ListView(
            children: [
              for (final account in accounts.entries)
                ListTile(
                  title: Text(account.value),
                  trailing: Text(formatVnd(amounts[account.key]!)),
                ),
              const Divider(),
              if (entries.isEmpty)
                const ListTile(title: Text('Chưa có giao dịch.')),
              for (final row in entries.reversed)
                ListTile(
                  title: Text(
                    '${LedgerKind.values.singleWhere((kind) => kind.code == row['type']).label} · ${formatVnd(row['amount'] as int)}',
                  ),
                  subtitle: Text(
                    [
                      '${accounts[row['sourceAccountId']] ?? 'Bên ngoài'} → ${accounts[row['destinationAccountId']] ?? 'Bên ngoài'}',
                      locale.formatCompactDate(
                        DateTime.fromMillisecondsSinceEpoch(
                          row['createdAt'] as int,
                        ),
                      ),
                      if (row['note'] case final String note) note,
                    ].join('\n'),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  void _message(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<BookStatus>(
    valueListenable: sync,
    builder: (context, status, _) => AlertDialog(
      scrollable: true,
      title: const Text('Đồng bộ ví và hũ'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            bookSyncLabel(status),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(switch (status) {
            BookStatus.disabled => 'Bật để gửi giao dịch, hũ và kế hoạch của tài khoản này lên máy chủ tài khoản. Ví khách chỉ lưu trên thiết bị.',
            BookStatus.checking => 'Đang so phiên bản sổ với máy chủ.',
            BookStatus.synced =>
              'Máy chủ đã xác nhận bản sổ được gửi gần nhất.',
            BookStatus.offline => 'Các thay đổi vẫn lưu trên máy. App sẽ thử gửi lại khi kết nối được.',
            BookStatus.remote => 'Máy khác đã cập nhật sổ. Tải bản mới để tiếp tục từ dữ liệu máy chủ.',
            BookStatus.conflict => 'Cả máy này và máy chủ có dữ liệu khác nhau. Bạn có thể giữ sổ hiện tại hoặc tải bản máy chủ sau khi giữ lại bản cục bộ.',
            BookStatus.rejected => 'Máy chủ chưa nhận sổ. Dữ liệu vẫn lưu trên máy. Hãy kiểm tra phiên, kích thước sổ và phiên bản API.',
          }),
          if (status == BookStatus.checking)
            const Padding(
              padding: EdgeInsets.only(top: 15),
              child: LinearProgressIndicator(),
            ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => _drafts(context),
            icon: const Icon(Icons.history),
            label: const Text('Bản giữ lại'),
          ),
        ],
      ),
      actions: [
        if (status == BookStatus.disabled)
          FilledButton(
            onPressed: () => sync.enable(),
            child: const Text('Bật đồng bộ'),
          )
        else if (status == BookStatus.remote || status == BookStatus.conflict)
          FilledButton(
            onPressed: () => _download(context, status == BookStatus.conflict),
            child: const Text('Tải bản máy chủ'),
          )
        else if (status != BookStatus.checking)
          FilledButton(
            onPressed: () => sync.sync(),
            child: const Text('Kiểm tra ngay'),
          ),
        if (status != BookStatus.disabled && status != BookStatus.checking)
          TextButton(
            onPressed: () => sync.disable(),
            child: const Text('Tạm dừng'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
      ],
    ),
  );
}
