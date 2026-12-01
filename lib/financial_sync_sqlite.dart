part of 'savings_store.dart';

typedef BookRows = Map<String, List<Map<String, Object?>>>;
const bookSyncRequestLimit = 1024 * 1024;

const _bookColumns = {
  'accounts': ['id', 'name', 'type'],
  'savings_jars': [
    'accountId',
    'targetAmount',
    'archived',
    'icon',
    'color',
    'archiveReason',
    'archiveNote',
    'archivedAt',
    'createRequestId',
  ],
  'savings_plans': ['jarId', 'deadline', 'weekday', 'amount'],
  'ledger_events': [
    'seq',
    'eventId',
    'sourceAccountId',
    'destinationAccountId',
    'amount',
    'type',
    'createdAt',
    'reversalOf',
    'requestId',
    'reversalReason',
    'note',
  ],
  'book_features': ['name', 'value'],
};
const _enabled = 'book_sync_enabled';
const _base = 'book_sync_base';
const _pending = 'book_sync_pending';
const _draftPrefix = 'book_sync_draft_';

final _emptyBook = jsonEncode({
  'accounts': [
    {'id': 1, 'name': 'Ví mô phỏng', 'type': 'WALLET'},
  ],
  'savings_jars': [],
  'savings_plans': [],
  'ledger_events': [],
  'book_features': [],
});

BookRows parseBook(Object? value) {
  if (value is! Map<String, dynamic> ||
      (value.length != _bookColumns.length &&
          value.length != _bookColumns.length - 1)) {
    throw const FormatException('Invalid book');
  }
  return {
    for (final entry in _bookColumns.entries)
      entry.key: _bookTable(
        entry.key == 'book_features' && !value.containsKey(entry.key)
            ? const []
            : value[entry.key],
        entry.value,
      ),
  };
}

List<Map<String, Object?>> _bookTable(Object? value, List<String> columns) {
  if (value is! List) throw const FormatException('Invalid book table');
  final rows = <Map<String, Object?>>[];
  for (final row in value) {
    if (row is! Map<String, dynamic> ||
        row.length != columns.length ||
        !columns.every(row.containsKey) ||
        (columns.first == 'name'
            ? row[columns.first] is! String
            : row[columns.first] is! int) ||
        row.values.any(
          (value) => value != null && value is! int && value is! String,
        )) {
      throw const FormatException('Invalid book row');
    }
    rows.add({for (final key in columns) key: row[key]});
  }
  rows.sort(
    (a, b) => columns.first == 'name'
        ? (a[columns.first] as String).compareTo(b[columns.first] as String)
        : (a[columns.first] as int).compareTo(b[columns.first] as int),
  );
  return rows;
}

class BookVersion {
  const BookVersion(this.revision, this.snapshot);
  final int revision;
  final String snapshot;

  factory BookVersion.fromResponse(Map<String, dynamic> response) {
    final revision = response['revision'];
    if (revision is! int || revision < 0) {
      throw const FormatException('Invalid revision');
    }
    return BookVersion(revision, jsonEncode(parseBook(response['book'])));
  }
}

class BookUpload {
  const BookUpload(this.revision, this.id, this.snapshot);
  final int revision;
  final String id;
  final String snapshot;

  factory BookUpload.fromStorage(Map<String, dynamic> data) => BookUpload(
    data['baseRevision'] as int,
    data['operationId'] as String,
    data['snapshot'] as String,
  );

  Map<String, Object> toStorage() => {
    'baseRevision': revision,
    'operationId': id,
    'snapshot': snapshot,
  };

  Map<String, Object?> toRequest() => {
    'baseRevision': revision,
    'operationId': id,
    'book': jsonDecode(snapshot),
  };
}

typedef BookSyncState = ({
  BookVersion base,
  String current,
  BookUpload? pending,
});
typedef BookDraft = ({DateTime savedAt, String snapshot});
typedef PendingGroupCommand = ({String id, int? revision});

extension FinancialBookStore on SavingsStore {
  Future<PendingGroupCommand?> pendingGroupCommand(String key) async {
    final raw = await _syncValue(_database, 'group_pending:$key');
    if (raw == null) return null;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return (id: json['id'] as String, revision: json['revision'] as int?);
  }

  Future<void> saveGroupCommand(String key, PendingGroupCommand command) =>
      _syncSave(
        _database,
        'group_pending:$key',
        jsonEncode({'id': command.id, 'revision': command.revision}),
      );

  Future<void> clearGroupCommand(String key) =>
      _removeSyncValue(_database, 'group_pending:$key');

  Future<bool> bookSyncEnabled() async =>
      await _syncValue(_database, _enabled) == '1';

  Future<void> enableBookSync() => _syncSave(_database, _enabled, '1');

  Future<void> disableBookSync() => _removeSyncValue(_database, _enabled);

  Future<BookSyncState> readBookSync() => _database.transaction(_readBookSync);

  Future<BookUpload?> queueBookUpload() => _database.transaction((tx) async {
    final state = await _readBookSync(tx);
    if (state.pending != null || state.current == state.base.snapshot) {
      return state.pending;
    }
    final upload = BookUpload(
      state.base.revision,
      newLedgerRequestId(),
      state.current,
    );
    if (utf8.encode(jsonEncode(upload.toRequest())).length >
        bookSyncRequestLimit) {
      throw const SavingsException('Sổ vượt giới hạn đồng bộ.');
    }
    await _syncSave(tx, _pending, jsonEncode(upload.toStorage()));
    return upload;
  });

  Future<void> acknowledgeBookUpload(BookUpload upload, int revision) async {
    if (revision < upload.revision || revision > upload.revision + 1) {
      throw const FormatException('Unexpected server revision');
    }
    await _database.transaction((tx) async {
      final pending = await _syncValue(tx, _pending);
      if (pending == null ||
          BookUpload.fromStorage(jsonDecode(pending) as Map<String, dynamic>)
                  .id !=
              upload.id) {
        throw StateError('Sync operation is no longer pending');
      }
      await _saveBookBase(tx, BookVersion(revision, upload.snapshot));
      await _removeSyncValue(tx, _pending);
    });
  }

  /// Keeps a copy of conflicting local work before replacing the active book.
  Future<bool> downloadBook(
    BookVersion remote,
    BookSyncState reviewed, {
    bool keepDraft = false,
  }) {
    return _database.transaction((tx) async {
      final state = await _readBookSync(tx);
      if (state.current != reviewed.current ||
          state.base.revision != reviewed.base.revision ||
          state.base.snapshot != reviewed.base.snapshot ||
          state.pending?.id != reviewed.pending?.id ||
          remote.revision < state.base.revision ||
          (!keepDraft &&
              (state.pending != null ||
                  state.current != state.base.snapshot))) {
        return false;
      }
      if (keepDraft &&
          state.current != state.base.snapshot &&
          state.current != remote.snapshot) {
        if (utf8.encode(state.current).length > bookSyncRequestLimit) {
          throw const SavingsException('Sổ cục bộ quá lớn để lưu bản giữ lại.');
        }
        final stamp = DateTime.now().microsecondsSinceEpoch;
        await _syncSave(
          tx,
          '$_draftPrefix${stamp}_${newLedgerRequestId()}',
          state.current,
        );
      }
      final book = parseBook(jsonDecode(remote.snapshot));
      final deviceReminders = await tx.query('reminders');
      final localJars = {
        for (final jar in parseBook(jsonDecode(state.current))['savings_jars']!)
          jar['accountId']: jar,
      };
      final remoteJars = {
        for (final jar in book['savings_jars']!) jar['accountId']: jar,
      };
      final planned = book['savings_plans']!
          .map((plan) => plan['jarId'])
          .toSet();
      await tx.delete('reminders');
      for (final name in _bookColumns.keys.toList().reversed) {
        await tx.delete(name);
      }
      final batch = tx.batch();
      for (final entry in book.entries) {
        for (final row in entry.value) {
          batch.insert(entry.key, row);
        }
      }
      for (final row in deviceReminders) {
        final id = row['jarId'];
        final previous = localJars[id];
        final next = remoteJars[id];
        if (previous != null &&
            next != null &&
            planned.contains(id) &&
            (!keepDraft ||
                (previous['createRequestId'] != null &&
                    previous['createRequestId'] == next['createRequestId']))) {
          batch.insert('reminders', row);
        }
      }
      await batch.commit(noResult: true);
      await _saveBookBase(tx, remote);
      await _removeSyncValue(tx, _pending);
      return true;
    });
  }

  Future<List<BookDraft>> readBookDrafts() async {
    final rows = await _database.query(
      'app_settings',
      where: "substr(name, 1, ?) = ?",
      whereArgs: [_draftPrefix.length, _draftPrefix],
      orderBy: 'name DESC',
    );
    return [
      for (final row in rows)
        (
          savedAt: DateTime.fromMicrosecondsSinceEpoch(
            int.parse(
              (row['name'] as String)
                  .substring(_draftPrefix.length)
                  .split('_')
                  .first,
            ),
          ),
          snapshot: row['value'] as String,
        ),
    ];
  }

  Future<BookSyncState> _readBookSync(Transaction tx) async {
    final base = await _syncValue(tx, _base);
    final confirmed = base == null
        ? const <String, dynamic>{}
        : jsonDecode(base) as Map<String, dynamic>;
    final pending = await _syncValue(tx, _pending);
    final snapshot = <String, List<Map<String, Object?>>>{};
    for (final entry in _bookColumns.entries) {
      final rows = await tx.query(
        entry.key,
        columns: entry.value,
        orderBy: entry.value.first,
      );
      snapshot[entry.key] = [
        for (final row in rows)
          {for (final column in entry.value) column: row[column]},
      ];
    }
    return (
      base: BookVersion(
        (confirmed['revision'] as int?) ?? 0,
        confirmed['snapshot'] == null
            ? _emptyBook
            : jsonEncode(
                parseBook(jsonDecode(confirmed['snapshot'] as String)),
              ),
      ),
      current: jsonEncode(snapshot),
      pending: pending == null
          ? null
          : BookUpload.fromStorage(jsonDecode(pending) as Map<String, dynamic>),
    );
  }
}

Future<String?> _syncValue(DatabaseExecutor db, String key) async {
  final rows = await db.query(
    'app_settings',
    columns: ['value'],
    where: 'name = ?',
    whereArgs: [key],
  );
  return rows.firstOrNull?['value'] as String?;
}

Future<void> _syncSave(DatabaseExecutor db, String key, String value) async {
  await db.insert('app_settings', {
    'name': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<void> _removeSyncValue(DatabaseExecutor db, String key) async {
  await db.delete('app_settings', where: 'name = ?', whereArgs: [key]);
}

Future<void> _saveBookBase(DatabaseExecutor db, BookVersion version) =>
    _syncSave(
      db,
      _base,
      jsonEncode({'revision': version.revision, 'snapshot': version.snapshot}),
    );
