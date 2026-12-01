import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { createAccountServer } from './accounts.mjs';

const wallet = { id: 1, name: 'Ví mô phỏng', type: 'WALLET' };
const jarAccount = { id: 2, name: 'Laptop', type: 'JAR' };
const jar = {
  accountId: 2, targetAmount: 6000000, archived: 0, icon: 'laptop', color: 'blue',
  archiveReason: null, archiveNote: null, archivedAt: null, createRequestId: 'make-jar-0001',
};
const event = (seq, type, from, to, amount, extra = {}) => ({
  seq, eventId: seq.toString(16).padStart(32, '0'), sourceAccountId: from,
  destinationAccountId: to, amount, type, createdAt: 1796000000000 + seq,
  reversalOf: null, requestId: 'request-id-' + seq, reversalReason: null, note: null, ...extra,
});
const starting = {
  accounts: [wallet, jarAccount],
  savings_jars: [jar],
  savings_plans: [{ jarId: 2, deadline: Date.UTC(2026, 11, 14), weekday: 1, amount: 500000 }],
  ledger_events: [event(1, 'DEPOSIT', null, 1, 6000000), event(2, 'CONTRIBUTION', 1, 2, 4000000)],
};
const operation = (baseRevision, key, book = starting) => ({
  baseRevision, operationId: 'operation-' + key, book,
});

test('ledger writes are private, durable, atomically idempotent and checked by version', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'financial-books-'));
  const secret = 'synthetic-signing-secret-used-only-by-this-test';
  const database = join(dir, 'book.sqlite');
  let server;

  async function start() {
    server = createAccountServer({ database, secret });
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  }

  async function stop() {
    await new Promise((resolve) => server.close(resolve));
    server = null;
  }

  async function call(path, { body, token, method } = {}) {
    const res = await fetch('http://127.0.0.1:' + server.address().port + path, {
      method: method ?? (body ? 'POST' : 'GET'),
      headers: {
        ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(token ? { Authorization: 'Bearer ' + token } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    return { status: res.status, ...(await res.json()) };
  }

  const read = (path, token) => call('/v1/' + path, { token });
  const put = (token, body) => call('/v1/ledger', { method: 'PUT', token, body });
  async function register(label) {
    return call('/v1/auth/register', { body: {
      email: label + '@example.test', name: label, password: 'fixture-only-pass',
    } });
  }

  try {
    await start();
    const a = await register('a');
    const b = await register('b');
    const aToken = a.accessToken;
    const bToken = b.accessToken;
    assert.equal(a.status, 201);
    assert.equal(b.status, 201);
    assert.equal((await read('ledger')).status, 401);
    assert.equal((await put(null, operation(0, 'same'))).status, 401);
    assert.equal((await read('ledger', bToken)).revision, 0);
    assert.deepEqual(await put(aToken, operation(0, 'same')), { status: 200, revision: 1 });
    assert.deepEqual(await put(aToken, operation(0, 'same')), { status: 200, revision: 1 });
    assert.equal((await put(aToken, operation(0, 'stale'))).error, 'revision_conflict');
    assert.deepEqual(await read('wallet', aToken), { status: 200, revision: 1, balance: 2000000, total: 6000000 });
    assert.equal((await read('jars/2', aToken)).jar.balance, 4000000);
    assert.equal((await read('jars', bToken)).jars.length, 0);
    assert.equal((await read('jars/2', bToken)).status, 404);
    assert.equal((await read('transactions', bToken)).transactions.length, 0);
    assert.equal((await put(bToken, { ...operation(0, 'same'), ownerId: a.user.id })).status, 400);
    assert.equal((await read('wallet', bToken)).balance, 0);

    const invalid = (entry) => ({ ...starting, ledger_events: [...starting.ledger_events, entry] });
    assert.equal((await put(aToken, operation(1, 'overdraw', invalid(event(3, 'SPEND', 1, null, 2000001))))).status, 422);
    assert.equal((await put(aToken, operation(1, 'duplicate', invalid(event(3, 'SPEND', 1, null, 10, {
      requestId: starting.ledger_events[0].requestId,
    }))))).status, 422);
    const changed = structuredClone(starting);
    changed.ledger_events[0].amount += 1000;
    assert.equal((await put(aToken, operation(1, 'history', changed))).error, 'immutable_ledger');
    const next = invalid(event(3, 'REVERSAL', 2, 1, 4000000, {
      reversalOf: starting.ledger_events[1].eventId, requestId: null, reversalReason: 'Góp nhầm',
    }));
    const concurrent = invalid(event(3, 'SPEND', 1, null, 200000));
    const results = await Promise.all([put(aToken, operation(1, 'new-a', next)),
      put(aToken, operation(1, 'new-b', concurrent))]);
    assert.deepEqual(results.map((result) => result.status).sort(), [200, 409]);
    assert.equal((await put(aToken, operation(0, 'same', next))).error, 'operation_reused');

    await stop();
    await start();
    assert.deepEqual(await put(aToken, operation(0, 'same')), { status: 200, revision: 1 });
    assert.equal((await read('ledger', aToken)).revision, 2);
    assert.equal((await read('transactions', aToken)).transactions.length, 3);
    assert.equal((await put(bToken, operation(0, 'same'))).revision, 1);
    assert.equal((await read('ledger', aToken)).revision, 2);
    await call('/v1/auth/logout', { body: { refreshToken: a.refreshToken } });
    assert.equal((await read('wallet', aToken)).status, 401);
  } finally {
    if (server) await stop();
    await rm(dir, { recursive: true, force: true });
  }
});
