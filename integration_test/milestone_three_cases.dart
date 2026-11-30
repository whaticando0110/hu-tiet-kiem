import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_plan.dart';
import 'package:hu_tiet_kiem/savings_store.dart';
import 'package:sqflite/sqflite.dart';

void registerMilestoneThreeTests() {
  testWidgets(
    'Laptop offline: tạo lịch, so sánh hai phương án và lưu khi xác nhận',
    (tester) async {
      var today = DateTime(2026, 11, 16);
      final path = await _planTestPath('milestone_three_laptop');
      final store = await SavingsStore.open(path: path, now: () => today);
      addTearDown(store.close);
      final jarId = await _seedLaptop(store);
      final originalLedger = (await store.readTransactions())
          .map((entry) => entry.id)
          .toList();
      final current = find.byKey(const Key('current-plan'));
      final preview = find.byKey(const Key('preview-plan'));
      Finder metric(Finder card, String value) =>
          find.descendant(of: card, matching: find.text(value));

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(SavingsApp(databasePath: path, now: () => today));
      await _waitFor(tester, find.byKey(const Key('wallet-balance')));
      await tap(find.widgetWithText(NavigationDestination, 'Hũ tiết kiệm'));
      await tap(find.text('Laptop'));
      await _waitFor(tester, find.text('Kế hoạch góp'));
      await tap(find.text('Kế hoạch góp'));
      await _waitFor(tester, find.text('Tạo kế hoạch góp'));
      await tap(find.text('Tạo kế hoạch góp'));
      await tap(find.text('Hằng tuần'));
      expect(find.text('Thứ Hai'), findsOneWidget);
      await tap(find.text('Chọn ngày hạn'));
      final locale = MaterialLocalizations.of(
        tester.element(find.byType(DatePickerDialog)),
      );
      await tap(find.byTooltip(locale.nextMonthTooltip));
      await tap(find.text('7').hitTestable().first);
      await tap(find.text(locale.okButtonLabel));
      expect(find.text('Ngày hạn 07/12/2026'), findsOneWidget);
      final amount = find.byKey(const Key('plan-amount'));
      await tester.enterText(amount, '500000');
      await tap(find.text('Xem trước kế hoạch'));
      await _waitFor(tester, preview);
      expect(metric(preview, '4 kỳ'), findsOneWidget);
      expect((await store.readPlanSnapshot(jarId)).plan, isNull);
      await tap(find.text('Xác nhận kế hoạch'));
      await _waitFor(tester, metric(current, '07/12/2026'));
      expect(metric(current, '4 kỳ'), findsOneWidget);
      expect(find.text('Dự kiến thiếu 500.000 đ'), findsNothing);
      expect((await store.readPlanSnapshot(jarId)).plan!.amount, 500000);

      today = DateTime(2026, 11, 17);
      await tap(find.byType(BackButton));
      await _waitFor(tester, find.text('Dự kiến thiếu 500.000 đ'));
      await tap(find.text('Kế hoạch góp'));
      await _waitFor(tester, metric(current, '3 kỳ'));
      await tap(find.text('Giữ hạn'));
      await _waitFor(tester, preview);
      expect(metric(preview, '07/12/2026'), findsOneWidget);
      expect(metric(preview, '666.667 đ'), findsOneWidget);
      expect(metric(preview, '666.666 đ'), findsOneWidget);
      await tap(find.byType(BackButton));
      await _waitFor(tester, current);
      final unchanged = (await store.readPlanSnapshot(jarId)).plan!;
      expect(unchanged.amount, 500000);
      expect(unchanged.deadline, DateTime.utc(2026, 12, 7));

      await tap(find.text('Giữ mức góp'));
      await _waitFor(tester, preview);
      expect(metric(preview, '14/12/2026'), findsOneWidget);
      expect(metric(preview, '500.000 đ'), findsOneWidget);
      expect(metric(preview, '4 kỳ'), findsOneWidget);
      expect(find.text('4.000.000 đ'), findsOneWidget);
      await tap(find.text('Xác nhận kế hoạch'));
      await _waitFor(tester, metric(current, '14/12/2026'));
      final saved = await store.readPlanSnapshot(jarId);
      expect(saved.balance, 4000000);
      expect(saved.plan!.amount, 500000);
      expect(saved.plan!.deadline, DateTime.utc(2026, 12, 14));
      expect(
        (await store.readTransactions()).map((entry) => entry.id),
        originalLedger,
      );

      await tap(find.text('Sửa kế hoạch'));
      await tap(find.text('Hằng ngày'));
      expect(find.byKey(const Key('plan-weekday')), findsNothing);
      await tap(find.text('Xem trước kế hoạch'));
      await _waitFor(tester, metric(preview, '28 kỳ'));
      await tap(find.text('Xác nhận kế hoạch'));
      await _waitFor(tester, metric(current, '28 kỳ'));
      expect((await store.readPlanSnapshot(jarId)).plan!.weekday, isNull);
      expect(
        (await store.readTransactions()).map((entry) => entry.id),
        originalLedger,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Tính lại xem trước khi số dư đổi rồi mới lưu phương án Giữ hạn',
    (tester) async {
      final today = DateTime(2026, 11, 17);
      final path = await _planTestPath('milestone_three_review');
      final store = await SavingsStore.open(path: path, now: () => today);
      addTearDown(store.close);
      final jarId = await _seedLaptop(store);
      await store.savePlan(
        expected: await store.readPlanSnapshot(jarId),
        proposal: _weeklyLaptop(),
      );

      await tester.pumpWidget(SavingsApp(databasePath: path, now: () => today));
      await _waitFor(tester, find.byKey(const Key('wallet-balance')));
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'Hũ tiết kiệm'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Laptop'));
      final planButton = find.text('Kế hoạch góp');
      await _waitFor(tester, planButton);
      await tester.ensureVisible(planButton);
      await tester.tap(planButton);
      final keepDeadline = find.text('Giữ hạn');
      await _waitFor(tester, keepDeadline);
      await tester.ensureVisible(keepDeadline);
      await tester.tap(keepDeadline);
      final current = find.byKey(const Key('current-plan'));
      final preview = find.byKey(const Key('preview-plan'));
      final confirm = find.text('Xác nhận kế hoạch');
      await _waitFor(tester, preview);
      expect(
        find.descendant(of: preview, matching: find.text('666.667 đ')),
        findsOneWidget,
      );

      await store.withdraw(jarId, 100000);
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await _waitFor(
        tester,
        find.text('Dữ liệu đã thay đổi. Hãy xem lại số liệu mới rồi xác nhận.'),
      );
      expect(
        find.descendant(of: preview, matching: find.text('700.000 đ')),
        findsOneWidget,
      );
      expect((await store.readPlanSnapshot(jarId)).plan!.amount, 500000);
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await _waitFor(
        tester,
        find.descendant(of: current, matching: find.text('700.000 đ')),
      );
      final saved = await store.readPlanSnapshot(jarId);
      expect(saved.balance, 3900000);
      expect(saved.plan!.deadline, DateTime.utc(2026, 12, 7));
      expect((await store.readTransactions()).length, 3);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('SQLite bảo vệ xác nhận cũ và giữ kế hoạch sau đóng mở', (
    _,
  ) async {
    var today = DateTime(2026, 11, 17);
    final path = await _planTestPath('milestone_three_guard');
    var store = await SavingsStore.open(path: path, now: () => today);
    addTearDown(() => store.close());
    final jarId = await _seedLaptop(store);
    final initial = await store.readPlanSnapshot(jarId);
    final plan = _weeklyLaptop();
    await store.savePlan(expected: initial, proposal: plan);
    await expectLater(
      store.savePlan(expected: initial, proposal: plan),
      throwsA(isA<PlanChanged>()),
    );
    final loaded = await store.readPlanSnapshot(jarId);
    await store.updateTarget(jarId, 6100000);
    await expectLater(
      store.savePlan(expected: loaded, proposal: plan),
      throwsA(isA<PlanChanged>()),
    );
    final updated = await store.readPlanSnapshot(jarId);
    today = DateTime(2026, 11, 18);
    await expectLater(
      store.savePlan(expected: updated, proposal: plan),
      throwsA(isA<PlanChanged>()),
    );
    await store.setJarArchived(jarId, archived: true);
    await expectLater(
      store.savePlan(
        expected: await store.readPlanSnapshot(jarId),
        proposal: plan,
      ),
      throwsA(isA<SavingsException>()),
    );
    await store.setJarArchived(jarId, archived: false);
    await store.close();
    store = await SavingsStore.open(path: path, now: () => today);
    final reopened = await store.readPlanSnapshot(jarId);
    expect(reopened.plan, plan);
    expect(reopened.target, 6100000);
    expect(reopened.balance, 4000000);
    expect((await store.readTransactions()).length, 2);
  });
}

SavingsPlan _weeklyLaptop() => SavingsPlan(
  deadline: DateTime(2026, 12, 7),
  amount: 500000,
  weekday: DateTime.monday,
);

Future<int> _seedLaptop(SavingsStore store) async {
  await store.deposit(4000000);
  await store.createJar('Laptop', 6000000);
  final jarId = (await store.readOverview()).jars.single.id;
  await store.contribute(jarId, 4000000);
  return jarId;
}

Future<String> _planTestPath(String name) async {
  final path = '${await getDatabasesPath()}/$name.db';
  await deleteDatabase(path);
  addTearDown(() => deleteDatabase(path));
  return path;
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  final limit = DateTime.now().add(const Duration(seconds: 25));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(limit)) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  expect(finder, findsWidgets);
  await tester.pumpAndSettle();
}
