import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/main.dart';
import 'package:hu_tiet_kiem/savings_store.dart';
import 'package:sqflite/sqflite.dart';

void registerMilestoneTwoTests() {
  testWidgets('Chi, rút, sửa mục tiêu, hủy và lưu trữ trên giao diện', (
    tester,
  ) async {
    final path = await _testPath('milestone_two_ui');
    final seed = await SavingsStore.open(path: path);
    await _seed(seed);
    await seed.close();

    final wallet = find.byKey(const Key('wallet-balance'));
    final jar = find.byKey(const Key('jar-balance'));
    final amount = find.byKey(const Key('entry-amount'));
    final save = find.byKey(const Key('save-entry'));

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> enter(String value) async {
      await tap(amount);
      final editable = find.descendant(
        of: amount,
        matching: find.byType(EditableText),
      );
      tester
          .state<EditableTextState>(editable)
          .updateEditingValue(
            TextEditingValue(
              text: value,
              selection: TextSelection.collapsed(offset: value.length),
            ),
          );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(SavingsApp(databasePath: path));
    await _wait(tester, 'Số dư ví ban đầu', () => _shows(wallet, '600.000 đ'));
    await tap(find.text('Chi từ ví'));
    await enter('150000');
    await tester.tap(save);
    if (save.evaluate().isNotEmpty) await tester.tap(save, warnIfMissed: false);
    await _wait(tester, 'Chi đúng một lần', () => _shows(wallet, '450.000 đ'));

    await tap(find.widgetWithText(NavigationDestination, 'Hũ tiết kiệm'));
    await tap(find.text('Laptop'));
    await _wait(tester, 'Số dư hũ ban đầu', () => _shows(jar, '400.000 đ'));
    await tap(find.text('Rút về ví'));
    await enter('100000');
    await tester.tap(save);
    await _wait(tester, 'Rút từ hũ về ví', () => _shows(jar, '300.000 đ'));
    expect(find.text('550.000 đ'), findsOneWidget);

    await tap(find.text('Sửa mục tiêu'));
    expect(tester.widget<TextFormField>(amount).controller!.text, '6000000');
    await enter('5000000');
    await tester.tap(save);
    await _visible(tester, '5.000.000 đ');
    expect(_shows(jar, '300.000 đ'), isTrue);

    await tap(find.text('Giao dịch của hũ'));
    await _visible(tester, 'Rút về ví');
    await tap(find.text('Hủy giao dịch').first);
    final reverse = find.text('Xác nhận hủy');
    await tester.enterText(find.byKey(const Key('action-note')), 'Rút nhầm');
    await tester.pumpAndSettle();
    await tester.tap(reverse);
    if (reverse.evaluate().isNotEmpty) {
      await tester.tap(reverse, warnIfMissed: false);
    }
    await _visible(tester, 'Bút toán đảo');
    expect(find.text('Đã hủy'), findsOneWidget);
    expect(find.text('Lý do hủy: Rút nhầm'), findsWidgets);
    await tap(find.byTooltip('Xem giao dịch gốc'));
    expect(find.widgetWithText(AlertDialog, 'Rút về ví'), findsOneWidget);
    await tap(find.text('Đóng'));
    expect(find.text('Rút về ví'), findsOneWidget);
    await tap(find.byType(BackButton));
    await _wait(
      tester,
      'Hủy rút khôi phục số dư hũ',
      () => _shows(jar, '400.000 đ'),
    );
    expect(find.text('450.000 đ'), findsOneWidget);

    await tap(find.text('Lưu trữ hũ'));
    await tap(find.text('Xác nhận lưu trữ'));
    expect(find.text('Hãy chọn lý do lưu trữ.'), findsOneWidget);
    await tap(find.byKey(const Key('archive-reason')));
    await tap(find.text('Lý do khác').last);
    await tap(find.text('Xác nhận lưu trữ'));
    expect(find.text('Vui lòng nhập lý do.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('action-note')),
      'Tạm đổi ưu tiên',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tap(find.text('Xác nhận lưu trữ'));
    await _visible(tester, 'Khôi phục hũ');
    expect(find.text('Tạm đổi ưu tiên'), findsOneWidget);
    expect(_shows(jar, '400.000 đ'), isTrue);
    expect(find.text('Góp từ ví'), findsNothing);
    expect(find.text('Rút về ví'), findsNothing);
    expect(find.text('Sửa mục tiêu'), findsNothing);
    await tap(find.byType(BackButton));
    await _visible(tester, 'Hũ đã lưu trữ');
    await tap(find.text('Laptop'));
    await _visible(tester, 'Khôi phục hũ');
    expect(find.text('Tạm đổi ưu tiên'), findsOneWidget);
    await tap(find.text('Khôi phục hũ'));
    await tester.tap(find.text('Xác nhận khôi phục'));
    await _visible(tester, 'Rút về ví');
    expect(_shows(jar, '400.000 đ'), isTrue);
    expect(find.text('Tạm đổi ưu tiên'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    final database = await openDatabase(path);
    final ledger = await database.query('ledger_events', orderBy: 'seq');
    expect(ledger.last['reversalReason'], 'Rút nhầm');
    final jarState = (await database.query('savings_jars')).single;
    expect(jarState['archiveReason'], isNull);
    expect(jarState['archiveNote'], isNull);
    expect(jarState['archivedAt'], isNull);
    expect(ledger.map((row) => row['type']), [
      'DEPOSIT',
      'CONTRIBUTION',
      'SPEND',
      'WITHDRAWAL',
      'REVERSAL',
    ]);
    final original = ledger[3];
    final inverse = ledger[4];
    expect(inverse['reversalOf'], original['eventId']);
    expect(inverse['sourceAccountId'], original['destinationAccountId']);
    expect(inverse['destinationAccountId'], original['sourceAccountId']);
    expect(inverse['amount'], original['amount']);
    await database.close();
  });

  testWidgets('SQLite chặn vượt số dư, ghi lặp và đảo lại giao dịch', (
    _,
  ) async {
    final path = await _testPath('milestone_two_ledger');
    var store = await SavingsStore.open(path: path);
    addTearDown(() => store.close());
    final jar = await _seed(store);
    await _reject(store.spend(600001), 'Số dư ví không đủ');
    await _reject(store.withdraw(jar, 400001), 'Số dư hũ không đủ');
    await Future.wait([
      store.spend(150000, requestId: 'spend-once'),
      store.spend(150000, requestId: 'spend-once'),
    ]);
    await _reject(
      store.spend(140000, requestId: 'spend-once'),
      'giao dịch khác',
    );
    await Future.wait([
      store.withdraw(jar, 100000, requestId: 'withdraw-once'),
      store.withdraw(jar, 100000, requestId: 'withdraw-once'),
    ]);
    await _balances(store, wallet: 550000, jar: 300000);
    final original = {
      for (final item in await store.readTransactions()) item.kind: item,
    };
    expect(original.length, 4);
    expect((await store.readTransactions()).length, 4);
    await _reject(store.reverse(original[LedgerKind.deposit]!.id), 'không đủ');
    await _reject(
      store.reverse(original[LedgerKind.contribution]!.id),
      'không đủ',
    );

    await store.setJarArchived(jar, archived: true);
    await _reject(store.contribute(jar, 1), 'khôi phục');
    await _reject(store.withdraw(jar, 1), 'khôi phục');
    await _reject(store.updateTarget(jar, 5000000), 'khôi phục');
    await _reject(
      store.reverse(original[LedgerKind.withdrawal]!.id),
      'khôi phục',
    );
    expect(
      (await store.readTransactions(jarId: jar))
          .every((entry) => !entry.canReverse),
      isTrue,
    );
    await _balances(store, wallet: 550000, jar: 300000);
    await store.setJarArchived(jar, archived: false);
    await store.updateTarget(jar, 5000000);
    await _reject(store.updateTarget(jar, 0), 'ngoài giới hạn');

    final withdrawal = original[LedgerKind.withdrawal]!.id;
    final outcomes = await Future.wait([
      for (var attempt = 0; attempt < 2; attempt++)
        store
            .reverse(withdrawal)
            .then(
              (_) => true,
              onError: (Object error) {
                expect(
                  error,
                  isA<SavingsException>().having(
                    (e) => e.message,
                    'message',
                    contains('đã được hủy'),
                  ),
                );
                return false;
              },
            ),
    ]);
    expect(outcomes, unorderedEquals([true, false]));
    await _balances(store, wallet: 450000, jar: 400000);
    final inverse = (await store.readTransactions()).first;
    expect(inverse.reversalOf, withdrawal);
    await _reject(store.reverse(inverse.id), 'Không thể hủy bút toán đảo');
    await store.reverse(original[LedgerKind.contribution]!.id);
    await _balances(store, wallet: 850000, jar: 0);
    await store.reverse(original[LedgerKind.spend]!.id);
    await _balances(store, wallet: 1000000, jar: 0);
    await store.reverse(original[LedgerKind.deposit]!.id);
    await _balances(store, wallet: 0, jar: 0);
    final ledger = await store.readTransactions();
    expect(ledger.length, 8);
    expect(ledger.where((item) => item.reversed).length, 4);
    expect(ledger.where((item) => item.reversalOf != null).length, 4);
    final overview = await store.readOverview();
    expect(overview.jars.single.targetAmount, 5000000);
    expect(overview.jars.single.archived, isFalse);

    // A retry after reopening still refers to the same request, even at a zero balance.
    await store.close();
    store = await SavingsStore.open(path: path);
    await store.spend(150000, requestId: 'spend-once');
    await store.withdraw(jar, 100000, requestId: 'withdraw-once');
    expect((await store.readTransactions()).length, 8);
    await _balances(store, wallet: 0, jar: 0);
  });

  testWidgets('Nâng cấp SQLite phiên bản 1 giữ hũ, số dư và giao dịch gốc', (
    _,
  ) async {
    final path = await _testPath('milestone_two_upgrade');
    final old = await openDatabase(
      path,
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
        CREATE TABLE accounts (
          id INTEGER PRIMARY KEY, name TEXT NOT NULL,
          type TEXT NOT NULL CHECK (type IN ('WALLET', 'JAR'))
        )
      ''');
        await db.execute('''
        CREATE TABLE savings_jars (
          accountId INTEGER PRIMARY KEY REFERENCES accounts(id),
          targetAmount INTEGER NOT NULL CHECK (targetAmount > 0)
        )
      ''');
        await db.execute('''
        CREATE TABLE ledger_events (
          seq INTEGER PRIMARY KEY,
          eventId TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
          sourceAccountId INTEGER REFERENCES accounts(id),
          destinationAccountId INTEGER REFERENCES accounts(id),
          amount INTEGER NOT NULL CHECK (amount > 0), type TEXT NOT NULL, createdAt INTEGER NOT NULL,
          CHECK (sourceAccountId IS NOT NULL OR destinationAccountId IS NOT NULL),
          CHECK (sourceAccountId IS NULL OR destinationAccountId IS NULL OR sourceAccountId <> destinationAccountId)
        )
      ''');
        await db.execute(
          "INSERT INTO accounts VALUES (1, 'Ví mô phỏng', 'WALLET'), (2, 'Laptop cũ', 'JAR')",
        );
        await db.execute('INSERT INTO savings_jars VALUES (2, 6000000)');
        await db.execute('''
        INSERT INTO ledger_events(eventId, sourceAccountId, destinationAccountId, amount, type, createdAt)
        VALUES ('old-deposit', NULL, 1, 1000000, 'DEPOSIT', 1),
               ('old-contribution', 1, 2, 400000, 'CONTRIBUTION', 2)
      ''');
      },
    );
    await old.close();

    final store = await SavingsStore.open(path: path);
    addTearDown(store.close);
    final overview = await store.readOverview();
    expect(overview.jars.single.name, 'Laptop cũ');
    expect(overview.jars.single.targetAmount, 6000000);
    expect(overview.jars.single.archived, isFalse);
    await _balances(store, wallet: 600000, jar: 400000);
    expect((await store.readTransactions()).map((entry) => entry.id), [
      'old-contribution',
      'old-deposit',
    ]);
    await store.reverse('old-contribution');
    await _balances(store, wallet: 1000000, jar: 0);
    final database = await openDatabase(path);
    expect(await database.getVersion(), 7);
    expect(await database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}

Future<String> _testPath(String name) async {
  final path = '${await getDatabasesPath()}/$name.db';
  await deleteDatabase(path);
  addTearDown(() => deleteDatabase(path));
  return path;
}

Future<int> _seed(SavingsStore store) async {
  await store.deposit(1000000);
  await store.createJar('Laptop', 6000000);
  final jar = (await store.readOverview()).jars.single.id;
  await store.contribute(jar, 400000);
  return jar;
}

Future<void> _reject(Future<void> action, String fragment) => expectLater(
  action,
  throwsA(
    isA<SavingsException>().having(
      (error) => error.message,
      'message',
      contains(fragment),
    ),
  ),
);

Future<void> _balances(
  SavingsStore store, {
  required int wallet,
  required int jar,
}) async {
  final overview = await store.readOverview();
  expect(overview.walletBalance, wallet);
  expect(overview.jars.single.balance, jar);
}

bool _shows(Finder finder, String value) =>
    finder.evaluate().any((element) => (element.widget as Text).data == value);

Future<void> _visible(WidgetTester tester, String label) =>
    _wait(tester, label, () => find.text(label).evaluate().isNotEmpty);

Future<void> _wait(
  WidgetTester tester,
  String name,
  bool Function() ready,
) async {
  final limit = DateTime.now().add(const Duration(minutes: 2));
  while (!ready() && DateTime.now().isBefore(limit)) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  expect(ready(), isTrue, reason: name);
  await tester.pumpAndSettle();
}
