import { createHash, randomBytes, randomUUID } from 'node:crypto';

const failure = (status, message) => Object.assign(new Error(message), { status });
const validAmount = (value) => Number.isSafeInteger(value) && value > 0 && value <= 999_999_999_999;
const operationKey = /^[A-Za-z0-9_=-]{8,96}$/;
const id = /^[a-f0-9-]{36}$/;

export function createGroups(db, books, now) {
  db.exec(`
    CREATE TABLE IF NOT EXISTS group_jars (
      id TEXT PRIMARY KEY, owner TEXT NOT NULL REFERENCES users(id),
      name TEXT NOT NULL, goal INTEGER NOT NULL, invitation TEXT NOT NULL UNIQUE
    );
    CREATE TABLE IF NOT EXISTS group_members (
      group_id TEXT NOT NULL REFERENCES group_jars(id), user_id TEXT NOT NULL REFERENCES users(id),
      PRIMARY KEY(group_id, user_id)
    );
    CREATE TABLE IF NOT EXISTS group_events (
      seq INTEGER PRIMARY KEY, group_id TEXT NOT NULL REFERENCES group_jars(id),
      user_id TEXT NOT NULL REFERENCES users(id), amount INTEGER NOT NULL,
      created_at INTEGER NOT NULL, kind TEXT NOT NULL CHECK (kind IN ('CONTRIBUTION','WITHDRAWAL'))
    );
    CREATE TABLE IF NOT EXISTS group_withdrawals (
      id TEXT PRIMARY KEY, group_id TEXT NOT NULL REFERENCES group_jars(id),
      user_id TEXT NOT NULL REFERENCES users(id), amount INTEGER NOT NULL,
      status TEXT NOT NULL CHECK (status IN ('PENDING','APPROVED','REJECTED'))
    );
    CREATE TABLE IF NOT EXISTS group_receipts (
      user_id TEXT NOT NULL REFERENCES users(id), command_id TEXT NOT NULL,
      checksum TEXT NOT NULL, result TEXT NOT NULL, PRIMARY KEY(user_id, command_id)
    );
    CREATE INDEX IF NOT EXISTS group_events_by_group ON group_events(group_id,seq);
    CREATE INDEX IF NOT EXISTS withdrawals_by_group ON group_withdrawals(group_id);
  `);

  const invite = () => randomBytes(12).toString('base64url');
  const one = db.prepare(`
    SELECT g.* FROM group_jars g JOIN group_members m ON g.id = m.group_id
    WHERE g.id = ? AND m.user_id = ?
  `);
  const byInvite = db.prepare('SELECT id FROM group_jars WHERE invitation = ?');
  const membership = db.prepare('INSERT OR IGNORE INTO group_members VALUES (?, ?)');
  const summaries = db.prepare(`
    SELECT g.id, g.name, g.goal, g.owner = ? AS is_owner
    FROM group_jars g JOIN group_members m ON g.id = m.group_id WHERE m.user_id = ? ORDER BY g.name, g.id
  `);
  const balance = db.prepare(`
    SELECT coalesce(sum(CASE WHEN kind = 'CONTRIBUTION' THEN amount ELSE -amount END), 0) AS value
    FROM group_events WHERE group_id = ?
  `);
  const members = db.prepare(`
    SELECT u.id, u.name FROM users u JOIN group_members m ON u.id = m.user_id
    WHERE m.group_id = ? ORDER BY u.name, u.id
  `);
  const events = db.prepare(`
    SELECT e.seq, e.kind, e.amount, e.created_at, u.name
    FROM group_events e JOIN users u ON e.user_id = u.id WHERE e.group_id = ? ORDER BY e.seq DESC LIMIT 100
  `);
  const requests = db.prepare(`
    SELECT r.id, r.user_id, r.amount, r.status, u.name FROM group_withdrawals r
    JOIN users u ON r.user_id = u.id WHERE r.group_id = ? ORDER BY r.rowid DESC LIMIT 100
  `);
  const withdrawal = db.prepare('SELECT * FROM group_withdrawals WHERE id = ? AND group_id = ?');
  const journal = db.prepare('INSERT INTO group_events(group_id,user_id,amount,created_at,kind) VALUES (?,?,?,?,?)');
  const seen = db.prepare('SELECT checksum,result FROM group_receipts WHERE user_id = ? AND command_id = ?');
  const mark = db.prepare('INSERT INTO group_receipts VALUES (?, ?, ?, ?)');
  const prefixed = (who, op) => 'group-' + createHash('sha256').update(who + ':' + op).digest('hex');

  function requireMember(group, user) {
    const jar = one.get(group, user);
    if (!jar) throw failure(404, 'group_not_found');
    return jar;
  }

  function get(user, path) {
    if (path === '/v1/groups') {
      return { groups: summaries.all(user,user).map((jar) => ({ ...jar, balance: balance.get(jar.id).value })) };
    }
    const group = path.split('/')[3];
    const jar = requireMember(group,user);
    const isOwner = jar.owner === user;
    return {
      id: jar.id, name: jar.name, goal: jar.goal, balance: balance.get(group).value,
      isOwner, invitation: isOwner ? jar.invitation : null,
      members: members.all(group).map((member) => ({ ...member, owner: member.id === jar.owner })),
      events: events.all(group),
      withdrawals: requests.all(group).filter((item) => isOwner || item.user_id === user),
    };
  }

  function change(user, path, body) {
    if (!operationKey.test(body.operationId ?? '')) throw failure(400, 'invalid_group_request');
    const pieces = path.split('/');
    const group = pieces[3];
    const action = pieces[4];
    const isRoot = path === '/v1/groups' || path === '/v1/groups/join';
    const checksum = createHash('sha256').update(JSON.stringify([path, body])).digest('hex');
    db.exec('BEGIN IMMEDIATE');
    try {
      const jar = isRoot ? null : requireMember(group,user);
      const saved = seen.get(user,body.operationId);
      if (saved) {
        if (saved.checksum !== checksum) throw failure(409,'operation_reused');
        const result = JSON.parse(saved.result);
        if (group === 'join') requireMember(result.id,user);
        db.exec('COMMIT');
        return result;
      }
      let result = {};
      if (path === '/v1/groups') {
        const name = typeof body.name === 'string' ? body.name.trim() : '';
        if (!name || [...name].length > 60 || !validAmount(body.goal)) throw failure(400,'invalid_group_request');
        const groupId = randomUUID();
        db.prepare('INSERT INTO group_jars VALUES (?, ?, ?, ?, ?)').run(groupId,user,name,body.goal,invite());
        membership.run(groupId,user);
        result = { id:groupId };
      } else if (path === '/v1/groups/join') {
        const jar = typeof body.code === 'string' && /^[A-Za-z0-9_-]{16}$/.test(body.code) ? byInvite.get(body.code) : null;
        if (!jar) throw failure(404,'invalid_invitation');
        const count = members.all(jar.id).length;
        if (!one.get(jar.id,user) && count >= 30) throw failure(409,'group_full');
        membership.run(jar.id,user);
        result = { id:jar.id };
      } else if (action === 'contribute') {
        if (!validAmount(body.amount) || !Number.isSafeInteger(body.baseRevision) || body.baseRevision < 0) {
          throw failure(400,'invalid_group_request');
        }
        if (!Number.isSafeInteger(balance.get(group).value + body.amount)) throw failure(422,'invalid_group_amount');
        const time = now();
        const revision = books.postGroupMovement(user, {
          baseRevision:body.baseRevision,type:'SPEND',amount:body.amount,
          requestId:prefixed(user,body.operationId),note:'Góp hũ nhóm: ' + jar.name,now:time,
        });
        journal.run(group,user,body.amount,time,'CONTRIBUTION');
        result = { revision };
      } else if (action === 'withdrawals') {
        if (!validAmount(body.amount)) throw failure(400,'invalid_group_request');
        if (body.amount > balance.get(group).value) throw failure(409,'insufficient_group');
        const key = randomUUID();
        db.prepare("INSERT INTO group_withdrawals VALUES (?, ?, ?, ?, 'PENDING')").run(key,group,user,body.amount);
        result = { id:key };
      } else {
        if (jar.owner !== user) throw failure(403,'group_owner_required');
        if (action === 'revoke') {
          if (!id.test(body.member ?? '') || body.member === user) throw failure(400,'invalid_group_request');
          db.prepare('DELETE FROM group_members WHERE group_id = ? AND user_id = ?').run(group,body.member);
          db.prepare("UPDATE group_withdrawals SET status = 'REJECTED' WHERE group_id = ? AND user_id = ? AND status = 'PENDING'").run(group,body.member);
          db.prepare('UPDATE group_jars SET invitation = ? WHERE id = ?').run(invite(),group);
        } else if (action === 'review') {
          const pending = id.test(body.id ?? '') ? withdrawal.get(body.id,group) : null;
          if (!pending || pending.status !== 'PENDING') throw failure(409,'already_reviewed');
          if (typeof body.approve !== 'boolean') throw failure(400,'invalid_group_request');
          requireMember(group,pending.user_id);
          if (body.approve) {
            if (pending.amount > balance.get(group).value) throw failure(409,'insufficient_group');
            const time = now();
            books.postGroupMovement(pending.user_id, {
              type:'DEPOSIT',amount:pending.amount,requestId:prefixed(user,body.operationId),
              note:'Rút hũ nhóm: ' + jar.name,now:time,
            });
            journal.run(group,pending.user_id,pending.amount,time,'WITHDRAWAL');
          }
          db.prepare('UPDATE group_withdrawals SET status = ? WHERE id = ?').run(body.approve ? 'APPROVED' : 'REJECTED',pending.id);
        } else {
          throw failure(404,'not_found');
        }
      }
      mark.run(user,body.operationId,checksum,JSON.stringify(result));
      db.exec('COMMIT');
      return result;
    } catch (error) {
      db.exec('ROLLBACK');
      throw error;
    }
  }

  return { get, change };
}
