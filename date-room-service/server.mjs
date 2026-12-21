import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';
import { cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import pg from 'pg';

const { DATABASE_URL, FIREBASE_SERVICE_ACCOUNT_JSON, PORT = '10000' } = process.env;
if (!DATABASE_URL || !FIREBASE_SERVICE_ACCOUNT_JSON) {
  throw new Error('Configure the Date Room database and Firebase identity verifier.');
}
initializeApp({ credential: cert(JSON.parse(FIREBASE_SERVICE_ACCOUNT_JSON)) });
const pool = new pg.Pool({ connectionString: DATABASE_URL, max: 8 });
const cards = new Set(['Friendship', 'Love', 'Chat', 'Deep Talk', 'Pass the Time', 'Just for Fun']);
await pool.query(`
  CREATE TABLE IF NOT EXISTS rooms (
    id uuid PRIMARY KEY, card text NOT NULL, first_uid text NOT NULL,
    second_uid text NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),
    closed_at timestamptz
  );
  CREATE TABLE IF NOT EXISTS queue (
    uid text PRIMARY KEY, card text NOT NULL, expires_at timestamptz NOT NULL
  );
  CREATE TABLE IF NOT EXISTS blocks (
    uid text NOT NULL, peer text NOT NULL, PRIMARY KEY(uid, peer)
  );
  CREATE TABLE IF NOT EXISTS messages (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, room_id uuid NOT NULL REFERENCES rooms(id),
    uid text NOT NULL, body text NOT NULL, created_at timestamptz NOT NULL DEFAULT now()
  );
  CREATE INDEX IF NOT EXISTS messages_room_id ON messages(room_id, id);
`);

class RequestError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

async function readJson(request) {
  if (!request.headers['content-type']?.startsWith('application/json')) {
    throw new RequestError(415, 'json_required');
  }
  let size = 0;
  const chunks = [];
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 8192) throw new RequestError(413, 'body_too_large');
    chunks.push(chunk);
  }
  try {
    const value = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error();
    return value;
  } catch {
    throw new RequestError(400, 'invalid_json');
  }
}

async function transaction(action) {
  const db = await pool.connect();
  try {
    await db.query('BEGIN');
    // Serialize queue, membership, blocking and writes across service replicas.
    await db.query('SELECT pg_advisory_xact_lock(651298711)');
    const result = await action(db);
    await db.query('COMMIT');
    return result;
  } catch (error) {
    await db.query('ROLLBACK');
    throw error;
  } finally {
    db.release();
  }
}

async function join(uid, card) {
  if (!cards.has(card)) throw new RequestError(400, 'invalid_card');
  return transaction(async db => {
    await db.query('DELETE FROM queue WHERE expires_at <= now()');
    const existing = await db.query(
      `SELECT id, card FROM rooms WHERE closed_at IS NULL
       AND created_at > now() - interval '2 hours'
       AND (first_uid = $1 OR second_uid = $1) LIMIT 1`, [uid],
    );
    if (existing.rowCount) return { state: 'matched', room: existing.rows[0] };
    const peer = await db.query(
      `SELECT q.uid FROM queue q WHERE q.card = $1 AND q.uid <> $2
       AND NOT EXISTS (SELECT 1 FROM blocks b WHERE
         (b.uid = $2 AND b.peer = q.uid) OR (b.uid = q.uid AND b.peer = $2))
       ORDER BY random() LIMIT 1`, [card, uid],
    );
    if (!peer.rowCount) {
      await db.query(
        `INSERT INTO queue(uid, card, expires_at) VALUES ($1, $2, now() + interval '25 seconds')
         ON CONFLICT(uid) DO UPDATE SET card = EXCLUDED.card, expires_at = EXCLUDED.expires_at`,
        [uid, card],
      );
      return { state: 'waiting' };
    }
    const other = peer.rows[0].uid;
    const id = randomUUID();
    await db.query('INSERT INTO rooms(id, card, first_uid, second_uid) VALUES ($1, $2, $3, $4)',
      [id, card, uid, other]);
    await db.query('DELETE FROM queue WHERE uid IN ($1, $2)', [uid, other]);
    return { state: 'matched', room: { id, card } };
  });
}

async function roomAction(uid, roomId, action, method, body, url) {
  return transaction(async db => {
    const result = await db.query(
      `SELECT first_uid, second_uid, closed_at, created_at <= now() - interval '2 hours' AS expired
       FROM rooms WHERE id = $1 AND (first_uid = $2 OR second_uid = $2)`, [roomId, uid],
    );
    const room = result.rows[0];
    if (!room) throw new RequestError(404, 'room_not_found');
    if (action === 'leave' || action === 'block') {
      if (method !== 'POST') throw new RequestError(405, 'method_not_allowed');
      if (action === 'block') {
        const peer = uid === room.first_uid ? room.second_uid : room.first_uid;
        await db.query('INSERT INTO blocks(uid, peer) VALUES ($1, $2) ON CONFLICT DO NOTHING', [uid, peer]);
      }
      await db.query('UPDATE rooms SET closed_at = now() WHERE id = $1 AND closed_at IS NULL', [roomId]);
      return { state: 'closed' };
    }
    if (room.closed_at || room.expired) throw new RequestError(410, 'room_closed');
    if (method === 'GET') {
      const after = url.searchParams.get('after') ?? '0';
      if (!/^\d{1,18}$/.test(after)) throw new RequestError(400, 'invalid_cursor');
      const messages = await db.query(
        `SELECT id, body, created_at, uid = $3 AS mine FROM messages
         WHERE room_id = $1 AND id > $2 ORDER BY id LIMIT 100`, [roomId, after, uid],
      );
      return { messages: messages.rows };
    }
    if (method !== 'POST') throw new RequestError(405, 'method_not_allowed');
    const content = typeof body.text === 'string' ? body.text.trim() : '';
    if (!content || content.length > 500) throw new RequestError(400, 'invalid_message');
    const recent = await db.query(
      `SELECT count(*)::int AS count, coalesce(bool_or(body = $3), false) AS duplicate
       FROM messages WHERE room_id = $1 AND uid = $2 AND created_at > now() - interval '8 seconds'`,
      [roomId, uid, content],
    );
    if (recent.rows[0].count >= 4 || recent.rows[0].duplicate) {
      throw new RequestError(429, 'slow_down');
    }
    const message = await db.query(
      'INSERT INTO messages(room_id, uid, body) VALUES ($1, $2, $3) RETURNING id, body, created_at, true AS mine',
      [roomId, uid, content],
    );
    return { message: message.rows[0] };
  });
}

const server = createServer(async (request, response) => {
  response.setHeader('Content-Type', 'application/json; charset=utf-8');
  response.setHeader('Cache-Control', 'no-store');
  try {
    const url = new URL(request.url, 'http://localhost');
    const method = request.method;
    if (url.pathname === '/health' && method === 'GET') {
      await pool.query('SELECT 1');
      response.end(JSON.stringify({ status: 'ok' }));
      return;
    }
    const token = request.headers.authorization?.match(/^Bearer (\S+)$/)?.[1];
    if (!token) throw new RequestError(401, 'authentication_required');
    const identity = await getAuth().verifyIdToken(token, true).catch(() => null);
    if (!identity) throw new RequestError(401, 'invalid_identity');
    const uid = identity.uid;
    let result;
    if (url.pathname === '/queue' && method === 'POST') {
      result = await join(uid, (await readJson(request)).card);
    } else if (url.pathname === '/queue' && method === 'DELETE') {
      await transaction(db => db.query('DELETE FROM queue WHERE uid = $1', [uid]));
      result = { state: 'cancelled' };
    } else {
      const route = url.pathname.match(/^\/rooms\/([0-9a-f-]{36})\/(messages|leave|block)$/);
      if (!route || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(route[1])) {
        throw new RequestError(404, 'not_found');
      }
      const body = method === 'POST' && route[2] === 'messages' ? await readJson(request) : {};
      result = await roomAction(uid, route[1], route[2], method, body, url);
    }
    response.end(JSON.stringify(result));
  } catch (error) {
    response.statusCode = error instanceof RequestError ? error.status : 500;
    if (response.statusCode === 500) console.error('Date Room request failed', error.code ?? error.name);
    response.end(JSON.stringify({ error: response.statusCode === 500 ? 'internal_error' : error.message }));
  }
});
server.listen(Number(PORT), '0.0.0.0');
