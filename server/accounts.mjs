import { createHash, createHmac, randomBytes, randomUUID, scrypt, timingSafeEqual } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import { createServer } from 'node:http';
import { dirname } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { pathToFileURL } from 'node:url';
import { promisify } from 'node:util';
import { createLedgerStore, ledgerLimit } from './financial_books.mjs';
import { createGroups } from './group_jars.mjs';

const derive = promisify(scrypt);
const minute = 60_000;
const sessionLife = 30 * 24 * 60 * minute;
const tokenLife = 15 * minute;
const jwtHeader = Buffer.from('{"alg":"HS256","typ":"JWT"}').toString('base64url');
const error = (status, code) => Object.assign(new Error(code), { status });
const digest = (value) => createHash('sha256').update(value).digest('hex');
const validName = (value) => typeof value === 'string' && value.trim().length >= 1 && value.trim().length <= 60;

async function input(request, limit = 4096) {
  if (request.headers['content-type']?.split(';')[0].trim() !== 'application/json') {
    throw error(415, 'invalid_content_type');
  }
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > limit) {
      // Stop accumulating but allow HTTP to deliver the 413 before closing.
      continue;
    }
    chunks.push(chunk);
  }
  if (size > limit) throw error(413, 'body_too_large');
  try {
    const data = JSON.parse(Buffer.concat(chunks));
    if (data && typeof data === 'object' && !Array.isArray(data)) return data;
  } catch { /* invalid JSON */ }
  throw error(400, 'invalid_input');
}

export function createAccountServer({ database, secret, now = Date.now }) {
  if (typeof secret !== 'string' || Buffer.byteLength(secret) < 32) {
    throw new Error('AUTH_JWT_SECRET phải có ít nhất 32 byte, tạo ngẫu nhiên.');
  }
  const db = new DatabaseSync(database);
  db.exec('PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 5000; PRAGMA journal_mode = WAL;');
  db.exec(`
    CREATE TABLE IF NOT EXISTS users (
      id TEXT PRIMARY KEY,
      email TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      salt TEXT NOT NULL,
      password_hash TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS sessions (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL REFERENCES users(id),
      refresh_hash TEXT NOT NULL UNIQUE,
      expires_at INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS session_expiry ON sessions(expires_at);
  `);
  const byEmail = db.prepare('SELECT * FROM users WHERE email = ?');
  const profile = db.prepare('SELECT id, email, name FROM users WHERE id = ?');
  const findSession = db.prepare('SELECT * FROM sessions WHERE id = ?');
  const findRefresh = db.prepare('SELECT * FROM sessions WHERE refresh_hash = ?');
  const createUser = db.prepare('INSERT INTO users (id, email, name, salt, password_hash) VALUES (?, ?, ?, ?, ?)');
  const createSession = db.prepare('INSERT INTO sessions (id, user_id, refresh_hash, expires_at) VALUES (?, ?, ?, ?)');
  const dropSession = db.prepare('DELETE FROM sessions WHERE id = ?');
  const expire = db.prepare('DELETE FROM sessions WHERE expires_at <= ?');
  const updateName = db.prepare('UPDATE users SET name = ? WHERE id = ?');
  const books = createLedgerStore(db);
  const groups = createGroups(db, books, now);
  const mac = (value) => createHmac('sha256', secret).update(value).digest();
  let windowStart = 0;
  let calls = new Map();
  let activePasswordChecks = 0;
  const saltForMissingUser = randomBytes(16).toString('hex');

  function token(session) {
    const exp = Math.floor(Math.min(now() + tokenLife, session.expires_at) / 1000);
    const claims = Buffer.from(JSON.stringify({
      sub: session.user_id, sid: session.id, iss: 'hu-tiet-kiem', aud: 'hu-tiet-kiem-app', exp,
    })).toString('base64url');
    const value = jwtHeader + '.' + claims;
    return value + '.' + mac(value).toString('base64url');
  }

  function reply(session, refreshToken) {
    return { user: profile.get(session.user_id), accessToken: token(session), refreshToken, expiresAt: session.expires_at };
  }

  function startSession(userId) {
    expire.run(now());
    const refreshToken = randomBytes(32).toString('base64url');
    const session = { id: randomUUID(), user_id: userId, expires_at: now() + sessionLife };
    createSession.run(session.id, userId, digest(refreshToken), session.expires_at);
    return reply(session, refreshToken);
  }

  function authenticate(request) {
    const bearer = /^Bearer ([a-zA-Z0-9_.-]{1,2048})$/.exec(request.headers.authorization ?? '')?.[1];
    if (!bearer) throw error(401, 'session_required');
    try {
      const [header, body, sig, ...extra] = bearer.split('.');
      if (header !== jwtHeader || !body || !sig || extra.length) throw new Error();
      const proof = Buffer.from(sig, 'base64url');
      const expected = mac(header + '.' + body);
      if (proof.toString('base64url') !== sig || proof.length !== expected.length ||
          !timingSafeEqual(proof, expected)) throw new Error();
      const claims = JSON.parse(Buffer.from(body, 'base64url'));
      if (claims.iss !== 'hu-tiet-kiem' || claims.aud !== 'hu-tiet-kiem-app' ||
          !Number.isSafeInteger(claims.exp) || claims.exp * 1000 <= now()) throw new Error();
      const session = findSession.get(claims.sid);
      if (session?.user_id !== claims.sub || session.expires_at <= now()) throw new Error();
      return session.user_id;
    } catch {
      throw error(401, 'invalid_session');
    }
  }

  async function passwordFlow(request, register) {
    const data = await input(request);
    const email = typeof data.email === 'string' ? data.email.trim().toLowerCase() : '';
    const password = data.password;
    if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/u.test(email) ||
        typeof password !== 'string' || password.length < 8 || Buffer.byteLength(password) > 128 ||
        (register && !validName(data.name))) throw error(400, 'invalid_credentials');
    if (activePasswordChecks >= 8) throw error(429, 'try_later');
    if (now() - windowStart >= minute) {
      windowStart = now();
      calls = new Map();
    }
    const address = request.socket.remoteAddress;
    const count = calls.get(address) ?? 0;
    if (count >= 30 || (!calls.has(address) && calls.size >= 1024)) throw error(429, 'try_later');
    calls.set(address, count + 1);
    const existing = byEmail.get(email);
    if (register && existing) throw error(409, 'email_in_use');
    const salt = register ? randomBytes(16).toString('hex') : existing?.salt ?? saltForMissingUser;
    activePasswordChecks++;
    let hash;
    try {
      hash = await derive(password, salt, 64);
    } finally {
      activePasswordChecks--;
    }
    if (register) {
      const id = randomUUID();
      // The unique key is checked again after asynchronous password derivation.
      if (byEmail.get(email)) throw error(409, 'email_in_use');
      db.exec('BEGIN IMMEDIATE');
      try {
        createUser.run(id, email, data.name.trim(), salt, hash.toString('hex'));
        const result = startSession(id);
        db.exec('COMMIT');
        return result;
      } catch (cause) {
        db.exec('ROLLBACK');
        if (byEmail.get(email)) throw error(409, 'email_in_use');
        throw cause;
      }
    }
    const expected = existing ? Buffer.from(existing.password_hash, 'hex') : Buffer.alloc(64);
    if (!timingSafeEqual(hash, expected) || !existing) throw error(401, 'incorrect_credentials');
    return startSession(existing.id);
  }

  const server = createServer({ requestTimeout: 10000, headersTimeout: 5000 }, async (request, response) => {
    function send(status, body) {
      response.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      response.end(JSON.stringify(body));
    }
    try {
      const route = request.method + ' ' + request.url;
      switch (route) {
        case 'GET /health':
          return send(200, { ok: true });
        case 'GET /v1/ledger':
        case 'GET /v2/ledger':
          return send(200, books.forClient(authenticate(request), request.url.startsWith('/v2') ? 2 : 1));
        case 'PUT /v1/ledger':
        case 'PUT /v2/ledger': {
          authenticate(request);
          const body = await input(request, ledgerLimit);
          return send(200, books.write(authenticate(request), body, request.url.startsWith('/v2') ? 2 : 1));
        }
        case 'GET /v1/wallet':
        case 'GET /v1/jars':
        case 'GET /v1/transactions':
          return send(200, books.project(authenticate(request), request.url));
        case 'POST /v1/auth/register':
        case 'POST /v1/auth/login':
          return send(route.endsWith('register') ? 201 : 200, await passwordFlow(request, route.endsWith('register')));
        case 'POST /v1/auth/refresh':
        case 'POST /v1/auth/logout': {
          const { refreshToken } = await input(request);
          const session = typeof refreshToken === 'string' && /^[\w-]{43}$/.test(refreshToken)
            ? findRefresh.get(digest(refreshToken)) : null;
          if (route.endsWith('logout')) {
            if (session) dropSession.run(session.id);
            return send(200, { ok: true });
          }
          if (!session || session.expires_at <= now()) throw error(401, 'invalid_session');
          return send(200, reply(session, refreshToken));
        }
      }
      if (request.method === 'GET' && /^\/v1\/jars\/[1-9]\d{0,15}$/.test(request.url)) {
        return send(200, books.project(authenticate(request), request.url));
      }
      if (request.method === 'GET' && /^\/v1\/groups(?:\/[a-f0-9-]{36})?$/.test(request.url)) {
        return send(200, groups.get(authenticate(request), request.url));
      }
      if (request.method === 'POST' &&
          /^\/v1\/groups(?:\/join|\/[a-f0-9-]{36}\/(?:contribute|withdrawals|review|revoke))?$/.test(request.url)) {
        authenticate(request);
        const groupInput = await input(request);
        return send(200, groups.change(authenticate(request), request.url, groupInput));
      }
      const match = /^\/v1\/profiles\/([0-9a-f-]{36})$/.exec(request.url);
      if (match && ['GET', 'PATCH'].includes(request.method)) {
        const owner = authenticate(request);
        if (owner !== match[1]) throw error(404, 'not_found');
        if (request.method === 'PATCH') {
          const data = await input(request);
          if (!validName(data.name) || Object.keys(data).length !== 1) throw error(400, 'invalid_input');
          // Recheck after reading the request body in case the session was revoked.
          updateName.run(data.name.trim(), authenticate(request));
        }
        return send(200, { user: profile.get(owner) });
      }
      return send(404, { error: 'not_found' });
    } catch (cause) {
      if (!cause.status) console.error('account service request failed', cause.code ?? cause.name);
      return send(cause.status ?? 500, { error: cause.status ? cause.message : 'service_error' });
    }
  });
  server.once('close', () => db.close());
  return server;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const database = process.env.AUTH_DB_PATH ?? 'build/accounts-dev.sqlite';
  mkdirSync(dirname(database), { recursive: true });
  const server = createAccountServer({
    database,
    secret: process.env.AUTH_JWT_SECRET,
  });
  const port = Number(process.env.AUTH_PORT ?? 8788);
  server.listen(port, '127.0.0.1', () => console.log('Account API listening on port ' + port));
}
