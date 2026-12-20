import { randomUUID } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { AccessToken, RoomServiceClient, TrackSource } from 'livekit-server-sdk';

const invitationMs = 45_000;
const callMs = 2 * 60 * 60_000;
const uidPattern = /^[a-zA-Z0-9-]{1,128}$/;
const idPattern = /^[a-f0-9-]{36}$/;
const closed = new Set(['declined', 'ended', 'expired']);

function writeCallEvent(transaction, thread, id, call, event, now, actor) {
  const label = call.mode === 'video' ? 'Görüntülü arama' : 'Sesli arama';
  const seconds = Math.max(0, Math.floor((now - (call.acceptedAt ?? now)) / 1000));
  const duration = [
    Math.floor(seconds / 60),
    String(seconds % 60).padStart(2, '0'),
  ].join(':');
  const text = event === 'ended' ? `${label} sona erdi · ${duration}`
    : event === 'missed' ? `Cevapsız ${label.toLocaleLowerCase('tr')}`
    : `${label} başladı`;
  transaction.create(thread.collection('messages').doc(`call_${id}_${event === 'missed' ? `missed_${call.mode}` : event}`), {
    senderUid: actor,
    recipientUid: actor === call.caller ? call.callee : call.caller,
    text,
    callEvent: event === 'missed' ? `missed_${call.mode}` : event,
    createdAt: FieldValue.serverTimestamp(),
  });
}

const videoCallBody = new Map([
  ['tr', 'Gelen görüntülü arama'],
  ['en', 'Incoming video call'],
  ['de', 'Eingehender Videoanruf'],
  ['fr', 'Appel vidéo entrant'],
  ['es', 'Videollamada entrante'],
  ['ar', 'مكالمة فيديو واردة'],
  ['ru', 'Входящий видеозвонок'],
]);

const voiceCallBody = new Map([
  ['tr', 'Gelen sesli arama'],
  ['en', 'Incoming voice call'],
  ['de', 'Eingehender Sprachanruf'],
  ['fr', 'Appel vocal entrant'],
  ['es', 'Llamada de voz entrante'],
  ['ar', 'مكالمة صوتية واردة'],
  ['ru', 'Входящий аудиозвонок'],
]);

export function chatCalls(db, messaging, installations, env = process.env) {
  const url = env.CHATMIU_CHAT_LIVEKIT_URL;
  const key = env.CHATMIU_CHAT_LIVEKIT_API_KEY;
  const secret = env.CHATMIU_CHAT_LIVEKIT_API_SECRET;
  const configured = url?.startsWith('wss://') && key && secret;
  const rooms = configured ? new RoomServiceClient(url.replace(/^wss:/, 'https:'), key, secret) : null;
  const calls = db.collection('chatmiuDirectCalls');
  const locks = db.collection('chatmiuDirectCallLocks');
  const pending = db.collection('chatmiuPendingCallInvites');
  let sweeping = false;

  async function expireInvite(transaction, ref, call, now) {
    const thread = await allowed(transaction, call.caller, call.callee);
    transaction.update(ref, { state: 'expired' });
    transaction.delete(pending.doc(ref.id));
    if (thread) writeCallEvent(transaction, thread, ref.id, call, 'missed', now, call.caller);
  }

  async function sweepExpired() {
    if (sweeping) return;
    sweeping = true;
    try {
      const now = Date.now();
      const due = await pending.where('expiresAt', '<=', now).orderBy('expiresAt').limit(30).get();
      const results = await Promise.allSettled(due.docs.map(doc => db.runTransaction(async transaction => {
        const ref = calls.doc(doc.id);
        const call = (await transaction.get(ref)).data();
        if (call?.state === 'ringing' && call.expiresAt <= now) {
          await expireInvite(transaction, ref, call, now);
        } else if (call?.state !== 'ringing') {
          transaction.delete(doc.ref);
        }
      })));
      if (results.some(result => result.status === 'rejected')) {
        console.warn('Some expired chat invitations could not be recorded.');
      }
    } catch (error) {
      console.warn('Chat invitation sweep failed:', error?.code ?? 'unknown');
    } finally {
      sweeping = false;
    }
  }

  if (configured) {
    void sweepExpired();
    setInterval(() => void sweepExpired(), 15_000).unref();
  }

  async function allowed(transaction, caller, callee) {
    const members = [caller, callee].sort();
    const thread = db.doc(`demoChats/${members.join('_')}`);
    const [chat, callerModeration, calleeModeration, outgoing, incoming] =
      await transaction.getAll(
        thread,
        db.doc(`accountModeration/${caller}`),
        db.doc(`accountModeration/${callee}`),
        db.doc(`demoChatBlocks/${caller}/peers/${callee}`),
        db.doc(`demoChatBlocks/${callee}/peers/${caller}`),
      );
    const stored = chat.get('members');
    if (!Array.isArray(stored) || stored.length !== 2 ||
        !stored.every((member, index) => member === members[index]) ||
        callerModeration.get('suspended') === true || calleeModeration.get('suspended') === true ||
        outgoing.exists || incoming.exists) return null;
    return thread;
  }

  function stateOf(call, now) {
    if (!closed.has(call.state) && call.expiresAt <= now) return 'expired';
    return call.state;
  }

  function details(id, call, state, viewer) {
    const peer = viewer === call.caller ? call.callee : call.caller;
    return { id, mode: call.mode, state, expiresAt: call.expiresAt, peer };
  }

  async function start(uid, { peer, mode, device }) {
    if (typeof peer !== 'string' || !uidPattern.test(peer) ||
        peer === uid || peer === 'chatmiu_system' || !['audio', 'video'].includes(mode)) return 400;
    const now = Date.now();
    const ref = calls.doc(randomUUID());
    const callerLock = locks.doc(uid);
    const calleeLock = locks.doc(peer);
    const call = { caller: uid, callee: peer, callerDevice: device, mode, state: 'ringing', expiresAt: now + invitationMs };
    const result = await db.runTransaction(async transaction => {
      const thread = await allowed(transaction, uid, peer);
      if (!thread) return 403;
      const messages = await transaction.get(thread.collection('messages').limit(10));
      if (messages.size < 10) return { status: 412, count: messages.size };
      const existing = await transaction.getAll(callerLock, calleeLock);
      if (existing.some(lock => lock.get('expiresAt') > now) ||
          existing[0].get('nextInviteAt') > now) return 409;
      transaction.create(ref, call);
      transaction.create(pending.doc(ref.id), { expiresAt: call.expiresAt });
      for (const lock of [callerLock, calleeLock]) {
        transaction.set(lock, {
          callId: ref.id,
          expiresAt: call.expiresAt,
          ...(lock === callerLock ? { nextInviteAt: now + 20_000 } : {}),
        }, { merge: true });
      }
      return { status: 201, ...details(ref.id, call, call.state, uid) };
    });
    if (result.status === 201) {
      try {
        const devices = await installations.where('uid', '==', peer).limit(50).get();
        const byToken = new Map();
        for (const device of devices.docs) {
          const token = device.get('token');
          if (typeof token === 'string' && !byToken.has(token)) {
            byToken.set(token, device.get('language'));
          }
        }
        if (byToken.size > 0) {
          const bodies = mode === 'video' ? videoCallBody : voiceCallBody;
          await messaging.sendEach([...byToken].map(([token, language]) => ({
            token,
            notification: { title: 'Chatmiu', body: bodies.get(language) ?? bodies.get('tr') },
            data: { destination: 'chat_call', callId: ref.id },
            android: {
              priority: 'high',
              ttl: invitationMs,
              notification: { channelId: 'chatmiu_chat_calls', tag: ref.id, defaultSound: true },
            },
          })));
        }
      } catch (error) {
        console.warn('Chat call notification dispatch failed:', error?.code ?? 'unknown');
      }
    }
    return result;
  }

  return async (uid, { action, id, peer, mode, device }) => {
    if (!configured) return 503;
    if (typeof device !== 'string' || !/^[a-f0-9]{32}$/.test(device)) return 400;
    if (action === 'start') return start(uid, { peer, mode, device });
    if (typeof id !== 'string' || !idPattern.test(id) ||
        !['status', 'accept', 'decline', 'end', 'token'].includes(action)) return 400;
    const ref = calls.doc(id);
    const result = await db.runTransaction(async transaction => {
      const call = (await transaction.get(ref)).data();
      if (!call || (uid !== call.caller && uid !== call.callee)) return 404;
      const now = Date.now();
      const state = stateOf(call, now);
      if (closed.has(state)) {
        if (state === 'expired' && call.state === 'ringing') {
          await expireInvite(transaction, ref, call, now);
        }
        return { status: 200, ...details(id, call, state, uid) };
      }
      const thread = await allowed(transaction, call.caller, call.callee);
      if (!thread) return 403;
      const sessionDevice = uid === call.caller ? call.callerDevice : call.calleeDevice;
      if (action === 'status') {
        if (state === 'accepted' && sessionDevice !== device) return 409;
        return { status: 200, ...details(id, call, state, uid) };
      }
      if ((uid === call.caller || state === 'accepted') && sessionDevice !== device) return 403;
      if (action === 'token') {
        return state === 'accepted' ? { status: 200, mode: call.mode } : 409;
      }
      if (action !== 'end' && uid !== call.callee) return 403;
      if (action !== 'end' && state !== 'ringing') return 409;
      const nextState = action === 'accept' ? 'accepted' : action === 'decline' ? 'declined' : 'ended';
      const expiresAt = action === 'accept' ? now + callMs : now;
      const lockRefs = [locks.doc(call.caller), locks.doc(call.callee)];
      const snapshots = await transaction.getAll(...lockRefs);
      transaction.update(ref, {
        state: nextState,
        expiresAt,
        ...(action === 'accept' ? { calleeDevice: device, acceptedAt: now } : {}),
      });
      if (state === 'ringing') transaction.delete(pending.doc(id));
      if (nextState === 'accepted') {
        writeCallEvent(transaction, thread, id, call, 'started', now, uid);
      } else if (nextState === 'ended' && state === 'accepted') {
        writeCallEvent(transaction, thread, id, call, 'ended', now, uid);
      } else if (nextState === 'ended' && uid === call.caller && state === 'ringing') {
        writeCallEvent(transaction, thread, id, call, 'missed', now, uid);
      }
      for (const lock of snapshots) {
        if (lock.get('callId') === id) transaction.update(lock.ref, { expiresAt });
      }
      return {
        status: 200,
        ...details(id, { ...call, expiresAt }, nextState, uid),
        closeRoom: state === 'accepted' && nextState === 'ended',
      };
    });
    if (result.closeRoom) {
      await rooms.deleteRoom(`chatmiu-chat-${id}`).catch(() => {});
    }
    if (action !== 'token' || result.status !== 200 || result.state) return result;
    const trackSources = result.mode === 'video'
      ? [TrackSource.MICROPHONE, TrackSource.CAMERA]
      : [TrackSource.MICROPHONE];
    const access = new AccessToken(key, secret, { identity: uid, ttl: '30s' });
    access.addGrant({
      roomJoin: true,
      room: `chatmiu-chat-${id}`,
      canSubscribe: true,
      canPublish: true,
      canPublishData: false,
      canPublishSources: trackSources,
    });
    return { status: 200, url, token: await access.toJwt() };
  };
}
