import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_plan.dart';
import 'package:hu_tiet_kiem/savings_store.dart';
import 'package:sqflite/sqflite.dart';

void registerRequirementCompletionTests() {
  testWidgets('FR02 tạo hũ góp ban đầu nguyên tử, đổi tên và biểu tượng', (
    tester,
  ) async {
    final today = DateTime(2026, 11, 30);
    final path = await _databasePath('fr02_jar');
    final store = await SavingsStore.open(path: path, now: () => today);
    addTearDown(store.close);
    await store.deposit(800000);

    await expectLater(
      store.createJar(
        'Không lưu',
        1000000,
        initialContribution: 900000,
        deadline: today,
        requestId: 'create',
      ),
      throwsA(isA<SavingsException>()),
    );
    expect((await store.readOverview()).jars, isEmpty);
    expect((await store.readTransactions()).length, 1);

    Future<void> create() => store.createJar(
      'Đồ án',
      1000000,
      initialContribution: 400000,
      deadline: DateTime(2026, 12, 2),
      icon: JarIcon.laptop,
      requestId: 'create',
    );
    await Future.wait([create(), create()]);
    final overview = await store.readOverview();
    final jar = overview.jars.single;
    expect(overview.walletBalance, 400000);
    expect(jar.balance, 400000);
    expect(jar.icon, JarIcon.laptop);
    expect(jar.plan?.amount, 200000);
    expect(jar.plan?.weekday, isNull);
    expect((await store.readTransactions()).length, 2);

    await tester.pumpWidget(SavingsApp(databasePath: path, now: () => today));
    await _wait(tester, find.byKey(const Key('wallet-balance')));
    await _tap(
      tester,
      find.widgetWithText(NavigationDestination, 'Hũ tiết kiệm'),
    );
    await _tap(tester, find.text('Đồ án'));
    final edit = find.text('Sửa tên và biểu tượng');
    await _wait(tester, edit);
    await _tap(tester, edit);
    await tester.enterText(find.byKey(const Key('jar-name')), 'Máy tính');
    await _tap(tester, find.byKey(const Key('jar-icon')));
    await _tap(tester, find.text('Quà tặng').last);
    await _tap(tester, find.byKey(const Key('jar-color')));
    await _tap(tester, find.text('Tím').last);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Lưu thông tin'));
    await _wait(tester, find.text('Máy tính'));
    final updated = (await store.readOverview()).jars.single;
    expect(updated.balance, jar.balance);
    expect(updated.plan, jar.plan);
    expect(updated.icon, JarIcon.gift);
    expect(updated.color, JarColor.purple);
    expect((await store.readTransactions()).length, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('FR07 tổng nạp chi theo kỳ và đảo giao dịch ở kỳ sau', (
    tester,
  ) async {
    var date = DateTime(2026, 10, 31, 23, 59, 59, 999);
    final path = await _databasePath('fr07_totals');
    final store = await SavingsStore.open(path: path, now: () => date);
    addTearDown(store.close);
    await store.deposit(1000000);
    await store.spend(200000);
    final ledger = await store.readTransactions();
    await store.createJar('Bàn học', 600000);
    final jar = (await store.readOverview()).jars.single;
    await store.contribute(jar.id, 300000);
    date = DateTime(2026, 11);
    await store.withdraw(jar.id, 300000);
    await store.reverse(ledger.first.id, reason: 'Chi nhầm');
    await store.reverse(ledger.last.id, reason: 'Nạp nhầm');
    await store.deposit(500000);

    expect(
      await store.readWalletPeriod(
        from: DateTime(2026, 10, 31),
        through: DateTime(2026, 10, 31),
      ),
      (deposits: 1000000, spending: 200000),
    );
    expect(await store.readWalletPeriod(from: date, through: date), (
      deposits: -500000,
      spending: -200000,
    ));
    final noActivity = DateTime(2026, 11, 2);
    expect(
      await store.readWalletPeriod(from: noActivity, through: noActivity),
      (deposits: 0, spending: 0),
    );

    await tester.pumpWidget(SavingsApp(databasePath: path, now: () => date));
    final allocation = find.text('Phân bổ tiền');
    await _wait(tester, allocation);
    await _tap(tester, allocation);
    final period = find.text('Tổng nạp/chi theo kỳ');
    await _wait(tester, period);
    await _tap(tester, period);
    final deposit = find.byKey(const Key('period-deposits'));
    final spending = find.byKey(const Key('period-spending'));
    await _wait(tester, deposit);
    expect(tester.widget<Text>(deposit).data, '−500.000 đ');
    expect(tester.widget<Text>(spending).data, '−200.000 đ');
    expect(find.byKey(const Key('period-comparison')), findsOneWidget);
    await _tap(tester, find.text('Xem giao dịch trong kỳ'));
    final search = find.byKey(const Key('ledger-search'));
    await _wait(tester, search);
    expect(find.text('Rút về ví'), findsNothing);
    await tester.enterText(search, 'NẠP NHẦM');
    await tester.pumpAndSettle();
    expect(find.textContaining('Nạp nhầm'), findsOneWidget);
    expect(find.textContaining('Chi nhầm'), findsNothing);
    Navigator.of(tester.element(search)).pop();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Tháng trước'));
    await _wait(tester, deposit);
    expect(tester.widget<Text>(deposit).data, '1.000.000 đ');
    expect(tester.widget<Text>(spending).data, '200.000 đ');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Tổng quan mở kế hoạch thiếu hụt và có các tab nghiệp vụ', (
    tester,
  ) async {
    final today = DateTime(2026, 11, 17);
    final path = await _databasePath('overview_risk');
    final store = await SavingsStore.open(path: path, now: () => today);
    addTearDown(store.close);
    await store.deposit(6000000);
    final id = await store.createJar('Laptop', 6000000);
    await store.contribute(id, 4000000);
    await store.savePlan(
      expected: await store.readPlanSnapshot(id),
      proposal: SavingsPlan(
        deadline: DateTime(2026, 12, 7),
        amount: 500000,
        weekday: DateTime.monday,
      ),
    );
    await tester.pumpWidget(SavingsApp(databasePath: path, now: () => today));
    await _wait(tester, find.byKey(const Key('wallet-balance')));
    final risk = find.byKey(const Key('overview-risk'));
    await tester.scrollUntilVisible(risk, 180);
    expect(find.textContaining('Dự kiến thiếu 500.000 đ'), findsOneWidget);
    await _tap(tester, risk);
    final shortfall = find.text('Dự kiến thiếu 500.000 đ');
    await _wait(tester, shortfall);
    Navigator.of(tester.element(shortfall)).pop();
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(NavigationDestination, 'Giao dịch'));
    await _wait(tester, find.byKey(const Key('ledger-search')));
    await _tap(tester, find.widgetWithText(NavigationDestination, 'Thống kê'));
    await _wait(tester, find.text('Tổng nạp/chi theo kỳ'));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<String> _databasePath(String file) async {
  final path = '${await getDatabasesPath()}/$file.db';
  await deleteDatabase(path);
  addTearDown(() => deleteDatabase(path));
  return path;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _wait(WidgetTester tester, Finder finder) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  expect(finder, findsOneWidget);
  await tester.pumpAndSettle();
}
