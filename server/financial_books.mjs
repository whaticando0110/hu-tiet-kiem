import { createHash } from 'node:crypto';
import { validateBookFeatures } from './book_features.mjs';

const maxAmount = 999_999_999_999;
export const ledgerLimit = 1024 * 1024;
const ledgerError = (status, message) => Object.assign(new Error(message), { status });
const requireLedger = (condition) => {
  if (!condition) throw ledgerError(422, 'invalid_ledger');
};
const integer = (value, min, max = Number.MAX_SAFE_INTEGER) =>
  Number.isSafeInteger(value) && value >= min && value <= max;
const amount = (value) => integer(value, 1, maxAmount);
const optional = (value, check) => value === null || check(value);
const text = (value, max) => typeof value === 'string' && value.length > 0 &&
    [...value].length <= max && value.trim() === value;
const requestKey = (value) => typeof value === 'string' && /^[A-Za-z0-9_=-]{8,96}$/.test(value);
const eventKey = (value) => typeof value === 'string' && /^[0-9a-f]{32}$/.test(value);
const schema = {
  accounts: ['id', 'name', 'type'],
  savings_jars: ['accountId', 'targetAmount', 'archived', 'icon', 'color',
    'archiveReason', 'archiveNote', 'archivedAt', 'createRequestId'],
  savings_plans: ['jarId', 'deadline', 'weekday', 'amount'],
  ledger_events: ['seq', 'eventId', 'sourceAccountId', 'destinationAccountId', 'amount',
    'type', 'createdAt', 'reversalOf', 'requestId', 'reversalReason', 'note'],
};

function sameFields(row, fields) {
  return row && typeof row === 'object' && !Array.isArray(row) &&
    Object.keys(row).length === fields.length && fields.every((field) => Object.hasOwn(row, field));
}

function snapshot(input, version) {
  const columnsByTable = version === 2 ? { ...schema, book_features: ['name', 'value'] } : schema;
  requireLedger(sameFields(input, Object.keys(columnsByTable)));
  const result = {};
  for (const [table, columns] of Object.entries(columnsByTable)) {
    const records = input[table];
    requireLedger(Array.isArray(records) && records.length <= (table === 'ledger_events' || table === 'book_features' ? 8_000 : 1_001));
    const key = columns[0];
    result[table] = records.map((row) => {
      requireLedger(sameFields(row, columns) &&
        (table === 'book_features' ? typeof row.name === 'string' : integer(row[key], 1)));
      return Object.fromEntries(columns.map((column) => [column, row[column]]));
    }).sort((a, b) => table === 'book_features'
      ? (a.name < b.name ? -1 : Number(a.name > b.name)) : a[key] - b[key]);
    requireLedger(new Set(result[table].map((row) => row[key])).size === records.length);
  }
  return result;
}

function validateLedger(data) {
  const accounts = new Map(data.accounts.map((row) => [row.id, row]));
  const jarIds = new Set(data.savings_jars.map((row) => row.accountId));
  requireLedger(accounts.get(1)?.type === 'WALLET' && accounts.size === jarIds.size + 1);
  for (const account of accounts.values()) {
    requireLedger(text(account.name, 60) && (account.id === 1 ||
      (account.type === 'JAR' && jarIds.has(account.id))));
  }

  const created = new Set();
  for (const jar of data.savings_jars) {
    requireLedger(jar.accountId !== 1 && accounts.has(jar.accountId) && amount(jar.targetAmount) &&
      [0, 1].includes(jar.archived) && ['savings', 'laptop', 'travel', 'home', 'gift'].includes(jar.icon) &&
      ['green', 'blue', 'purple', 'orange'].includes(jar.color) &&
      optional(jar.archiveReason, (value) => ['COMPLETED', 'STOPPED', 'OTHER'].includes(value)) &&
      optional(jar.archiveNote, (value) => text(value, 240)) &&
      optional(jar.archivedAt, (value) => integer(value, 0, 253402300799999)) &&
      optional(jar.createRequestId, requestKey));
    requireLedger(jar.archived || (jar.archiveReason === null && jar.archiveNote === null && jar.archivedAt === null));
    requireLedger(jar.archiveReason === 'OTHER' ? jar.archiveNote !== null : jar.archiveNote === null);
    if (jar.createRequestId !== null) {
      requireLedger(!created.has(jar.createRequestId));
      created.add(jar.createRequestId);
    }
  }
  for (const plan of data.savings_plans) {
    requireLedger(jarIds.has(plan.jarId) && integer(plan.deadline, -62135596800000, 253402214400000) &&
      plan.deadline % 86_400_000 === 0 && optional(plan.weekday, (day) => integer(day, 1, 7)) &&
      amount(plan.amount));
  }

  const balances = new Map([...accounts.keys()].map((id) => [id, 0]));
  const events = new Map();
  const requests = new Set();
  const reversals = new Set();
  let total = 0;
  for (const event of data.ledger_events) {
    const from = event.sourceAccountId;
    const to = event.destinationAccountId;
    const kind = event.type;
    requireLedger(eventKey(event.eventId) && !events.has(event.eventId) && amount(event.amount) &&
      integer(event.createdAt, -62135596800000, 253402300799999) &&
      optional(event.requestId, requestKey) && optional(event.note, (value) => text(value, 240)) &&
      optional(event.reversalReason, (value) => text(value, 240)) &&
      optional(from, (id) => accounts.has(id)) && optional(to, (id) => accounts.has(id)) && from !== to);
    if (kind === 'REVERSAL') {
      const original = events.get(event.reversalOf);
      requireLedger(original && original.type !== 'REVERSAL' && !reversals.has(original.eventId) &&
        !original.requestId?.startsWith('group-') &&
        original.amount === event.amount && from === original.destinationAccountId &&
        to === original.sourceAccountId && event.requestId === null);
      reversals.add(original.eventId);
    } else {
      requireLedger(event.reversalOf === null && event.reversalReason === null &&
        ((kind === 'DEPOSIT' && from === null && to === 1) ||
        (kind === 'SPEND' && from === 1 && to === null) ||
        (kind === 'CONTRIBUTION' && from === 1 && jarIds.has(to)) ||
        (kind === 'WITHDRAWAL' && jarIds.has(from) && to === 1)));
    }
    if (event.requestId !== null) {
      requireLedger(!requests.has(event.requestId));
      requests.add(event.requestId);
    }
    if (from !== null) {
      const balance = balances.get(from) - event.amount;
      requireLedger(integer(balance, 0));
      balances.set(from, balance);
    } else {
      total += event.amount;
    }
    if (to !== null) {
      const balance = balances.get(to) + event.amount;
      requireLedger(integer(balance, 0));
      balances.set(to, balance);
    } else {
      total -= event.amount;
    }
    requireLedger(integer(total, 0));
    events.set(event.eventId, event);
  }
  if (data.book_features) validateBookFeatures(data.book_features, jarIds, events, requireLedger);
  return { balances, total };
}

function preservesHistory(old, next) {
  const nextAccounts = new Map(next.accounts.map((row) => [row.id, row]));
  const nextJars = new Map(next.savings_jars.map((row) => [row.accountId, row]));
  return old.accounts.every((row) => nextAccounts.get(row.id)?.type === row.type) &&
    old.savings_jars.every((row) => nextJars.has(row.accountId) &&
      nextJars.get(row.accountId).createRequestId === row.createRequestId) &&
    old.ledger_events.every((event, i) => {
      const current = next.ledger_events[i];
      return current && schema.ledger_events.every((key) => key === 'note' || current[key] === event[key]);
    });
}

export function createLedgerStore(db) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS financial_books (
      owner_id TEXT PRIMARY KEY REFERENCES users(id),
      revision INTEGER NOT NULL CHECK (revision > 0),
      snapshot TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS financial_sync_receipts (
      owner_id TEXT NOT NULL REFERENCES users(id),
      operation_id TEXT NOT NULL,
      payload_hash TEXT NOT NULL,
      revision INTEGER NOT NULL,
      PRIMARY KEY (owner_id, operation_id)
    );
  `);
  const get = db.prepare('SELECT revision, snapshot FROM financial_books WHERE owner_id = ?');
  const set = db.prepare(`
    INSERT INTO financial_books VALUES (?, ?, ?)
    ON CONFLICT(owner_id) DO UPDATE SET revision = excluded.revision, snapshot = excluded.snapshot
  `);
  const receipt = db.prepare('SELECT revision, payload_hash FROM financial_sync_receipts WHERE owner_id = ? AND operation_id = ?');
  const record = db.prepare('INSERT INTO financial_sync_receipts VALUES (?, ?, ?, ?)');
  const empty = { accounts: [{ id: 1, name: 'Ví mô phỏng', type: 'WALLET' }], savings_jars: [], savings_plans: [], ledger_events: [] };

  function read(owner) {
    const row = get.get(owner);
    return { revision: row?.revision ?? 0, book: row ? JSON.parse(row.snapshot) : empty };
  }

  function forClient(owner, version) {
    const current = read(owner);
    if (version === 1 && current.book.book_features) throw ledgerError(426, 'upgrade_required');
    return version === 2
      ? { ...current, book: { ...current.book, book_features: current.book.book_features ?? [] } }
      : current;
  }

  function write(owner, input, version = 1) {
    if (!sameFields(input, ['baseRevision', 'operationId', 'book']) ||
        !integer(input.baseRevision, 0) || !requestKey(input.operationId)) {
      throw ledgerError(400, 'invalid_sync_request');
    }
    const book = snapshot(input.book, version);
    const json = JSON.stringify(book);
    const payload = createHash('sha256').update(String(input.baseRevision)).update(':').update(json).digest('hex');
    db.exec('BEGIN IMMEDIATE');
    try {
      const seen = receipt.get(owner, input.operationId);
      if (seen) {
        if (seen.payload_hash !== payload) throw ledgerError(409, 'operation_reused');
        db.exec('COMMIT');
        return { revision: seen.revision };
      }
      const previous = read(owner);
      if (version === 1 && previous.book.book_features) throw ledgerError(426, 'upgrade_required');
      if (previous.revision !== input.baseRevision) throw ledgerError(409, 'revision_conflict');
      validateLedger(book);
      if (!preservesHistory(previous.book, book)) throw ledgerError(422, 'immutable_ledger');
      requireLedger(!book.ledger_events.slice(previous.book.ledger_events.length)
        .some((event) => event.requestId?.startsWith('group-')));
      const revision = json === JSON.stringify(previous.book) ? previous.revision : previous.revision + 1;
      if (revision !== previous.revision) set.run(owner, revision, json);
      record.run(owner, input.operationId, payload, revision);
      db.exec('COMMIT');
      return { revision };
    } catch (cause) {
      db.exec('ROLLBACK');
      throw cause;
    }
  }

  function project(owner, path) {
    const { revision, book } = read(owner);
    const names = new Map(book.accounts.map((row) => [row.id, row.name]));
    const { balances, total } = validateLedger(book);
    const jars = book.savings_jars.map((jar) => ({
      ...jar, name: names.get(jar.accountId), balance: balances.get(jar.accountId),
    }));
    if (path === '/v1/wallet') return { revision, balance: balances.get(1), total };
    if (path === '/v1/jars') return { revision, jars };
    if (path === '/v1/transactions') return { revision, transactions: book.ledger_events.slice().reverse() };
    const id = Number(path.slice('/v1/jars/'.length));
    const jar = jars.find((row) => row.accountId === id);
    if (!jar) throw ledgerError(404, 'not_found');
    return { revision, jar };
  }

  // The group service calls this inside its transaction so both ledgers commit together.
  function postGroupMovement(owner, { baseRevision, type, amount: value, requestId, note, now }) {
    const current = read(owner);
    if (baseRevision != null && baseRevision !== current.revision) {
      throw ledgerError(409, 'revision_conflict');
    }
    const book = { ...current.book, book_features: current.book.book_features ?? [],
      ledger_events: [...current.book.ledger_events] };
    const { balances } = validateLedger(book);
    if (type === 'SPEND' && balances.get(1) < value) throw ledgerError(409, 'insufficient_wallet');
    const contribution = type === 'SPEND';
    book.ledger_events.push({
      seq: (book.ledger_events.at(-1)?.seq ?? 0) + 1,
      eventId: createHash('sha256').update(requestId).digest('hex').slice(0, 32),
      sourceAccountId: contribution ? 1 : null, destinationAccountId: contribution ? null : 1,
      amount: value, type, createdAt: now, reversalOf: null, requestId, reversalReason: null, note,
    });
    validateLedger(book);
    const revision = current.revision + 1;
    const encoded = JSON.stringify(book);
    if (Buffer.byteLength(encoded) + 1024 > ledgerLimit) throw ledgerError(422, 'ledger_too_large');
    set.run(owner, revision, encoded);
    return revision;
  }

  return { forClient, write, project, postGroupMovement };
}
