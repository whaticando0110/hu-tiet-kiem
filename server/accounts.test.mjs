import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { createAccountServer } from './accounts.mjs';

test('private profiles, renewed access, durable sessions, revocation and password validation', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'savings-account-test-'));
  const database = join(dir, 'test.sqlite');
  const secret = 'development-test-signing-secret-not-used-in-app';
  let time = Date.now();
  let server;

  async function start() {
    server = createAccountServer({ database, secret, now: () => time });
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  }

  async function stop() {
    await new Promise((resolve) => server.close(resolve));
    server = null;
  }

  async function request(path, { body, access, method } = {}) {
    const response = await fetch('http://127.0.0.1:' + server.address().port + '/v1/' + path, {
      method: method ?? (body ? 'POST' : 'GET'),
      headers: {
        ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(access ? { Authorization: 'Bearer ' + access } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    return [response.status, await response.json()];
  }

  try {
    await start();
    const aInput = { email: 'a@example.test', name: 'Khách A', password: 'test-password-a' };
    const bInput = { email: 'b@example.test', name: 'Khách B', password: 'test-password-b' };
    const [created, a] = await request('auth/register', { body: aInput });
    const [createdB, b] = await request('auth/register', { body: bInput });
    assert.equal(created, 201);
    assert.equal(createdB, 201);
    assert.equal(a.user.email, aInput.email);
    assert.notEqual(a.user.id, b.user.id);
    assert.equal((await request('auth/register', { body: aInput }))[0], 409);
    assert.equal((await request('auth/login', { body: { ...aInput, password: 'wrong-password' } }))[0], 401);

    const privateA = 'profiles/' + a.user.id;
    assert.equal((await request(privateA))[0], 401);
    assert.equal((await request(privateA, { access: b.accessToken }))[0], 404);
    assert.equal((await request(privateA, { access: b.accessToken, method: 'PATCH', body: { name: 'Sửa chéo' } }))[0], 404);
    assert.equal((await request(privateA, { access: a.accessToken + 'x' }))[0], 401);
    assert.equal((await request(privateA, { access: a.accessToken, method: 'PATCH', body: { name: 'Tên mới' } }))[1].user.name, 'Tên mới');

    await stop();
    await start();
    time += 16 * 60_000;
    assert.equal((await request(privateA, { access: a.accessToken }))[0], 401);
    const authBody = { refreshToken: a.refreshToken };
    const [refreshed, renewed] = await request('auth/refresh', { body: authBody });
    assert.equal(refreshed, 200);
    assert.equal((await request(privateA, { access: renewed.accessToken }))[1].user.name, 'Tên mới');
    assert.equal((await request('auth/logout', { body: authBody }))[0], 200);
    assert.equal((await request('auth/refresh', { body: authBody }))[0], 401);
    assert.equal((await request(privateA, { access: renewed.accessToken }))[0], 401);
    assert.equal((await request('auth/login', { body: aInput }))[0], 200);
    time += 31 * 24 * 60 * 60_000;
    assert.equal((await request('auth/refresh', { body: { refreshToken: b.refreshToken } }))[0], 401);
  } finally {
    if (server) await stop();
    await rm(dir, { recursive: true, force: true });
  }
});
