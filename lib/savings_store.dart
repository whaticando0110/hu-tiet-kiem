import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'savings_plan.dart';

part 'financial_sync_sqlite.dart';
part 'budget_and_rules_store.dart';

const maxEntryAmount = 999999999999;
final _requestRandom = Random.secure();

String newLedgerRequestId() => base64Url.encode(
  List<int>.generate(16, (_) => _requestRandom.nextInt(256)),
);

enum ArchiveReason {
  completed('COMPLETED', 'Đã hoàn tất mục tiêu'),
  stopped('STOPPED', 'Không tiếp tục'),
  other('OTHER', 'Lý do khác');

  const ArchiveReason(this.code, this.label);
  final String code;
  final String label;
}

enum JarIcon {
  savings('Hũ tiết kiệm'),
  laptop('Laptop'),
  travel('Du lịch'),
  home('Nhà ở'),
  gift('Quà tặng');

  const JarIcon(this.label);
  final String label;
}

enum JarColor {
  green('Xanh lá'),
  blue('Xanh dương'),
  purple('Tím'),
  orange('Cam');

  const JarColor(this.label);
  final String label;
}

class SavingsJar {
  const SavingsJar({
    required this.id,
    required this.name,
    required this.targetAmount,
    required this.balance,
    required this.archived,
    this.plan,
    this.icon = JarIcon.savings,
    this.color = JarColor.green,
    this.archiveReason,
    this.archiveNote,
    this.archivedAt,
  });

  final int id;
  final String name;
  final int targetAmount;
  final int balance;
  final bool archived;
  final SavingsPlan? plan;
  final JarIcon icon;
  final JarColor color;
  final ArchiveReason? archiveReason;
  final String? archiveNote;
  final DateTime? archivedAt;
}

class SavingsOverview {
  const SavingsOverview({required this.walletBalance, required this.jars});

  final int walletBalance;
  final List<SavingsJar> jars;

  int? balanceForAccount(int? id) => id == SavingsStore._walletId
      ? walletBalance
      : jars.where((jar) => jar.id == id).firstOrNull?.balance;
}

enum LedgerKind {
  deposit('DEPOSIT', 'Nạp ví'),
  spend('SPEND', 'Chi từ ví'),
  contribution('CONTRIBUTION', 'Góp từ ví'),
  withdrawal('WITHDRAWAL', 'Rút về ví'),
  reversal('REVERSAL', 'Bút toán đảo');

  const LedgerKind(this.code, this.label);

  final String code;
  final String label;
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.kind,
    required this.amount,
    required this.source,
    required this.destination,
    required this.createdAt,
    required this.reversalOf,
    required this.reversed,
    required this.hasArchivedJar,
    this.reversalReason,
    this.note,
    this.sourceAccountId,
    this.destinationAccountId,
    this.groupTransfer = false,
  });

  final String id;
  final LedgerKind kind;
  final int amount;
  final String source;
  final String destination;
  final DateTime createdAt;
  final String? reversalOf;
  final bool reversed;
  final bool hasArchivedJar;
  final String? reversalReason;
  final String? note;
  final int? sourceAccountId;
  final int? destinationAccountId;
  final bool groupTransfer;

  bool get canReverse =>
      reversalOf == null && !reversed && !hasArchivedJar && !groupTransfer;
}

typedef WalletPeriodTotals = ({int deposits, int spending});

class SavingsException implements Exception {
  const SavingsException(this.message);

  final String message;
}

class SavingsStore {
  SavingsStore._(this._database, this._now, this._onReminderChanged);

  static const _walletId = 1;
  final Database _database;
  final DateTime Function() _now;
  final Future<void> Function(int)? _onReminderChanged;
  void Function()? onBookChanged;

  DateTime get today => civilDay(_now());

  static Future<SavingsStore> open({
    String? path,
    DateTime Function()? now,
    Future<void> Function(int)? onReminderChanged,
  }) async {
    final database = await openDatabase(
      path ?? 'hu_tiet_kiem.db',
      version: 7,
      onConfigure: (database) => database.execute('PRAGMA foreign_keys = ON'),
      onCreate: (database, version) async {
        await _createV1(database);
        await _upgrade(database, 1, version);
      },
      onUpgrade: _upgrade,
    );
    return SavingsStore._(database, now ?? DateTime.now, onReminderChanged);
  }

  static Future<void> _createV1(Database database) async {
    await database.execute('''
      CREATE TABLE accounts (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('WALLET', 'JAR'))
      )
    ''');
    await database.execute('''
      CREATE UNIQUE INDEX one_wallet ON accounts(type) WHERE type = 'WALLET'
    ''');
    await database.execute('''
      CREATE TABLE savings_jars (
        accountId INTEGER PRIMARY KEY REFERENCES accounts(id),
        targetAmount INTEGER NOT NULL CHECK (targetAmount > 0)
      )
    ''');
    await database.execute('''
      CREATE TABLE ledger_events (
        seq INTEGER PRIMARY KEY,
        eventId TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
        sourceAccountId INTEGER REFERENCES accounts(id),
        destinationAccountId INTEGER REFERENCES accounts(id),
        amount INTEGER NOT NULL CHECK (amount > 0),
        type TEXT NOT NULL,
        createdAt INTEGER NOT NULL,
        CHECK (sourceAccountId IS NOT NULL OR destinationAccountId IS NOT NULL),
        CHECK (sourceAccountId IS NULL OR destinationAccountId IS NULL
          OR sourceAccountId <> destinationAccountId)
      )
    ''');
    await database.execute('''
      CREATE INDEX ledger_source ON ledger_events(sourceAccountId)
    ''');
    await database.execute('''
      CREATE INDEX ledger_destination ON ledger_events(destinationAccountId)
    ''');
    await database.insert('accounts', {
      'id': _walletId,
      'name': 'Ví mô phỏng',
      'type': 'WALLET',
    });
  }

  static Future<void> _upgrade(Database database, int from, int to) async {
    if (from < 2 && to >= 2) {
      await database.execute('''
        ALTER TABLE savings_jars ADD COLUMN archived INTEGER NOT NULL DEFAULT 0
          CHECK (archived IN (0, 1))
      ''');
      await database.execute('''
        ALTER TABLE ledger_events ADD COLUMN reversalOf TEXT REFERENCES ledger_events(eventId)
      ''');
      await database.execute(
        'ALTER TABLE ledger_events ADD COLUMN requestId TEXT',
      );
      await database.execute('''
        CREATE UNIQUE INDEX ledger_one_reversal ON ledger_events(reversalOf)
          WHERE reversalOf IS NOT NULL
      ''');
      await database.execute('''
        CREATE UNIQUE INDEX ledger_one_request ON ledger_events(requestId)
          WHERE requestId IS NOT NULL
      ''');
    }
    if (from < 3 && to >= 3) {
      await database.execute('''
        CREATE TABLE savings_plans (
          jarId INTEGER PRIMARY KEY REFERENCES savings_jars(accountId),
          deadline INTEGER NOT NULL,
          weekday INTEGER CHECK (weekday BETWEEN 1 AND 7),
          amount INTEGER NOT NULL CHECK (amount > 0)
        )
      ''');
    }
    if (from < 4 && to >= 4) {
      await database.execute('''
        CREATE TABLE reminders (
          jarId INTEGER PRIMARY KEY REFERENCES savings_plans(jarId),
          enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
          minuteOfDay INTEGER NOT NULL CHECK (minuteOfDay BETWEEN 0 AND 1439)
        )
      ''');
    }
    if (from < 5 && to >= 5) {
      await database.execute('''
        CREATE TABLE app_settings (
          name TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
    }
    if (from < 6 && to >= 6) {
      await database.execute(
        "ALTER TABLE savings_jars ADD COLUMN icon TEXT NOT NULL DEFAULT 'savings'",
      );
      await database.execute(
        "ALTER TABLE savings_jars ADD COLUMN color TEXT NOT NULL DEFAULT 'green'",
      );
      for (final column in [
        'archiveReason TEXT',
        'archiveNote TEXT',
        'archivedAt INTEGER',
        'createRequestId TEXT',
      ]) {
        await database.execute('ALTER TABLE savings_jars ADD COLUMN $column');
      }
      await database.execute('''
        CREATE UNIQUE INDEX jar_one_request ON savings_jars(createRequestId)
          WHERE createRequestId IS NOT NULL
      ''');
      await database.execute(
        'ALTER TABLE ledger_events ADD COLUMN reversalReason TEXT',
      );
      await database.execute('ALTER TABLE ledger_events ADD COLUMN note TEXT');
      await database.execute(
        'CREATE INDEX ledger_created ON ledger_events(createdAt)',
      );
    }
    if (from < 7 && to >= 7) {
      await database.execute('''
        CREATE TABLE book_features (
          name TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
    }
  }

  Future<String?> readAdviceEndpoint() async {
    final entries = await _database.query(
      'app_settings',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: ['plan_advice_url'],
    );
    return entries.isEmpty ? null : entries.single['value'] as String;
  }

  Future<void> saveAdviceEndpoint(String endpoint) async {
    await _database.insert('app_settings', {
      'name': 'plan_advice_url',
      'value': endpoint,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<SavingsOverview> readOverview() async {
    final rows = await _database.rawQuery('''
      WITH movements AS (
        SELECT destinationAccountId AS accountId, amount AS change
          FROM ledger_events WHERE destinationAccountId IS NOT NULL
        UNION ALL
        SELECT sourceAccountId AS accountId, -amount AS change
          FROM ledger_events WHERE sourceAccountId IS NOT NULL
      ), balances AS (
        SELECT accountId, sum(change) AS balance FROM movements GROUP BY accountId
      )
      SELECT accounts.id, accounts.name, accounts.type, savings_jars.targetAmount,
             savings_jars.archived, savings_jars.icon, savings_jars.color,
             savings_jars.archiveReason,
             savings_jars.archiveNote, savings_jars.archivedAt,
             coalesce(balances.balance, 0) AS balance,
             savings_plans.deadline, savings_plans.weekday, savings_plans.amount
        FROM accounts
        LEFT JOIN savings_jars ON savings_jars.accountId = accounts.id
        LEFT JOIN savings_plans ON savings_plans.jarId = savings_jars.accountId
        LEFT JOIN balances ON balances.accountId = accounts.id
        ORDER BY accounts.id DESC
    ''');
    return SavingsOverview(
      walletBalance:
          rows.singleWhere((row) => row['id'] == _walletId)['balance'] as int,
      jars: [
        for (final row in rows)
          if (row['type'] == 'JAR')
            SavingsJar(
              id: row['id'] as int,
              name: row['name'] as String,
              targetAmount: row['targetAmount'] as int,
              balance: row['balance'] as int,
              archived: row['archived'] == 1,
              plan: _readPlan(row),
              icon: JarIcon.values.firstWhere(
                (icon) => icon.name == row['icon'],
                orElse: () => JarIcon.savings,
              ),
              color: JarColor.values.firstWhere(
                (color) => color.name == row['color'],
                orElse: () => JarColor.green,
              ),
              archiveReason: ArchiveReason.values
                  .where((reason) => reason.code == row['archiveReason'])
                  .firstOrNull,
              archiveNote: row['archiveNote'] as String?,
              archivedAt: switch (row['archivedAt']) {
                int timestamp => DateTime.fromMillisecondsSinceEpoch(timestamp),
                _ => null,
              },
            ),
      ],
    );
  }

  Future<WalletPeriodTotals> readWalletPeriod({
    required DateTime from,
    required DateTime through,
  }) async {
    final row = (await _database.rawQuery(
      '''
      SELECT coalesce(sum(CASE
          WHEN entry.type = 'DEPOSIT' AND entry.sourceAccountId IS NULL
            AND entry.destinationAccountId = ? THEN entry.amount
          WHEN entry.type = 'REVERSAL' AND original.type = 'DEPOSIT'
            AND entry.sourceAccountId = ? AND entry.destinationAccountId IS NULL THEN -entry.amount
          ELSE 0 END), 0) AS deposits,
        coalesce(sum(CASE
          WHEN entry.type = 'SPEND' AND entry.sourceAccountId = ?
            AND entry.destinationAccountId IS NULL THEN entry.amount
          WHEN entry.type = 'REVERSAL' AND original.type = 'SPEND'
            AND entry.sourceAccountId IS NULL AND entry.destinationAccountId = ? THEN -entry.amount
          ELSE 0 END), 0) AS spending
        FROM ledger_events entry
        LEFT JOIN ledger_events original ON original.eventId = entry.reversalOf
       WHERE entry.createdAt >= ? AND entry.createdAt < ?
      ''',
      [
        _walletId,
        _walletId,
        _walletId,
        _walletId,
        _localDay(from),
        _localDay(through, 1),
      ],
    )).single;
    return (deposits: row['deposits'] as int, spending: row['spending'] as int);
  }

  static int _localDay(DateTime date, [int offset = 0]) =>
      DateTime(date.year, date.month, date.day + offset).millisecondsSinceEpoch;

  Future<PlanSnapshot> readPlanSnapshot(int jarId) => _database.transaction(
    (transaction) => _readPlanSnapshot(transaction, jarId),
  );

  Future<PlanSnapshot> _readPlanSnapshot(
    Transaction transaction,
    int jarId,
  ) async {
    final rows = await transaction.rawQuery(
      '''
      SELECT savings_jars.targetAmount, savings_jars.archived,
             savings_plans.deadline, savings_plans.weekday, savings_plans.amount,
             reminders.enabled, reminders.minuteOfDay
        FROM savings_jars LEFT JOIN savings_plans ON savings_plans.jarId = savings_jars.accountId
        LEFT JOIN reminders ON reminders.jarId = savings_plans.jarId
       WHERE savings_jars.accountId = ?
    ''',
      [jarId],
    );
    if (rows.isEmpty) {
      throw const SavingsException('Hũ tiết kiệm không còn khả dụng.');
    }
    final row = rows.single;
    final balance = await _balance(transaction, jarId);
    return PlanSnapshot(
      jarId: jarId,
      target: row['targetAmount'] as int,
      balance: balance,
      archived: row['archived'] == 1,
      plan: _readPlan(row),
      reminder: row['minuteOfDay'] == null
          ? null
          : ReminderSettings(
              enabled: row['enabled'] == 1,
              minuteOfDay: row['minuteOfDay'] as int,
            ),
      today: today,
    );
  }

  static SavingsPlan? _readPlan(Map<String, Object?> row) {
    final deadline = row['deadline'] as int?;
    if (deadline == null) return null;
    return SavingsPlan(
      deadline: DateTime.fromMillisecondsSinceEpoch(deadline, isUtc: true),
      amount: row['amount'] as int,
      weekday: row['weekday'] as int?,
    );
  }

  Future<void> savePlan({
    required PlanSnapshot expected,
    required SavingsPlan proposal,
  }) async {
    _validateAmount(proposal.amount);
    final weekday = proposal.weekday;
    if (weekday != null &&
        (weekday < DateTime.monday || weekday > DateTime.sunday)) {
      throw const SavingsException('Ngày góp trong tuần không hợp lệ.');
    }
    await _database.transaction((transaction) async {
      final current = await _readPlanSnapshot(transaction, expected.jarId);
      if (!current.matches(expected)) throw PlanChanged(current);
      if (current.archived) {
        throw const SavingsException(
          'Hãy khôi phục hũ để thay đổi kế hoạch góp.',
        );
      }
      if (proposal.deadline.isBefore(current.today) ||
          proposal.deadline.isAfter(lastPlanDay)) {
        throw const SavingsException('Hãy chọn ngày hạn từ hôm nay trở đi.');
      }
      final values = {
        'jarId': current.jarId,
        'deadline': proposal.deadline.millisecondsSinceEpoch,
        'weekday': weekday,
        'amount': proposal.amount,
      };
      final count = await transaction.update(
        'savings_plans',
        values,
        where: 'jarId = ?',
        whereArgs: [current.jarId],
      );
      if (count == 0) await transaction.insert('savings_plans', values);
    });
    onBookChanged?.call();
    await _onReminderChanged?.call(expected.jarId);
  }

  Future<void> saveReminder(int jarId, ReminderSettings settings) async {
    if (settings.minuteOfDay < 0 || settings.minuteOfDay >= 1440) {
      throw const SavingsException('Giờ nhắc không hợp lệ.');
    }
    await _database.transaction((transaction) async {
      await _requireActiveJar(transaction, jarId);
      final plan = await transaction.query(
        'savings_plans',
        columns: ['jarId'],
        where: 'jarId = ?',
        whereArgs: [jarId],
      );
      if (plan.isEmpty) {
        throw const SavingsException(
          'Hãy tạo kế hoạch góp trước khi bật nhắc.',
        );
      }
      final values = {
        'jarId': jarId,
        'enabled': settings.enabled ? 1 : 0,
        'minuteOfDay': settings.minuteOfDay,
      };
      final count = await transaction.update(
        'reminders',
        values,
        where: 'jarId = ?',
        whereArgs: [jarId],
      );
      if (count == 0) await transaction.insert('reminders', values);
    });
    await _onReminderChanged?.call(jarId);
  }

  Future<List<LedgerEntry>> readTransactions({
    int? jarId,
    LedgerKind? kind,
    DateTime? from,
    DateTime? through,
    String? relatedTo,
    bool externalOnly = false,
    String? expenseCategory,
    bool onlyExpenses = false,
    int? limit,
  }) async {
    final accountId = jarId ?? _walletId;
    final clauses = [
      '(entry.sourceAccountId = ? OR entry.destinationAccountId = ?)',
      if (kind != null) 'entry.type = ?',
      if (from != null) 'entry.createdAt >= ?',
      if (through != null) 'entry.createdAt < ?',
      if (relatedTo != null) '(entry.eventId = ? OR entry.reversalOf = ?)',
      if (externalOnly)
        '''(entry.type IN ('DEPOSIT', 'SPEND') OR
             (entry.type = 'REVERSAL' AND original.type IN ('DEPOSIT', 'SPEND')))''',
      if (onlyExpenses) "(entry.type = 'SPEND' OR original.type = 'SPEND')",
      if (onlyExpenses)
        expenseCategory == null ? 'tagged.name IS NULL' : 'tagged.value = ?',
    ];
    final rows = await _database.rawQuery(
      '''
      SELECT entry.eventId, entry.amount, entry.type, entry.createdAt, entry.reversalOf,
             entry.note, entry.sourceAccountId, entry.destinationAccountId, entry.requestId,
             coalesce(entry.reversalReason, (
                SELECT inverse.reversalReason FROM ledger_events inverse
                 WHERE inverse.reversalOf = entry.eventId
             )) AS reversalReason,
             coalesce(src.name, 'Bên ngoài') AS source,
             coalesce(dst.name, 'Bên ngoài') AS destination,
             (coalesce(srcJar.archived, 0) OR coalesce(dstJar.archived, 0)) AS archived,
             EXISTS (SELECT 1 FROM ledger_events inverse
                     WHERE inverse.reversalOf = entry.eventId) AS reversed
        FROM ledger_events entry
        LEFT JOIN accounts src ON src.id = entry.sourceAccountId
        LEFT JOIN accounts dst ON dst.id = entry.destinationAccountId
        LEFT JOIN savings_jars srcJar ON srcJar.accountId = src.id
        LEFT JOIN savings_jars dstJar ON dstJar.accountId = dst.id
        ${externalOnly || onlyExpenses ? 'LEFT JOIN ledger_events original ON original.eventId = entry.reversalOf' : ''}
        ${onlyExpenses ? "LEFT JOIN book_features tagged ON tagged.name = 'expense.' || coalesce(original.eventId, entry.eventId)" : ''}
       WHERE ${clauses.join(' AND ')}
       ORDER BY entry.seq DESC
       ${limit == null ? '' : 'LIMIT ?'}
    ''',
      [
        accountId,
        accountId,
        if (kind != null) kind.code,
        if (from != null) _localDay(from),
        if (through != null) _localDay(through, 1),
        if (relatedTo != null) ...[relatedTo, relatedTo],
        if (onlyExpenses && expenseCategory != null)
          jsonEncode(expenseCategory),
        ?limit,
      ],
    );
    return [
      for (final row in rows)
        LedgerEntry(
          id: row['eventId'] as String,
          kind: LedgerKind.values.singleWhere(
            (kind) => kind.code == row['type'],
          ),
          amount: row['amount'] as int,
          source: row['source'] as String,
          destination: row['destination'] as String,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row['createdAt'] as int,
          ),
          reversalOf: row['reversalOf'] as String?,
          reversalReason: row['reversalReason'] as String?,
          note: row['note'] as String?,
          sourceAccountId: row['sourceAccountId'] as int?,
          destinationAccountId: row['destinationAccountId'] as int?,
          reversed: row['reversed'] == 1,
          hasArchivedJar: row['archived'] == 1,
          groupTransfer:
              (row['requestId'] as String?)?.startsWith('group-') ?? false,
        ),
    ];
  }

  Future<void> deposit(int amount, {String? requestId, String? note}) =>
      _record(LedgerKind.deposit, null, _walletId, amount, requestId, note);

  Future<void> spend(int amount, {String? requestId, String? note}) =>
      _record(LedgerKind.spend, _walletId, null, amount, requestId, note);

  Future<void> contribute(
    int jarId,
    int amount, {
    String? requestId,
    String? note,
  }) => _record(
    LedgerKind.contribution,
    _walletId,
    jarId,
    amount,
    requestId,
    note,
  );

  Future<void> withdraw(
    int jarId,
    int amount, {
    String? requestId,
    String? note,
  }) =>
      _record(LedgerKind.withdrawal, jarId, _walletId, amount, requestId, note);

  Future<void> _record(
    LedgerKind kind,
    int? source,
    int? destination,
    int amount,
    String? requestId,
    String? note,
  ) async {
    _validateAmount(amount);
    final description = _normalizeNote(note);
    final id = requestId ?? newLedgerRequestId();
    await _database.transaction((transaction) async {
      final previous = await transaction.query(
        'ledger_events',
        where: 'requestId = ?',
        whereArgs: [id],
      );
      if (previous.isNotEmpty) {
        final event = previous.single;
        if (event['type'] != kind.code ||
            event['amount'] != amount ||
            event['sourceAccountId'] != source ||
            event['destinationAccountId'] != destination) {
          throw const SavingsException(
            'Yêu cầu này đã dùng cho một giao dịch khác.',
          );
        }
        return;
      }
      await _post(
        transaction,
        kind,
        source,
        destination,
        amount,
        requestId: id,
        note: description,
      );
    });
    onBookChanged?.call();
    await _syncMovementReminder(source, destination);
  }

  Future<void> updateLedgerNote(String eventId, String? note) async {
    final count = await _database.update(
      'ledger_events',
      {'note': _normalizeNote(note)},
      where: 'eventId = ?',
      whereArgs: [eventId],
    );
    if (count == 0) throw const SavingsException('Không tìm thấy giao dịch.');
    onBookChanged?.call();
  }

  Future<void> reverse(String eventId, {String? reason}) async {
    final note = _normalizeNote(reason);
    final accounts = await _database.transaction((transaction) async {
      final originals = await transaction.query(
        'ledger_events',
        where: 'eventId = ?',
        whereArgs: [eventId],
      );
      if (originals.isEmpty) {
        throw const SavingsException('Không tìm thấy giao dịch.');
      }
      final original = originals.single;
      if ((original['requestId'] as String?)?.startsWith('group-') == true) {
        throw const SavingsException('Giao dịch hũ nhóm do máy chủ quản lý.');
      }
      final source = original['destinationAccountId'] as int?;
      final destination = original['sourceAccountId'] as int?;
      if (original['type'] == LedgerKind.reversal.code) {
        throw const SavingsException('Không thể hủy bút toán đảo.');
      }
      final inverse = await transaction.query(
        'ledger_events',
        columns: ['seq'],
        where: 'reversalOf = ?',
        whereArgs: [eventId],
      );
      if (inverse.isNotEmpty) {
        throw const SavingsException('Giao dịch này đã được hủy.');
      }
      await _post(
        transaction,
        LedgerKind.reversal,
        source,
        destination,
        original['amount'] as int,
        reversalOf: eventId,
        reversalReason: note,
      );
      return (source, destination);
    });
    onBookChanged?.call();
    await _syncMovementReminder(accounts.$1, accounts.$2);
  }

  Future<void> _syncMovementReminder(int? source, int? destination) async {
    for (final account in [source, destination]) {
      if (account != null && account != _walletId) {
        await _onReminderChanged?.call(account);
      }
    }
  }

  Future<void> _post(
    Transaction transaction,
    LedgerKind kind,
    int? source,
    int? destination,
    int amount, {
    String? requestId,
    String? reversalOf,
    String? reversalReason,
    String? note,
  }) async {
    if (source != null && source == destination) {
      throw const SavingsException('Tài khoản nguồn và đích phải khác nhau.');
    }
    for (final account in [source, destination]) {
      if (account != null && account != _walletId) {
        await _requireActiveJar(transaction, account);
      }
    }
    if (source != null && amount > await _balance(transaction, source)) {
      throw SavingsException(switch (kind) {
        LedgerKind.contribution => 'Số dư ví không đủ để góp số tiền này.',
        LedgerKind.withdrawal => 'Số dư hũ không đủ để rút số tiền này.',
        LedgerKind.spend => 'Số dư ví không đủ để chi số tiền này.',
        _ => 'Số dư hiện tại không đủ để hủy giao dịch này.',
      });
    }
    await transaction.insert('ledger_events', {
      'sourceAccountId': source,
      'destinationAccountId': destination,
      'amount': amount,
      'type': kind.code,
      'createdAt': _now().millisecondsSinceEpoch,
      'requestId': requestId,
      'reversalOf': reversalOf,
      'reversalReason': reversalReason,
      'note': note,
    });
  }

  Future<int> _balance(Transaction transaction, int account) async {
    final rows = await transaction.rawQuery(
      '''
      SELECT coalesce(sum(change), 0) AS balance FROM (
        SELECT amount AS change FROM ledger_events WHERE destinationAccountId = ?
        UNION ALL
        SELECT -amount AS change FROM ledger_events WHERE sourceAccountId = ?
      )
    ''',
      [account, account],
    );
    return rows.single['balance'] as int;
  }

  Future<int> createJar(
    String name,
    int targetAmount, {
    JarIcon icon = JarIcon.savings,
    JarColor color = JarColor.green,
    int initialContribution = 0,
    DateTime? deadline,
    String? requestId,
  }) async {
    final jarName = _validateJarName(name);
    _validateAmount(targetAmount);
    if (initialContribution < 0 || initialContribution > maxEntryAmount) {
      throw const SavingsException('Tiền góp ban đầu nằm ngoài giới hạn.');
    }
    final due = deadline == null ? null : civilDay(deadline);
    final jarId = await _database.transaction((transaction) async {
      if (requestId != null) {
        final previous = await transaction.query(
          'savings_jars',
          columns: ['accountId'],
          where: 'createRequestId = ?',
          whereArgs: [requestId],
        );
        if (previous.isNotEmpty) return previous.single['accountId'] as int;
      }
      final start = today;
      if (due != null && (due.isBefore(start) || due.isAfter(lastPlanDay))) {
        throw const SavingsException('Hãy chọn ngày hạn từ hôm nay trở đi.');
      }
      final id = await transaction.insert('accounts', {
        'name': jarName,
        'type': 'JAR',
      });
      await transaction.insert('savings_jars', {
        'accountId': id,
        'targetAmount': targetAmount,
        'icon': icon.name,
        'color': color.name,
        'createRequestId': requestId,
      });
      if (initialContribution > 0) {
        await _post(
          transaction,
          LedgerKind.contribution,
          _walletId,
          id,
          initialContribution,
          requestId: requestId,
        );
      }
      if (due != null) {
        await transaction.insert('savings_plans', {
          'jarId': id,
          'deadline': due.millisecondsSinceEpoch,
          'amount': max(
            1,
            suggestedDailyContribution(
              targetAmount,
              initialContribution,
              start,
              due,
            ),
          ),
        });
      }
      return id;
    });
    onBookChanged?.call();
    return jarId;
  }

  Future<void> updateJarAppearance(
    int jarId,
    String name,
    JarIcon icon,
    JarColor color,
  ) async {
    final jarName = _validateJarName(name);
    await _database.transaction((transaction) async {
      await _requireActiveJar(transaction, jarId);
      await transaction.update(
        'accounts',
        {'name': jarName},
        where: 'id = ?',
        whereArgs: [jarId],
      );
      await transaction.update(
        'savings_jars',
        {'icon': icon.name, 'color': color.name},
        where: 'accountId = ?',
        whereArgs: [jarId],
      );
    });
    onBookChanged?.call();
  }

  Future<void> updateTarget(int jarId, int targetAmount) async {
    _validateAmount(targetAmount);
    await _database.transaction((transaction) async {
      await _requireActiveJar(transaction, jarId);
      await transaction.update(
        'savings_jars',
        {'targetAmount': targetAmount},
        where: 'accountId = ?',
        whereArgs: [jarId],
      );
    });
    onBookChanged?.call();
    await _onReminderChanged?.call(jarId);
  }

  Future<void> setJarArchived(
    int jarId, {
    required bool archived,
    ArchiveReason? reason,
    String? note,
  }) async {
    final details = archived && reason == ArchiveReason.other
        ? _normalizeNote(note)
        : null;
    if (archived && reason == ArchiveReason.other && details == null) {
      throw const SavingsException('Hãy nhập lý do lưu trữ.');
    }
    await _database.transaction((transaction) async {
      final rows = await transaction.query(
        'savings_jars',
        columns: ['archived'],
        where: 'accountId = ?',
        whereArgs: [jarId],
      );
      if (rows.isEmpty) {
        throw const SavingsException('Hũ tiết kiệm không còn khả dụng.');
      }
      if ((rows.single['archived'] == 1) == archived) return;
      await transaction.update(
        'savings_jars',
        {
          'archived': archived ? 1 : 0,
          'archiveReason': archived ? reason?.code : null,
          'archiveNote': details,
          'archivedAt': archived ? _now().millisecondsSinceEpoch : null,
        },
        where: 'accountId = ?',
        whereArgs: [jarId],
      );
    });
    onBookChanged?.call();
    await _onReminderChanged?.call(jarId);
  }

  static String? _normalizeNote(String? note) {
    final value = note?.trim();
    if (value == null || value.isEmpty) return null;
    if (value.runes.length > 240) {
      throw const SavingsException('Nội dung chỉ được dài tối đa 240 ký tự.');
    }
    return value;
  }

  Future<void> _requireActiveJar(Transaction transaction, int id) async {
    final rows = await transaction.query(
      'savings_jars',
      columns: ['archived'],
      where: 'accountId = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) {
      throw const SavingsException('Hũ tiết kiệm không còn khả dụng.');
    }
    if (rows.single['archived'] == 1) {
      throw const SavingsException(
        'Hãy khôi phục hũ đã lưu trữ trước khi thực hiện thao tác này.',
      );
    }
  }

  Future<void> close() => _database.close();

  static void _validateAmount(int amount) {
    if (amount < 1 || amount > maxEntryAmount) {
      throw const SavingsException('Số tiền nằm ngoài giới hạn cho phép.');
    }
  }

  static String _validateJarName(String name) {
    final value = name.trim();
    if (value.isEmpty) throw const SavingsException('Vui lòng nhập tên hũ.');
    if (value.runes.length > 60) {
      throw const SavingsException('Tên hũ chỉ được dài tối đa 60 ký tự.');
    }
    return value;
  }
}
