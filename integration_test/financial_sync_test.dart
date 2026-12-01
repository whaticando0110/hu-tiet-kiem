import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';

import 'package:hu_tiet_kiem/account_session.dart';
import 'package:hu_tiet_kiem/financial_sync.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_store.dart';

class _InterruptedApi extends AccountApi {
  bool offline = false;
  bool loseNextReply = false;

  @override
  Future<AccountSession> refresh(AccountSession local) {
    if (offline) throw const AccountFailure('unavailable');
    return super.refresh(local);
  }

  @override
  Future<int> uploadBook(String accessToken, BookUpload upload) async {
    final revision = await super.uploadBook(accessToken, upload);
    if (!loseNextReply) return revision;
    loseNextReply = false;
    throw const AccountFailure('unavailable');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const online = bool.fromEnvironment('BOOK_SYNC_TEST_SERVER');

  testWidgets('Tổng quan chỉ đồng bộ sau khi người dùng bật', (tester) async {
    final api = AccountApi();
    final suffix = newLedgerRequestId().replaceAll('=', '').toLowerCase();
    final session = await api.signIn(
      'ui-$suffix@example.test',
      'fixture-password-42',
      name: 'Demo đồng bộ',
    );
    final vault = AccountVault();
    await vault.save(session, api.origin);
    addTearDown(() async {
      await vault.clear();
      await vault.activate(null);
    });

    Future<void> waitFor(Finder target) async {
      final timeout = DateTime.now().add(const Duration(seconds: 18));
      while (target.evaluate().isEmpty && DateTime.now().isBefore(timeout)) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(target, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const SavingsApp());
    final syncIcon = find.byTooltip('Đồng bộ sổ');
    await waitFor(syncIcon);
    await tester.tap(find.text('Nạp ví'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('entry-amount')), '1500000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('save-entry'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    final balance = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.key == const Key('wallet-balance') &&
          widget.data == '1.500.000 đ',
    );
    await waitFor(balance);
    expect((await api.downloadBook(session.accessToken!)).revision, 0);

    await tester.tap(syncIcon);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bật đồng bộ'));
    await waitFor(find.text('Sổ đã đồng bộ'));
    final remote = await api.downloadBook(session.accessToken!);
    expect(remote.revision, 1);
    expect(remote.snapshot, contains('1500000'));
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !online);

  testWidgets(
    'SQLite giữ gói chưa xác nhận sau khi mở lại và lưu bản xung đột',
    (_) async {
      final path = '${await getDatabasesPath()}/book-queue-fixture.db';
      await deleteDatabase(path);
      addTearDown(() => deleteDatabase(path));
      var store = await SavingsStore.open(path: path);
      final empty = await store.readBookSync();
      expect(await store.queueBookUpload(), isNull);
      await store.enableBookSync();
      await store.deposit(1000000);
      final first = (await store.queueBookUpload())!;
      await store.spend(100000);
      await store.close();

      store = await SavingsStore.open(path: path);
      addTearDown(store.close);
      expect(await store.bookSyncEnabled(), isTrue);
      expect((await store.queueBookUpload())?.id, first.id);
      expect((await store.queueBookUpload())?.snapshot, first.snapshot);
      await store.acknowledgeBookUpload(first, 1);
      final second = (await store.queueBookUpload())!;
      expect(second.id, isNot(first.id));
      expect(second.revision, 1);
      final reviewed = await store.readBookSync();
      final remote = BookVersion(2, first.snapshot);
      expect(await store.downloadBook(remote, reviewed), isFalse);
      await store.deposit(300000);
      expect(
        await store.downloadBook(remote, reviewed, keepDraft: true),
        isFalse,
      );
      final latest = await store.readBookSync();
      expect(await store.downloadBook(remote, latest, keepDraft: true), isTrue);
      expect((await store.readOverview()).walletBalance, 1000000);
      expect((await store.readBookDrafts()).single.snapshot, latest.current);
      expect(await store.queueBookUpload(), isNull);
      expect(empty.base.revision, 0);
    },
  );

  testWidgets('Hai máy dùng chung tài khoản, mất mạng và gửi lại cùng mã', (
    _,
  ) async {
    final api = _InterruptedApi();
    final id = newLedgerRequestId().replaceAll('=', '').toLowerCase();
    final session = await api.signIn(
      'sync-$id@example.test',
      'fixture-password-42',
      name: 'Đồng bộ',
    );
    final separate = await api.signIn(
      'isolated-$id@example.test',
      'fixture-password-42',
      name: 'Sổ riêng',
    );
    final dir = await Directory.systemTemp.createTemp('htk-sync-test');
    addTearDown(() => dir.delete(recursive: true));
    final aStore = await SavingsStore.open(path: '${dir.path}/a.db');
    final bStore = await SavingsStore.open(path: '${dir.path}/b.db');
    addTearDown(aStore.close);
    addTearDown(bStore.close);
    final a = BookSync(aStore, api, session, onDownloaded: () {});
    final b = BookSync(bStore, api, session, onDownloaded: () {});
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    final different = (await api.refresh(separate)).accessToken!;

    await a.enable();
    await a.sync();
    a.pause();
    api.offline = true;
    await aStore.deposit(6000000);
    final jar = await aStore.createJar(
      'Laptop',
      6000000,
      initialContribution: 4000000,
    );
    final category = await aStore.saveBudgetCategory('Học tập');
    await aStore.saveBudgetLimit(category, aStore.today, 500000);
    await a.sync();
    a.pause();
    expect(a.value, BookStatus.offline);
    final pending = (await aStore.readBookSync()).pending!;
    api.offline = false;
    api.loseNextReply = true;
    await a.sync();
    expect(a.value, BookStatus.offline);
    expect((await aStore.queueBookUpload())?.id, pending.id);
    await a.sync();
    expect(a.value, BookStatus.synced);
    expect((await api.downloadBook(different)).revision, 0);

    await b.enable();
    await b.sync();
    b.pause();
    expect(b.value, BookStatus.remote);
    expect(
      await b.download(
        b.remote!,
        await bStore.readBookSync(),
        keepDraft: false,
      ),
      isTrue,
    );
    expect((await bStore.readOverview()).walletBalance, 2000000);
    expect((await bStore.readOverview()).jars.single.balance, 4000000);
    expect((await bStore.readTransactions(jarId: jar)).length, 1);
    expect((await bStore.readTransactions()).length, 2);
    final budget = (await bStore.readBudgetMonth(bStore.today)).first;
    expect(budget.name, 'Học tập');
    expect(budget.limit, 500000);

    await bStore.spend(100000);
    await b.sync();
    b.pause();
    await aStore.spend(200000);
    await a.sync();
    a.pause();
    expect(a.value, BookStatus.conflict);
    expect((await aStore.readOverview()).walletBalance, 1800000);
    expect(
      await a.download(a.remote!, await aStore.readBookSync(), keepDraft: true),
      isTrue,
    );
    expect((await aStore.readOverview()).walletBalance, 1900000);
    expect((await aStore.readBookDrafts()).length, 1);
  }, skip: !online);

  testWidgets('Android tạo hũ nhóm và mở lời mời riêng', (tester) async {
    final api = AccountApi();
    final suffix = newLedgerRequestId().replaceAll('=', '').toLowerCase();
    final session = await api.signIn(
      'group-$suffix@example.test',
      'fixture-password-42',
      name: 'Người tạo hũ',
    );
    final vault = AccountVault();
    await vault.save(session, api.origin);
    addTearDown(() async {
      await vault.clear();
      await vault.activate(null);
    });

    Future<void> waitFor(Finder finder) async {
      final deadline = DateTime.now().add(const Duration(seconds: 18));
      while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const SavingsApp());
    await waitFor(find.byKey(const Key('wallet-balance')));
    final groups = find.text('Hũ nhóm');
    await tester.scrollUntilVisible(
      groups,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(groups);
    final create = find.text('Tạo hũ nhóm');
    await waitFor(create);
    await tester.tap(create);
    await waitFor(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Du lịch nhóm');
    await tester.tap(find.text('Tiếp tục'));
    await waitFor(find.text('Đặt mục tiêu'));
    await tester.enterText(find.byType(TextField), '1000000');
    await tester.tap(find.text('Tiếp tục'));
    await waitFor(find.text('Mã mời riêng'));
    expect(find.text('Du lịch nhóm'), findsOneWidget);
    expect(find.text('0 đ / 1.000.000 đ'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, skip: !online);
}
