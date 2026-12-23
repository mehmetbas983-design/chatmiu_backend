import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';
import { cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import {
  activeAdmission,
  admissionStatus,
  BillingError,
  billingConfigured,
  cancelAdmission,
  closePaidRoom,
  openAdmission,
  readPaidRoom,
  selectCard,
  settlePair,
} from './billing.mjs';

const { FIREBASE_SERVICE_ACCOUNT_JSON, PORT = '10000' } = process.env;
if (!FIREBASE_SERVICE_ACCOUNT_JSON) {
  throw new Error('Set FIREBASE_SERVICE_ACCOUNT_JSON for Date Room.');
}
initializeApp({ credential: cert(JSON.parse(FIREBASE_SERVICE_ACCOUNT_JSON)) });
const cards = new Set(['Friendship', 'Love', 'Chat', 'Deep Talk', 'Pass the Time', 'Just for Fun']);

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

const queue = new Map();
const paidQueue = new Map();
const rooms = new Map();
const memberships = new Map();
const blocks = new Map();
const roomLifetime = 2 * 60 * 60 * 1000;
let nextMessageId = 1;
let billingReady = false;

function closeRoom(room) {
  room.closed = true;
  for (const uid of room.members) {
    if (memberships.get(uid) === room.id) memberships.delete(uid);
  }
}

const cleanup = setInterval(() => {
  const now = Date.now();
  for (const pending of [queue, paidQueue]) {
    for (const [uid, entry] of pending) {
      if (entry.expiresAt <= now) pending.delete(uid);
    }
  }
  for (const [id, room] of rooms) {
    if (room.expiresAt <= now) {
      closeRoom(room);
      rooms.delete(id);
    }
  }
}, 30_000);
cleanup.unref();

async function declaredGender(identity, token) {
  const projectId = encodeURIComponent(identity.aud);
  const uid = encodeURIComponent(identity.uid);
  const profileUrl = `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/users/${uid}?mask.fieldPaths=declaredGender`;
  // The verified user's token keeps this read subject to the existing profile rules.
  const response = await fetch(profileUrl, {
    headers: { Authorization: `Bearer ${token}` },
    redirect: 'error',
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) {
    await response.body?.cancel();
    if (response.status === 404) throw new RequestError(403, 'gender_required');
    if (response.status === 401) throw new RequestError(401, 'invalid_identity');
    if (response.status === 403) throw new RequestError(403, 'profile_access_denied');
    throw new RequestError(503, 'profile_unavailable');
  }
  const profile = await response.json();
  const gender = profile.fields?.declaredGender?.stringValue;
  if (gender !== 'female' && gender !== 'male') {
    throw new RequestError(403, 'gender_required');
  }
  return gender;
}

function matchingPeers(pending, uid, card, gender, now) {
  const requiredGender = gender === 'female' ? 'male' : 'female';
  const peers = [];
  for (const [peer, entry] of pending) {
    if (entry.expiresAt <= now) {
      pending.delete(peer);
    } else if (uid !== peer && entry.card === card &&
        entry.gender === requiredGender &&
        !blocks.get(uid)?.has(peer) && !blocks.get(peer)?.has(uid)) {
      peers.push([peer, entry]);
    }
  }
  return peers;
}

function join(uid, card, gender) {
  if (!cards.has(card)) throw new RequestError(400, 'invalid_card');
  const now = Date.now();
  const existing = rooms.get(memberships.get(uid));
  if (existing && existing.expiresAt > now) {
    return { state: 'matched', room: { id: existing.id, card: existing.card } };
  }
  if (existing) closeRoom(existing);
  const peers = matchingPeers(queue, uid, card, gender, now);
  if (!peers.length) {
    queue.set(uid, { card, gender, expiresAt: now + 25_000 });
    return { state: 'waiting' };
  }
  const [peer] = peers[Math.floor(Math.random() * peers.length)];
  const id = randomUUID();
  rooms.set(id, { id, card, members: [uid, peer], expiresAt: now + roomLifetime, messages: [] });
  memberships.set(uid, id);
  memberships.set(peer, id);
  queue.delete(uid);
  queue.delete(peer);
  return { state: 'matched', room: { id, card } };
}

async function joinPaid(uid, admissionId, card, identity, token) {
  if (!cards.has(card)) throw new RequestError(400, 'invalid_card');
  const admission = await admissionStatus(uid, admissionId);
  if (admission.state === 'matched') {
    return { state: 'matched', room: { id: admission.roomId } };
  }
  if (admission.state !== 'reserved') throw new RequestError(409, 'admission_closed');

  const gender = await declaredGender(identity, token);
  const selection = await selectCard(uid, admissionId, card, gender);
  if (selection.state === 'matched') {
    return { state: 'matched', room: { id: selection.roomId } };
  }
  const now = Date.now();
  const peers = matchingPeers(paidQueue, uid, card, gender, now);
  if (peers.length) {
    const [peer, entry] = peers[Math.floor(Math.random() * peers.length)];
    const id = randomUUID();
    const room = { id, card, members: [uid, peer], expiresAt: now + roomLifetime, closed: false };
    const result = await settlePair(uid, admissionId, peer, entry.admissionId, room);
    if (result.own === 'matched') {
      if (result.roomId === id) {
        rooms.set(id, { ...room, paid: true, messages: [] });
      }
      if (paidQueue.get(peer) === entry) paidQueue.delete(peer);
      if (paidQueue.get(uid)?.admissionId === admissionId) paidQueue.delete(uid);
      return { state: 'matched', room: { id: result.roomId } };
    }
    if (result.own !== 'reserved') throw new RequestError(409, 'admission_closed');
    if (result.other !== 'reserved' && paidQueue.get(peer) === entry) {
      paidQueue.delete(peer);
    }
  }

  paidQueue.set(uid, { card, gender, admissionId, expiresAt: now + 25_000 });
  return { state: 'waiting' };
}

async function roomAction(uid, roomId, action, method, body, url) {
  let room = rooms.get(roomId);
  if (!room && billingConfigured) {
    const persisted = await readPaidRoom(roomId);
    if (persisted?.members.includes(uid)) {
      room = rooms.get(roomId) ?? { ...persisted, paid: true, messages: [] };
      rooms.set(roomId, room);
    }
  }
  if (!room?.members.includes(uid)) throw new RequestError(404, 'room_not_found');
  if (action === 'leave' || action === 'block') {
    if (method !== 'POST') throw new RequestError(405, 'method_not_allowed');
    if (action === 'block') {
      const peer = room.members.find(member => member !== uid);
      if (!blocks.has(uid)) blocks.set(uid, new Set());
      blocks.get(uid).add(peer);
    }
    if (room.paid) await closePaidRoom(roomId);
    closeRoom(room);
    return { state: 'closed' };
  }
  const now = Date.now();
  if (room.closed || room.expiresAt <= now) throw new RequestError(410, 'room_closed');
  if (action === 'typing') {
    if (method !== 'POST') throw new RequestError(405, 'method_not_allowed');
    if (typeof body.typing !== 'boolean') throw new RequestError(400, 'invalid_typing');
    room.typingUntil ??= new Map();
    if (body.typing) {
      room.typingUntil.set(uid, now + 5000);
    } else {
      room.typingUntil.delete(uid);
    }
    return { state: 'ok' };
  }
  const present = message => ({
    id: String(message.id), body: message.body, created_at: message.createdAt,
    mine: message.uid === uid,
  });
  if (method === 'GET') {
    const after = Number(url.searchParams.get('after') ?? '0');
    if (!Number.isSafeInteger(after) || after < 0) throw new RequestError(400, 'invalid_cursor');
    const peer = room.members.find(member => member !== uid);
    return {
      messages: room.messages.filter(message => message.id > after).slice(0, 100).map(present),
      peerTyping: (room.typingUntil?.get(peer) ?? 0) > now,
      ...(peer && room.revealAt <= now ? { peerUid: peer } : {}),
    };
  }
  if (method !== 'POST') throw new RequestError(405, 'method_not_allowed');
  const content = typeof body.text === 'string' ? body.text.trim() : '';
  if (!content || content.length > 500) throw new RequestError(400, 'invalid_message');
  const recent = room.messages.filter(message => message.uid === uid && now - message.time < 8000);
  if (recent.length >= 4 || recent.some(message => message.body === content)) {
    throw new RequestError(429, 'slow_down');
  }
  const message = { id: nextMessageId++, uid, body: content, time: now, createdAt: new Date(now).toISOString() };
  room.messages.push(message);
  room.typingUntil?.delete(uid);
  room.messageSenders ??= new Set();
  room.messageSenders.add(uid);
  if (room.revealAt === undefined && room.members.every(member => room.messageSenders.has(member))) {
    room.revealAt = now + 3 * 60_000;
  }
  if (room.messages.length > 500) room.messages.shift();
  return { message: present(message) };
}

const server = createServer(async (request, response) => {
  response.setHeader('Content-Type', 'application/json; charset=utf-8');
  response.setHeader('Cache-Control', 'no-store');
  try {
    const url = new URL(request.url, 'http://localhost');
    const method = request.method;
    if (url.pathname === '/health' && method === 'GET') {
      response.end(JSON.stringify({
        status: 'ok',
        matching: 'same-card-opposite-gender',
        profileLookup: 'authenticated-user',
        roomChat: 'typing-and-profile-reveal-v1',
        ...(billingReady ? { billing: 'admission-v1' } : {}),
      }));
      return;
    }
    const token = request.headers.authorization?.match(/^Bearer (\S+)$/)?.[1];
    if (!token) throw new RequestError(401, 'authentication_required');
    const identity = await getAuth().verifyIdToken(token, true).catch(() => null);
    if (!identity) throw new RequestError(401, 'invalid_identity');
    const uid = identity.uid;
    const admissionRoute = url.pathname.match(/^\/admissions\/([a-zA-Z0-9]{20})(\/queue)?$/);
    let result;
    if (url.pathname === '/admissions' && method === 'POST') {
      const { id } = await readJson(request);
      result = await openAdmission(uid, id);
    } else if (url.pathname === '/admissions/active' && method === 'GET') {
      result = await activeAdmission(uid);
    } else if (admissionRoute?.[2] && method === 'POST') {
      const { card } = await readJson(request);
      result = await joinPaid(uid, admissionRoute[1], card, identity, token);
    } else if (admissionRoute && !admissionRoute[2] && method === 'DELETE') {
      const id = admissionRoute[1];
      result = await cancelAdmission(uid, id);
      if (paidQueue.get(uid)?.admissionId === id) paidQueue.delete(uid);
    } else if (url.pathname === '/queue' && method === 'POST') {
      const { card } = await readJson(request);
      result = join(uid, card, await declaredGender(identity, token));
    } else if (url.pathname === '/queue' && method === 'DELETE') {
      queue.delete(uid);
      result = { state: 'cancelled' };
    } else {
      const route = url.pathname.match(/^\/rooms\/([0-9a-f-]{36})\/(messages|typing|leave|block)$/);
      if (!route || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(route[1])) {
        throw new RequestError(404, 'not_found');
      }
      const hasBody = route[2] === 'messages' || route[2] === 'typing';
      const body = method === 'POST' && hasBody ? await readJson(request) : {};
      result = await roomAction(uid, route[1], route[2], method, body, url);
    }
    response.end(JSON.stringify(result));
  } catch (error) {
    response.statusCode = error instanceof RequestError || error instanceof BillingError ? error.status : 500;
    if (response.statusCode === 500) console.error('Date Room request failed', error.code ?? error.name);
    response.end(JSON.stringify({ error: response.statusCode === 500 ? 'internal_error' : error.message }));
  }
});
server.listen(Number(PORT), '0.0.0.0');

async function checkBillingAccess() {
  if (!billingConfigured) return;
  try {
    await activeAdmission('date-room-billing-readiness');
    billingReady = true;
  } catch (error) {
    console.error('Date Room billing check failed', error.code ?? error.name);
    setTimeout(checkBillingAccess, 30_000).unref();
  }
}
void checkBillingAccess();
