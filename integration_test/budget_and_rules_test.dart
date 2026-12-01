import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Ngân sách, bút toán đảo và mở giao dịch đúng danh mục', (
    _,
  ) async {
    final directory = await Directory.systemTemp.createTemp('budget-test');
    addTearDown(() => directory.delete(recursive: true));
    var today = DateTime(2026, 12, 1);
    final store = await SavingsStore.open(
      path: '${directory.path}/budget.db',
      now: () => today,
    );
    addTearDown(store.close);
    final category = await store.saveBudgetCategory('Học tập');
    await store.saveBudgetLimit(category, today, 500000);
    await store.deposit(2000000);
    final jar = await store.createJar('Laptop', 3000000);
    await store.contribute(jar, 400000);
    final request = newLedgerRequestId();
    await store.spendWithFeatures(
      350000,
      request,
      'Mua sách',
      categoryId: category,
    );
    await store.spendWithFeatures(
      350000,
      request,
      'Mua sách',
      categoryId: category,
    );
    var line = (await store.readBudgetMonth(today))
        .singleWhere((item) => item.id == category);
    expect(line.limit! - line.spent, 150000);
    final items = await store.readTransactions(
      onlyExpenses: true,
      expenseCategory: category,
      from: today,
      through: today,
    );
    expect(items.single.amount, 350000);
    await store.reverse(items.single.id);
    line = (await store.readBudgetMonth(today))
        .singleWhere((item) => item.id == category);
    expect(line.spent, 0);
    await store.spendWithFeatures(
      120000,
      newLedgerRequestId(),
      'Khóa học',
      categoryId: category,
    );
    final latest = (await store.readTransactions(
      onlyExpenses: true,
      expenseCategory: category,
    )).first;
    final december = today;
    today = DateTime(2027, 1, 1);
    await store.reverse(latest.id);
    expect((await store.readBudgetMonth(december)).first.spent, 120000);
    expect((await store.readBudgetMonth(today)).first.spent, -120000);
    expect((await store.readBudgetMonth(today)).first.limit, isNull);
    expect(await store.readMonthSaved(december), 400000);
    await expectLater(
      store.removeBudgetCategory(category),
      throwsA(isA<SavingsException>()),
    );
    final draft = await store.saveBudgetCategory(
      'Du lịch',
      budget: (month: december, limit: 500000),
    );
    await store.saveBudgetCategory(
      'Đi lại',
      id: draft,
      budget: (month: today, limit: 200000),
    );
    expect(
      (await store.readBudgetCategories()).any((item) => item.name == 'Đi lại'),
      isTrue,
    );
    await store.removeBudgetCategory(draft);
    expect((await store.readBudgetCategories()).last.name, 'Học tập');
  });

  testWidgets(
    'Phân bổ tiền nạp và làm tròn nguyên tử, gửi lại chỉ ghi một lần',
    (_) async {
      final directory = await Directory.systemTemp.createTemp(
        'allocation-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = await SavingsStore.open(
        path: '${directory.path}/allocation.db',
      );
      addTearDown(store.close);
      final laptop = await store.createJar('Laptop', 3000000);
      final reserve = await store.createJar('Dự phòng', 3000000);
      final rules = [
        (jarId: laptop, amount: 0, percent: 30),
        (jarId: reserve, amount: 0, percent: 20),
      ];
      await store.saveSplitRules(rules);
      final deposit = newLedgerRequestId();
      await store.depositAndSplit(2000000, rules, requestId: deposit);
      await store.depositAndSplit(2000000, rules, requestId: deposit);
      var overview = await store.readOverview();
      expect(overview.walletBalance, 1000000);
      expect(overview.balanceForAccount(laptop), 600000);
      expect(overview.balanceForAccount(reserve), 400000);
      expect(await store.readTransactions(), hasLength(3));
      final roundup = (jarId: reserve, unit: 10000);
      await store.saveRoundup(roundup);
      final purchase = newLedgerRequestId();
      await store.spendWithFeatures(37000, purchase, 'Chi', rounding: roundup);
      await store.spendWithFeatures(37000, purchase, 'Chi', rounding: roundup);
      overview = await store.readOverview();
      expect(overview.walletBalance, 960000);
      expect(overview.balanceForAccount(reserve), 403000);
      expect(await store.readTransactions(), hasLength(5));
      await expectLater(
        store.spendWithFeatures(
          959999,
          newLedgerRequestId(),
          'Vượt',
          rounding: roundup,
        ),
        completes,
      );
      expect((await store.readOverview()).walletBalance, 0);
      await expectLater(
        store.spendWithFeatures(
          1,
          newLedgerRequestId(),
          'Vượt',
          rounding: roundup,
        ),
        throwsA(isA<SavingsException>()),
      );
      expect(await store.readTransactions(), hasLength(7));
      await store.deposit(39000);
      await expectLater(
        store.spendWithFeatures(
          37000,
          newLedgerRequestId(),
          'Vượt khi làm tròn',
          rounding: roundup,
        ),
        throwsA(isA<SavingsException>()),
      );
      expect((await store.readOverview()).walletBalance, 39000);
      expect(await store.readTransactions(), hasLength(8));
    },
  );

  testWidgets('Lịch tháng ngày 31 xử lý ngày cuối tháng và chống ghi trùng', (
    _,
  ) async {
    final directory = await Directory.systemTemp.createTemp('periodic-test');
    addTearDown(() => directory.delete(recursive: true));
    var today = DateTime(2027, 2, 27);
    final store = await SavingsStore.open(
      path: '${directory.path}/periodic.db',
      now: () => today,
    );
    addTearDown(store.close);
    final jar = await store.createJar('Đến hạn', 300000);
    await store.savePeriodicRule((
      jarId: jar,
      amount: 200000,
      monthly: true,
      day: 31,
      starts: today,
      automatic: false,
    ));
    expect(await store.readDues(), isEmpty);
    today = DateTime(2027, 2, 28);
    final due = (await store.readDues()).single;
    await expectLater(
      store.postPeriodic(due),
      throwsA(isA<SavingsException>()),
    );
    await store.deposit(500000);
    await Future.wait([store.postPeriodic(due), store.postPeriodic(due)]);
    expect((await store.readDues()).single.recorded, isTrue);
    expect((await store.readOverview()).balanceForAccount(jar), 200000);
    today = DateTime(2027, 3, 1);
    expect(await store.readDues(), isEmpty);
    today = DateTime(2027, 3, 31);
    final next = (await store.readDues()).single;
    expect(next.amount, 100000);
    await store.postPeriodic(next);
    expect((await store.readOverview()).balanceForAccount(jar), 300000);
  });

  testWidgets('SQLite giữ dữ liệu schema 6 khi nâng lên 7', (_) async {
    final directory = await Directory.systemTemp.createTemp('schema-seven');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/existing.db';
    var store = await SavingsStore.open(path: path);
    await store.deposit(200000);
    final jar = await store.createJar(
      'Hũ cũ',
      300000,
      initialContribution: 100000,
    );
    await store.close();
    final db = await openDatabase(path);
    await db.transaction((tx) async {
      await tx.execute('DROP TABLE book_features');
      await tx.execute('PRAGMA user_version = 6');
    });
    await db.close();
    store = await SavingsStore.open(path: path);
    addTearDown(store.close);
    expect((await store.readOverview()).walletBalance, 100000);
    expect((await store.readOverview()).balanceForAccount(jar), 100000);
    expect(await store.readTransactions(), hasLength(2));
    expect(await store.readBudgetCategories(), isEmpty);
  });

  testWidgets('TC33 migration lỗi không đổi phiên bản và giao dịch cũ', (
    _,
  ) async {
    final directory = await Directory.systemTemp.createTemp(
      'migration-rollback',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/existing.db';
    final store = await SavingsStore.open(path: path);
    await store.deposit(175000);
    await store.close();
    var db = await openDatabase(path);
    await db.transaction((tx) async {
      await tx.execute('DROP TABLE book_features');
      await tx.execute('CREATE VIEW book_features AS SELECT 1');
      await tx.execute('PRAGMA user_version = 6');
    });
    final before = await db.query('ledger_events');
    await db.close();
    await expectLater(
      SavingsStore.open(path: path),
      throwsA(isA<DatabaseException>()),
    );
    db = await openDatabase(path);
    expect(await db.getVersion(), 6);
    expect(await db.query('ledger_events'), before);
    await db.execute('DROP VIEW book_features');
    await db.close();
    final recovered = await SavingsStore.open(path: path);
    addTearDown(recovered.close);
    expect((await recovered.readOverview()).walletBalance, 175000);
  });

  testWidgets('TC34 đo truy vấn 1.000 giao dịch trên Android', (_) async {
    final directory = await Directory.systemTemp.createTemp('ledger-volume');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/ledger.db';
    final empty = await SavingsStore.open(path: path);
    await empty.close();
    final db = await openDatabase(path);
    final batch = db.batch();
    final timestamp = DateTime(2026, 12, 1).millisecondsSinceEpoch;
    for (var index = 0; index < 1000; index++) {
      batch.insert('ledger_events', {
        'destinationAccountId': 1,
        'amount': 1000,
        'type': 'DEPOSIT',
        'createdAt': timestamp + index,
      });
    }
    await batch.commit(noResult: true);
    await db.close();
    final store = await SavingsStore.open(path: path);
    addTearDown(store.close);
    final clock = Stopwatch()..start();
    final entries = await store.readTransactions(
      from: DateTime(2026, 12, 1),
      through: DateTime(2026, 12, 1),
    );
    final historyMs = clock.elapsedMilliseconds;
    clock.reset();
    final overview = await store.readOverview();
    final overviewMs = clock.elapsedMilliseconds;
    debugPrint(
      'TC34 1.000 giao dịch · đọc lịch sử ${historyMs}ms · tổng quan ${overviewMs}ms',
    );
    expect(entries, hasLength(1000));
    expect(overview.walletBalance, 1000000);
  });

  testWidgets('Sổ trải nghiệm Figma tách biệt sổ đang dùng', (tester) async {
    final path = '${await getDatabasesPath()}/sample_book_ui_test.db';
    await deleteDatabase(path);
    addTearDown(() => deleteDatabase(path));
    Future<void> waitFor(Finder finder) async {
      final deadline = DateTime.now().add(const Duration(seconds: 12));
      while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 75));
      }
      expect(finder, findsOneWidget);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(SavingsApp(databasePath: path));
    final wallet = find.byKey(const Key('wallet-balance'));
    await waitFor(wallet);
    expect(tester.widget<Text>(wallet).data, '0 đ');
    final open = find.text('Thử sổ mẫu');
    await tester.scrollUntilVisible(
      open,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(open);
    await waitFor(find.text('Sổ trải nghiệm'));
    await waitFor(wallet);
    expect(tester.widget<Text>(wallet).data, '1.650.000 đ');
    final budget = find.text('Ngân sách');
    await tester.scrollUntilVisible(
      budget,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(budget);
    await waitFor(find.text('Học tập'));
    await tester.tap(find.text('Học tập'));
    final purchase = find.textContaining('Mua sách');
    await waitFor(purchase);
    Navigator.of(tester.element(purchase)).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Ngân sách theo danh mục'))).pop();
    await tester.pumpAndSettle();
    final rules = find.text('Quy tắc tiết kiệm');
    await tester.scrollUntilVisible(
      rules,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(rules);
    final addRule = find.text('Thêm hũ nhận khoản nạp');
    await waitFor(addRule);
    await tester.tap(addRule);
    await waitFor(find.text('Quy tắc chia tiền'));
    final ruleField = find.widgetWithText(TextFormField, 'Tỷ lệ (%)');
    await tester.enterText(ruleField, '30');
    await tester.tap(find.text('Lưu'));
    await waitFor(find.text('30%'));
    Navigator.of(tester.element(find.text('30%'))).pop();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      wallet,
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Nạp ví'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('entry-amount')), '1000000');
    final apply = find.text('Áp dụng quy tắc chia tiền');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await waitFor(find.textContaining('· 300.000 đ'));
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Thoát sổ mẫu'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      wallet,
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await waitFor(wallet);
    expect(tester.widget<Text>(wallet).data, '0 đ');
  });
}
