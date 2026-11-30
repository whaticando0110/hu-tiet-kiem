import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_plan.dart';
import 'package:hu_tiet_kiem/savings_store.dart';
import 'package:sqflite/sqflite.dart';

void registerMilestoneFourTests() {
  testWidgets('Phân bổ tính cả hũ đã lưu trữ và lịch sử lọc theo hũ, loại', (
    tester,
  ) async {
    final path = await _testPath('milestone_four_ui');
    final store = await SavingsStore.open(path: path);
    addTearDown(store.close);
    await store.deposit(1000000);
    await store.spend(200000);
    await store.createJar('Laptop', 6000000);
    await store.createJar('Du lịch', 4000000);
    final jars = (await store.readOverview()).jars;
    await store.contribute(
      jars.singleWhere((jar) => jar.name == 'Laptop').id,
      200000,
    );
    final trip = jars.singleWhere((jar) => jar.name == 'Du lịch').id;
    await store.contribute(trip, 100000);
    await store.setJarArchived(trip, archived: true);

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(SavingsApp(databasePath: path));
    await _wait(tester, find.text('Phân bổ tiền'));
    await tap(find.text('Phân bổ tiền'));
    final total = find.byKey(const Key('allocation-total'));
    await _wait(tester, total);
    expect(tester.widget<Text>(total).data, '800.000 đ');
    final bar = find.byKey(const Key('allocation-bar'));
    final segments = find.descendant(
      of: bar,
      matching: find.byType(ColoredBox),
    );
    expect(segments, findsNWidgets(3));
    final width = tester.getSize(bar).width;
    expect(tester.getSize(segments.at(0)).width, closeTo(width * .625, .5));
    for (var index = 0; index < 3; index++) {
      expect(tester.getSize(segments.at(index)).height, 14);
      expect(tester.getSize(segments.at(index)).width, greaterThan(0));
    }
    expect(find.text('500.000 đ'), findsOneWidget);
    expect(find.text('200.000 đ'), findsOneWidget);
    expect(find.text('100.000 đ · Đã lưu trữ'), findsOneWidget);
    expect(find.text('62,5%'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('12,5%'), findsOneWidget);
    await tap(find.byType(BackButton));

    await tap(find.text('Giao dịch của ví'));
    await _wait(tester, find.byTooltip('Bộ lọc'));
    await tap(find.byTooltip('Bộ lọc'));
    await _wait(tester, find.text('Bộ lọc giao dịch'));
    await tap(find.byKey(const Key('ledger-account-filter')));
    await tap(find.text('Laptop').last);
    await tap(find.byKey(const Key('ledger-kind-filter')));
    await tap(find.text('Góp từ ví').last);
    await tap(find.text('Áp dụng bộ lọc'));
    await _wait(tester, find.text('Laptop · Góp từ ví'));
    expect(find.text('Ví mô phỏng → Laptop'), findsOneWidget);
    expect(find.text('Ví mô phỏng → Du lịch'), findsNothing);
    expect(find.text('Chi từ ví'), findsNothing);
    await tap(find.byTooltip('Xóa bộ lọc'));
    await _wait(tester, find.text('Chi từ ví'));
    expect(find.text('Ví mô phỏng → Du lịch'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Lọc theo ngày địa phương tính đến hết ngày cuối', (_) async {
    final path = await _testPath('milestone_four_filter');
    final store = await SavingsStore.open(path: path);
    addTearDown(store.close);
    await store.deposit(1000000);
    await store.createJar('Laptop', 6000000);
    final jarId = (await store.readOverview()).jars.single.id;
    for (final amount in [1, 2, 3, 4]) {
      await store.contribute(jarId, amount);
    }
    final db = await openDatabase(path);
    final dates = [
      DateTime(2026, 11, 29, 23, 59, 59, 999),
      DateTime(2026, 11, 30),
      DateTime(2026, 11, 30, 23, 59, 59, 999),
      DateTime(2026, 12, 1),
    ];
    for (final (index, date) in dates.indexed) {
      await db.update(
        'ledger_events',
        {'createdAt': date.millisecondsSinceEpoch},
        where: 'seq = ?',
        whereArgs: [index + 2],
      );
    }
    final sections = await store.readTransactions(
      jarId: jarId,
      kind: LedgerKind.contribution,
      from: DateTime(2026, 11, 30),
      through: DateTime(2026, 11, 30),
    );
    expect(sections.map((entry) => entry.amount), [3, 2]);
    expect(
      await store.readTransactions(
        jarId: jarId,
        kind: LedgerKind.spend,
        from: DateTime(2026, 11, 30),
        through: DateTime(2026, 11, 30),
      ),
      isEmpty,
    );
  });

  testWidgets('Bật nhắc góp, chọn giờ và tắt trong kế hoạch', (tester) async {
    final path = await _testPath('milestone_four_reminder');
    final today = DateTime(2026, 11, 30);
    final store = await SavingsStore.open(path: path, now: () => today);
    addTearDown(store.close);
    await store.createJar('Laptop', 6000000);
    final id = (await store.readOverview()).jars.single.id;
    const setting = ReminderSettings(enabled: true, minuteOfDay: 1140);
    await expectLater(
      store.saveReminder(id, setting),
      throwsA(isA<SavingsException>()),
    );
    await store.savePlan(
      expected: await store.readPlanSnapshot(id),
      proposal: SavingsPlan(deadline: DateTime(2026, 12, 2), amount: 2000000),
    );
    await tester.pumpWidget(SavingsApp(databasePath: path, now: () => today));
    await _wait(tester, find.byKey(const Key('wallet-balance')));
    await tester.tap(
      find.widgetWithText(NavigationDestination, 'Hũ tiết kiệm'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Laptop'));
    final plan = find.text('Kế hoạch góp');
    await _wait(tester, plan);
    await tester.ensureVisible(plan);
    await tester.tap(plan);
    final toggle = find.widgetWithText(SwitchListTile, 'Nhắc góp');
    await _wait(tester, toggle);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    final hour = find.text('Giờ nhắc 19:00');
    await _wait(tester, hour);
    final enabled = (await store.readPlanSnapshot(id)).reminder!;
    expect(enabled.enabled, isTrue);
    expect(enabled.minuteOfDay, 1140);
    await tester.ensureVisible(hour);
    await tester.tap(hour);
    await tester.pumpAndSettle();
    final locale = MaterialLocalizations.of(
      tester.element(find.byType(TimePickerDialog)),
    );
    await tester.tap(find.text(locale.okButtonLabel));
    await tester.pumpAndSettle();
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await _wait(tester, find.text('Đang tắt'));
    expect((await store.readPlanSnapshot(id)).reminder!.enabled, isFalse);
    expect(await store.readTransactions(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<String> _testPath(String name) async {
  final path = '${await getDatabasesPath()}/$name.db';
  await deleteDatabase(path);
  addTearDown(() => deleteDatabase(path));
  return path;
}

Future<void> _wait(WidgetTester tester, Finder finder) async {
  final end = DateTime.now().add(const Duration(seconds: 35));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  expect(finder, findsWidgets);
  await tester.pumpAndSettle();
}
