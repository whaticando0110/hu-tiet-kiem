part of 'savings_store.dart';

typedef BudgetCategory = ({String id, String name});
typedef BudgetLine = ({String? id, String name, int? limit, int spent});
typedef SplitLine = ({int jarId, int amount, int percent});
typedef Roundup = ({int jarId, int unit});
typedef PeriodicRule = ({
  int jarId,
  int amount,
  bool monthly,
  int day,
  DateTime starts,
  bool automatic,
});
typedef PeriodicDue = ({
  PeriodicRule rule,
  SavingsJar jar,
  String requestId,
  int amount,
  bool recorded,
});

String bookMonth(DateTime date) => date.toIso8601String().substring(0, 7);
String _bookDay(DateTime date) => date.toIso8601String().substring(0, 10);

Future<Object?> _feature(DatabaseExecutor db, String name) async {
  final rows = await db.query(
    'book_features',
    where: 'name = ?',
    whereArgs: [name],
  );
  return rows.isEmpty ? null : jsonDecode(rows.single['value'] as String);
}

Future<void> _setFeature(DatabaseExecutor db, String key, Object value) async {
  await db.insert('book_features', {
    'name': key,
    'value': jsonEncode(value),
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<void> _deleteFeature(DatabaseExecutor db, String key) async {
  await db.delete('book_features', where: 'name = ?', whereArgs: [key]);
}

Future<List<BudgetCategory>> _categories(DatabaseExecutor db) async {
  final rows = await db.query(
    'book_features',
    where: "name GLOB 'category.*'",
    orderBy: 'name',
  );
  return [
    for (final row in rows)
      (
        id: (row['name'] as String).substring(9),
        name: jsonDecode(row['value'] as String) as String,
      ),
  ]..sort((a, b) => a.name.compareTo(b.name));
}

List<SplitLine> _splitLines(Object? value) => [
  for (final row in (value as List? ?? []))
    (
      jarId: row['jarId'] as int,
      amount: row['amount'] as int,
      percent: row['percent'] as int,
    ),
];

Map<int, int> splitAllocation(int amount, List<SplitLine> rules) => {
  for (final rule in rules)
    rule.jarId: rule.amount > 0 ? rule.amount : amount * rule.percent ~/ 100,
};

int roundedContribution(int spent, int unit) => (unit - spent % unit) % unit;

extension BudgetAndRulesStore on SavingsStore {
  Future<List<BudgetCategory>> readBudgetCategories() => _categories(_database);

  Future<String> saveBudgetCategory(
    String name, {
    String? id,
    ({DateTime month, int? limit})? budget,
  }) async {
    final value = name.trim();
    if (value.isEmpty || value.runes.length > 64) {
      throw const SavingsException('Tên danh mục phải có từ 1 đến 64 ký tự.');
    }
    final key = id ?? newLedgerRequestId();
    if (budget?.limit case final limit?) SavingsStore._validateAmount(limit);
    await _database.transaction((tx) async {
      final categories = await _categories(tx);
      if (id != null && !categories.any((category) => category.id == id)) {
        throw const SavingsException('Không tìm thấy danh mục.');
      }
      if (categories.any(
        (c) => c.id != key && c.name.toLowerCase() == value.toLowerCase(),
      )) {
        throw const SavingsException('Danh mục này đã có.');
      }
      await _setFeature(tx, 'category.$key', value);
      if (budget != null) {
        await _writeBudgetLimit(tx, key, budget.month, budget.limit);
      }
    });
    onBookChanged?.call();
    return key;
  }

  Future<void> removeBudgetCategory(String category) async {
    await _database.transaction((tx) async {
      final used = await tx.query(
        'book_features',
        columns: ['name'],
        where: "name GLOB 'expense.*' AND value = ?",
        whereArgs: [jsonEncode(category)],
        limit: 1,
      );
      if (used.isNotEmpty) {
        throw const SavingsException(
          'Danh mục đã có giao dịch. Bạn có thể đổi tên hoặc bỏ hạn mức.',
        );
      }
      await tx.delete(
        'book_features',
        where: "name GLOB 'limit.*' AND substr(name, 15) = ?",
        whereArgs: [category],
      );
      await _deleteFeature(tx, 'category.$category');
    });
    onBookChanged?.call();
  }

  Future<void> saveBudgetLimit(
    String category,
    DateTime month,
    int? amount,
  ) async {
    if (amount != null) SavingsStore._validateAmount(amount);
    await _database.transaction((tx) async {
      if (await _feature(tx, 'category.$category') == null) {
        throw const SavingsException('Không tìm thấy danh mục.');
      }
      await _writeBudgetLimit(tx, category, month, amount);
    });
    onBookChanged?.call();
  }

  Future<void> _writeBudgetLimit(
    Transaction tx,
    String category,
    DateTime month,
    int? amount,
  ) {
    final key = 'limit.${bookMonth(month)}.$category';
    return amount == null
        ? _deleteFeature(tx, key)
        : _setFeature(tx, key, amount);
  }

  Future<List<BudgetLine>> readBudgetMonth(DateTime month) =>
      _database.transaction((tx) async {
        final categories = await _categories(tx);
        final start = DateTime(month.year, month.month);
        final end = DateTime(month.year, month.month + 1);
        final totals = await tx.rawQuery(
          '''
      SELECT tagged.value AS category, sum(
        CASE WHEN e.type = 'REVERSAL' THEN -e.amount ELSE e.amount END) AS spent
      FROM ledger_events e
      LEFT JOIN ledger_events original ON original.eventId = e.reversalOf
      LEFT JOIN book_features tagged ON tagged.name = 'expense.' || coalesce(original.eventId, e.eventId)
      WHERE (e.type = 'SPEND' OR original.type = 'SPEND') AND e.createdAt >= ? AND e.createdAt < ?
      GROUP BY tagged.value
    ''',
          [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
        );
        final values = <String?, int>{
          for (final row in totals)
            (row['category'] == null
                    ? null
                    : jsonDecode(row['category'] as String) as String):
                row['spent'] as int,
        };
        final key = bookMonth(month);
        return [
          for (final c in categories)
            (
              id: c.id,
              name: c.name,
              limit: await _feature(tx, 'limit.$key.${c.id}') as int?,
              spent: values[c.id] ?? 0,
            ),
          (
            id: null,
            name: 'Chưa phân loại',
            limit: null,
            spent: values[null] ?? 0,
          ),
        ];
      });

  Future<List<SplitLine>> readSplitRules() async =>
      _splitLines(await _feature(_database, 'split'));

  Future<void> saveSplitRules(List<SplitLine> rules) async {
    if (rules.length > 20 ||
        rules.map((r) => r.jarId).toSet().length != rules.length ||
        rules.fold<int>(0, (total, r) => total + r.percent) > 100 ||
        rules.any(
          (r) =>
              !((r.amount == 0 && r.percent > 0 && r.percent <= 100) ||
                  (r.percent == 0 &&
                      r.amount > 0 &&
                      r.amount <= maxEntryAmount)),
        )) {
      throw const SavingsException(
        'Mỗi hũ dùng một quy tắc. Tổng tỷ lệ tối đa 100%.',
      );
    }
    await _database.transaction((tx) async {
      for (final rule in rules) {
        await _requireActiveJar(tx, rule.jarId);
      }
      await _setFeature(tx, 'split', [
        for (final r in rules)
          {'jarId': r.jarId, 'amount': r.amount, 'percent': r.percent},
      ]);
    });
    onBookChanged?.call();
  }

  Future<void> depositAndSplit(
    int amount,
    List<SplitLine> rules, {
    required String requestId,
    String? note,
  }) async {
    SavingsStore._validateAmount(amount);
    final allocation = splitAllocation(amount, rules);
    if (allocation.values.fold(0, (a, b) => a + b) > amount) {
      throw const SavingsException('Số tiền phân bổ vượt khoản nạp.');
    }
    await _database.transaction((tx) async {
      if (await _existingDeposit(tx, requestId, amount)) return;
      if (jsonEncode(await _feature(tx, 'split')) !=
          jsonEncode([
            for (final r in rules)
              {'jarId': r.jarId, 'amount': r.amount, 'percent': r.percent},
          ])) {
        throw const SavingsException(
          'Quy tắc đã thay đổi. Hãy mở lại để xem trước.',
        );
      }
      await _post(
        tx,
        LedgerKind.deposit,
        null,
        1,
        amount,
        requestId: requestId,
        note: SavingsStore._normalizeNote(note),
      );
      for (final part in allocation.entries) {
        if (part.value == 0) continue;
        final id = part.key;
        await _post(
          tx,
          LedgerKind.contribution,
          1,
          id,
          part.value,
          requestId: '$requestId-split-$id',
          note: 'Phân bổ từ khoản nạp',
        );
      }
    });
    onBookChanged?.call();
    for (final id in allocation.keys) {
      await _onReminderChanged?.call(id);
    }
  }

  Future<bool> _existingDeposit(Transaction tx, String key, int amount) async {
    final rows = await tx.query(
      'ledger_events',
      where: 'requestId = ?',
      whereArgs: [key],
    );
    if (rows.isEmpty) return false;
    if (rows.single['type'] != LedgerKind.deposit.code ||
        rows.single['amount'] != amount) {
      throw const SavingsException('Yêu cầu này đã dùng cho giao dịch khác.');
    }
    return true;
  }

  Future<Roundup?> readRoundup() async {
    final row = await _feature(_database, 'roundup') as Map<String, dynamic>?;
    return row == null
        ? null
        : (jarId: row['jarId'] as int, unit: row['unit'] as int);
  }

  Future<void> saveRoundup(Roundup? rule) async {
    await _database.transaction((tx) async {
      if (rule == null) {
        await _deleteFeature(tx, 'roundup');
      } else {
        if (![1000, 5000, 10000, 50000].contains(rule.unit)) {
          throw const SavingsException('Mức làm tròn không hợp lệ.');
        }
        await _requireActiveJar(tx, rule.jarId);
        await _setFeature(tx, 'roundup', {
          'jarId': rule.jarId,
          'unit': rule.unit,
        });
      }
    });
    onBookChanged?.call();
  }

  Future<void> spendWithFeatures(
    int amount,
    String requestId,
    String note, {
    String? categoryId,
    Roundup? rounding,
  }) async {
    SavingsStore._validateAmount(amount);
    final description = SavingsStore._normalizeNote(note);
    await _database.transaction((tx) async {
      final previous = await tx.query(
        'ledger_events',
        where: 'requestId = ?',
        whereArgs: [requestId],
      );
      if (previous.isNotEmpty) {
        if (previous.single['type'] != LedgerKind.spend.code ||
            previous.single['amount'] != amount) {
          throw const SavingsException(
            'Yêu cầu này đã dùng cho giao dịch khác.',
          );
        }
        return;
      }
      if (categoryId != null &&
          await _feature(tx, 'category.$categoryId') == null) {
        throw const SavingsException('Danh mục này không còn khả dụng.');
      }
      if (rounding != null &&
          jsonEncode(await _feature(tx, 'roundup')) !=
              jsonEncode({'jarId': rounding.jarId, 'unit': rounding.unit})) {
        throw const SavingsException(
          'Quy tắc đã thay đổi. Hãy mở lại để xem trước.',
        );
      }
      await _post(
        tx,
        LedgerKind.spend,
        1,
        null,
        amount,
        requestId: requestId,
        note: description,
      );
      if (categoryId != null) {
        final saved =
            (await tx.query(
                  'ledger_events',
                  columns: ['eventId'],
                  where: 'requestId = ?',
                  whereArgs: [requestId],
                )).single['eventId']
                as String;
        await _setFeature(tx, 'expense.$saved', categoryId);
      }
      if (rounding != null) {
        final extra = roundedContribution(amount, rounding.unit);
        if (extra > 0) {
          await _post(
            tx,
            LedgerKind.contribution,
            1,
            rounding.jarId,
            extra,
            requestId: '$requestId-roundup',
            note: 'Góp từ tiền làm tròn',
          );
        }
      }
    });
    onBookChanged?.call();
    if (rounding != null) await _onReminderChanged?.call(rounding.jarId);
  }

  Future<List<PeriodicRule>> readPeriodicRules() async {
    final rows = await _database.query(
      'book_features',
      where: "name GLOB 'periodic.*'",
      orderBy: 'name',
    );
    return [
      for (final row in rows)
        _decodePeriodic(
          int.parse((row['name'] as String).substring(9)),
          jsonDecode(row['value'] as String) as Map<String, dynamic>,
        ),
    ];
  }

  PeriodicRule _decodePeriodic(int id, Map<String, dynamic> row) => (
    jarId: id,
    amount: row['amount'] as int,
    monthly: row['cadence'] == 'month',
    day: row['day'] as int,
    starts: civilDay(DateTime.parse(row['starts'] as String)),
    automatic: row['automatic'] as bool,
  );

  Future<void> savePeriodicRule(PeriodicRule rule, {int? replacing}) async {
    SavingsStore._validateAmount(rule.amount);
    if (rule.day < 1 || rule.day > (rule.monthly ? 31 : 7)) {
      throw const SavingsException('Ngày của lịch góp không hợp lệ.');
    }
    await _database.transaction((tx) async {
      await _requireActiveJar(tx, rule.jarId);
      final id = rule.jarId;
      if (replacing != null && replacing != id) {
        if (await _feature(tx, 'periodic.$id') != null) {
          throw const SavingsException('Hũ này đã có lịch góp.');
        }
        await _deleteFeature(tx, 'periodic.$replacing');
      }
      await _setFeature(tx, 'periodic.$id', {
        'amount': rule.amount,
        'cadence': rule.monthly ? 'month' : 'week',
        'day': rule.day,
        'starts': _bookDay(rule.starts),
        'automatic': rule.automatic,
      });
    });
    onBookChanged?.call();
  }

  Future<void> removePeriodicRule(int id) async {
    await _deleteFeature(_database, 'periodic.$id');
    onBookChanged?.call();
  }

  Future<List<PeriodicDue>> readDues() async {
    final overview = await readOverview();
    final jars = {for (final jar in overview.jars) jar.id: jar};
    final day = today;
    final dues = <PeriodicDue>[];
    for (final rule in await readPeriodicRules()) {
      final jar = jars[rule.jarId];
      if (jar == null || jar.archived || !_scheduled(rule, day)) continue;
      final id = jar.id;
      final stamp = _bookDay(day);
      final key = 'periodic-$id-$stamp';
      final existing = await _database.query(
        'ledger_events',
        columns: ['amount'],
        where: 'requestId = ?',
        whereArgs: [key],
      );
      final amount = existing.isEmpty
          ? min(rule.amount, jar.targetAmount - jar.balance)
          : existing.single['amount'] as int;
      if (amount <= 0) continue;
      dues.add((
        rule: rule,
        jar: jar,
        requestId: key,
        amount: amount,
        recorded: existing.isNotEmpty,
      ));
    }
    return dues;
  }

  bool _scheduled(PeriodicRule rule, DateTime day) =>
      !day.isBefore(rule.starts) &&
      (rule.monthly
          ? day.day ==
                min(rule.day, DateTime.utc(day.year, day.month + 1, 0).day)
          : day.weekday == rule.day);

  Future<void> postPeriodic(PeriodicDue due) async {
    final id = due.rule.jarId;
    await _database.transaction((tx) async {
      final day = today;
      final stamp = _bookDay(day);
      if (due.requestId != 'periodic-$id-$stamp') {
        throw const SavingsException('Kỳ góp đã đổi. Hãy tải lại danh sách.');
      }
      final existing = await tx.query(
        'ledger_events',
        columns: ['seq'],
        where: 'requestId = ?',
        whereArgs: [due.requestId],
      );
      if (existing.isNotEmpty) return;
      final saved = await _feature(tx, 'periodic.$id') as Map<String, dynamic>?;
      if (saved == null ||
          _decodePeriodic(id, saved) != due.rule ||
          !_scheduled(due.rule, day)) {
        throw const SavingsException('Lịch góp đã đổi. Hãy tải lại danh sách.');
      }
      final state = await _readPlanSnapshot(tx, id);
      final amount = min(due.rule.amount, state.target - state.balance);
      if (state.archived || amount < 1 || amount != due.amount) {
        throw const SavingsException(
          'Tiến độ hũ đã đổi. Hãy tải lại danh sách.',
        );
      }
      await _post(
        tx,
        LedgerKind.contribution,
        1,
        id,
        amount,
        requestId: due.requestId,
        note: 'Góp theo kỳ định sẵn',
      );
    });
    onBookChanged?.call();
    await _onReminderChanged?.call(id);
  }

  Future<int> readMonthSaved(DateTime month) async {
    final start = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1);
    final rows = await _database.rawQuery(
      '''
      SELECT coalesce(sum(
        CASE WHEN e.sourceAccountId = 1 AND d.type = 'JAR' THEN e.amount
             WHEN e.destinationAccountId = 1 AND s.type = 'JAR' THEN -e.amount ELSE 0 END), 0) AS changes
      FROM ledger_events e
      LEFT JOIN accounts s ON s.id = e.sourceAccountId
      LEFT JOIN accounts d ON d.id = e.destinationAccountId
      WHERE e.createdAt >= ? AND e.createdAt < ?
    ''',
      [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
    );
    return rows.single['changes'] as int;
  }
}
