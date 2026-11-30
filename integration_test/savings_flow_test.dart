import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_store.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';

import 'milestone_four_cases.dart';
import 'fr_completion_cases.dart';
import 'milestone_five_cases.dart';
import 'milestone_three_cases.dart';
import 'milestone_two_cases.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Nạp ví, tạo hũ và góp tiền qua SQLite', (tester) async {
    final path = '${await getDatabasesPath()}/android_foundation_ui_test.db';
    await deleteDatabase(path);
    addTearDown(() => deleteDatabase(path));

    final amount = find.byKey(const Key('entry-amount'));
    final save = find.byKey(const Key('save-entry'));
    final walletBalance = find.byKey(const Key('wallet-balance'));
    final jarBalance = find.byKey(const Key('jar-balance'));
    final jarsTab = find.widgetWithText(NavigationDestination, 'Hũ tiết kiệm');

    Future<void> waitFor(String description, bool Function() ready) async {
      final deadline = DateTime.now().add(const Duration(minutes: 2));
      while (!ready() && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(ready(), isTrue, reason: description);
      await tester.pumpAndSettle();
    }

    bool showsBalance(Finder finder, String balance) => finder.evaluate().any(
      (element) => (element.widget as Text).data == balance,
    );

    await tester.pumpWidget(SavingsApp(databasePath: path));
    await waitFor(
      'Ví mới có số dư 0 đ',
      () => showsBalance(walletBalance, '0 đ'),
    );

    await tester.tap(find.text('Nạp ví'));
    await tester.pumpAndSettle();
    await tester.enterText(amount, '0');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Nhập số nguyên dương.'), findsOneWidget);
    await tester.enterText(amount, '1.000.000');
    await tester.enterText(
      find.byKey(const Key('entry-note')),
      'Tiền tiết kiệm',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await waitFor(
      'Ví hiển thị số dư sau khi nạp',
      () => showsBalance(walletBalance, '1.000.000 đ'),
    );

    await tester.tap(jarsTab);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo hũ'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('jar-name')), 'Laptop');
    await tester.enterText(amount, '6000000');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await waitFor(
      'Tạo hũ xong và đóng biểu mẫu',
      () => save.evaluate().isEmpty,
    );
    await waitFor('Hũ mới có số dư 0 đ', () => showsBalance(jarBalance, '0 đ'));

    await tester.tap(find.text('Góp từ ví'));
    await tester.pumpAndSettle();
    await tester.enterText(amount, '1000001');
    await tester.tap(save);
    await waitFor(
      'Từ chối góp vượt số dư',
      () => find
          .text('Số dư ví không đủ để góp số tiền này.')
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(amount);
    await tester.pumpAndSettle();
    // Send the edit to the refocused field after Android reconnects its keyboard.
    final editable = find.descendant(
      of: amount,
      matching: find.byType(EditableText),
    );
    tester
        .state<EditableTextState>(editable)
        .updateEditingValue(
          const TextEditingValue(
            text: '400000',
            selection: TextSelection.collapsed(offset: 6),
          ),
        );
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(amount).controller!.text, '400000');
    await tester.tap(save);
    if (save.evaluate().isNotEmpty) await tester.tap(save, warnIfMissed: false);
    await waitFor(
      'Số dư hũ cập nhật sau khi góp',
      () => showsBalance(jarBalance, '400.000 đ'),
    );
    expect(find.text('600.000 đ'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final database = await openDatabase(path);
    final ledger = await database.query('ledger_events', orderBy: 'seq');
    expect(ledger.map((entry) => entry['amount']), [1000000, 400000]);
    expect(ledger.first['note'], 'Tiền tiết kiệm');
    expect(
      ledger.last['sourceAccountId'],
      ledger.first['destinationAccountId'],
    );
    expect(
      ledger.last['destinationAccountId'],
      isNot(ledger.last['sourceAccountId']),
    );
    await database.close();

    await tester.pumpWidget(SavingsApp(databasePath: path));
    await waitFor(
      'Đọc lại số dư ví sau khi mở SQLite',
      () => showsBalance(walletBalance, '600.000 đ'),
    );
    await tester.tap(jarsTab);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Laptop'));
    await waitFor(
      'Đọc lại số dư hũ sau khi mở SQLite',
      () => showsBalance(jarBalance, '400.000 đ'),
    );
  });

  testWidgets('Hai lượt góp đồng thời dùng cùng số dư ví', (_) async {
    final path =
        '${await getDatabasesPath()}/android_foundation_ledger_test.db';
    await deleteDatabase(path);
    final store = await SavingsStore.open(path: path);
    addTearDown(() async {
      await store.close();
      await deleteDatabase(path);
    });

    await store.deposit(1000000);
    await store.createJar('Laptop', 6000000);
    final jar = (await store.readOverview()).jars.single;
    Future<bool> contribute() async {
      try {
        await store.contribute(jar.id, 700000);
        return true;
      } on SavingsException catch (error) {
        expect(error.message, 'Số dư ví không đủ để góp số tiền này.');
        return false;
      }
    }

    final outcomes = await Future.wait([contribute(), contribute()]);
    expect(outcomes, unorderedEquals([true, false]));

    final overview = await store.readOverview();
    expect(overview.walletBalance, 300000);
    expect(overview.jars.single.balance, 700000);
  });

  registerMilestoneTwoTests();
  registerMilestoneThreeTests();
  registerMilestoneFourTests();
  registerMilestoneFiveTests();
  registerRequirementCompletionTests();
}
