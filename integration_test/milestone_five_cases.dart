import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_plan.dart';
import 'package:hu_tiet_kiem/savings_store.dart';
import 'package:sqflite/sqflite.dart';

void registerMilestoneFiveTests() {
  const endpoint = String.fromEnvironment('M5_ADVICE_ENDPOINT');
  const online = bool.fromEnvironment('M5_ADVICE_ONLINE');
  testWidgets(
    'M5 Laptop ${online ? 'online' : 'offline'}: gợi ý, xem trước và xác nhận',
    (tester) async {
      final today = DateTime(2026, 11, 17);
      final path = '${await getDatabasesPath()}/milestone_five_laptop.db';
      await deleteDatabase(path);
      addTearDown(() => deleteDatabase(path));
      final store = await SavingsStore.open(path: path, now: () => today);
      addTearDown(store.close);
      await store.deposit(4000000);
      await store.createJar('Laptop', 6000000);
      final jarId = (await store.readOverview()).jars.single.id;
      await store.contribute(jarId, 4000000);
      await store.savePlan(
        expected: await store.readPlanSnapshot(jarId),
        proposal: SavingsPlan(
          deadline: DateTime(2026, 12, 7),
          amount: 500000,
          weekday: DateTime.monday,
        ),
      );

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> waitFor(Finder finder) async {
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 20));
          while (finder.evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await tester.pump(const Duration(milliseconds: 120));
            await Future<void>.delayed(const Duration(milliseconds: 40));
          }
        });
        expect(finder, findsOneWidget);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(SavingsApp(databasePath: path, now: () => today));
      await waitFor(find.byKey(const Key('wallet-balance')));
      await tap(find.widgetWithText(NavigationDestination, 'Hũ tiết kiệm'));
      await tap(find.text('Laptop'));
      final plan = find.text('Kế hoạch góp');
      await waitFor(plan);
      await tap(plan);
      final advice = find.text('AI hỗ trợ chọn');
      await waitFor(advice);
      await tap(advice);
      await waitFor(find.text('AI tích hợp'));

      if (online) {
        expect(endpoint, isNotEmpty);
        await tap(find.text('Kết nối API riêng'));
        await tester.enterText(
          find.byKey(const Key('plan-advice-url')),
          endpoint,
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tap(find.text('Lưu địa chỉ'));
        await waitFor(find.text('API riêng đang bật'));
        await tap(find.text('Tự mô tả'));
        final input = find.widgetWithText(TextField, 'Mô tả ưu tiên');
        await tester.enterText(
          input,
          'Tôi có thể mua laptop muộn hơn nhưng chỉ góp tối đa 500.000 đ mỗi tuần.',
        );
      } else {
        await tap(find.text('Giữ cả hai'));
        await tap(find.text('Nhận gợi ý'));
        await waitFor(find.text('Gợi ý từ AI tích hợp'));
        expect(find.text('Xem trước phương án'), findsNothing);
        await tap(find.text('Tự mô tả'));
        await tester.enterText(
          find.widgetWithText(TextField, 'Mô tả ưu tiên'),
          'Tôi có thể mua laptop muộn hơn nhưng chỉ góp tối đa 500.000 đ mỗi tuần.',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }

      await tap(find.text('Nhận gợi ý'));
      final source = find.text(
        online ? 'Gợi ý từ API riêng' : 'Gợi ý từ AI tích hợp',
      );
      await waitFor(source);
      expect(find.text('Giữ mức góp'), findsOneWidget);
      await tap(find.text('Xem trước phương án'));
      final preview = find.byKey(const Key('preview-plan'));
      await waitFor(preview);
      expect(
        find.descendant(of: preview, matching: find.text('14/12/2026')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: preview, matching: find.text('500.000 đ')),
        findsOneWidget,
      );
      expect(
        (await store.readPlanSnapshot(jarId)).plan!.deadline,
        DateTime.utc(2026, 12, 7),
      );
      await tap(find.text('Xác nhận kế hoạch'));
      await waitFor(
        find.descendant(
          of: find.byKey(const Key('current-plan')),
          matching: find.text('14/12/2026'),
        ),
      );
      final saved = await store.readPlanSnapshot(jarId);
      expect(saved.plan!.deadline, DateTime.utc(2026, 12, 14));
      expect(saved.plan!.amount, 500000);
      expect(saved.balance, 4000000);
      expect((await store.readTransactions()).length, 2);
      await tap(advice);
      if (online) {
        await waitFor(find.text('API riêng đang bật'));
        await tap(find.text('Chỉnh API riêng'));
        await tap(find.text('Dùng AI tích hợp'));
        await waitFor(find.text('AI tích hợp'));
      }
      await tap(find.text('Nhận gợi ý'));
      await waitFor(find.textContaining('đang đúng tiến độ'));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
