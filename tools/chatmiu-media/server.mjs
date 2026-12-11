import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { randomUUID } from 'node:crypto';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { AccessToken, RoomServiceClient, TrackSource } from 'livekit-server-sdk';
import { activeViewers, broadcastDetails, isolatedMedia } from './broadcast_policy.mjs';

export function broadcastService({ db, auth, apiUrl, clientUrl, key, secret, prefix = '' }) {
  const rtc = new RoomServiceClient(apiUrl.origin, key, secret);
  const sessions = db.collection('chatmiuBroadcastSessions');
  const live = db.collection('chatmiuLive');
  const permissions = db.collection('chatmiuCreatorEligibility');
  const uidPattern = /^[A-Za-z0-9]{1,128}$/;
  const roomPattern = /^[a-f0-9-]{36}$/;
  const grace = 30_000;
  const memberRef = (room, uid) => db.doc(`chatmiuBroadcastMembers/${room}/users/${uid}`);

  async function roomMember(room, uid) {
    const [listing, membership] = await db.getAll(live.doc(room), memberRef(room, uid));
    const host = listing.get('hostUid');
    const confirmed = listing.get('confirmedAt')?.toMillis() ?? 0;
    if (!host || confirmed + grace <= Date.now() ||
        (membership.get('expiresAt')?.toMillis() ?? 0) <= Date.now() ||
        membership.get('blocked') === true || !await verifiedAdult(host) || await suspended(host) || await blocked(host, uid)) {
      return null;
    }
    return host;
  }

  async function verifiedAdult(uid) {
    return (await permissions.doc(uid).get()).get('adultVerified') === true;
  }

  async function suspended(uid) {
    return (await db.doc(`accountModeration/${uid}`).get()).get('suspended') === true;
  }

  async function blocked(first, second) {
    const pair = await db.getAll(
      db.doc(`demoChatBlocks/${first}/peers/${second}`),
      db.doc(`demoChatBlocks/${second}/peers/${first}`),
    );
    return pair.some((doc) => doc.exists);
  }

  async function creator(uid) {
    const eligibility = (await permissions.doc(uid).get()).data();
    if (eligibility?.adultVerified !== true) return null;
    const hostName = typeof eligibility.hostName === 'string' ? eligibility.hostName.trim() : '';
    const country = eligibility.countryCode;
    return {
      hostName: hostName.slice(0, 80) || 'Yayıncı',
      ...(typeof country === 'string' && /^[A-Z]{2}$/.test(country) ? { country } : {}),
      ...(typeof eligibility.photoUrl === 'string' &&
          eligibility.photoUrl.startsWith('https://') ? { photoUrl: eligibility.photoUrl } : {}),
    };
  }

  async function reserve(uid, profile) {
    const lock = db.doc(`chatmiuHostSessions/${uid}`);
    return db.runTransaction(async (transaction) => {
      const current = (await transaction.get(lock)).get('room');
      if (current) return current;
      const id = randomUUID();
      transaction.create(sessions.doc(id), {
        hostUid: uid, profile, createdAt: FieldValue.serverTimestamp(), ended: false,
      });
      transaction.set(lock, { room: id });
      return id;
    });
  }

  async function finish(reference, hostUid) {
    const lock = db.doc(`chatmiuHostSessions/${hostUid}`);
    await db.runTransaction(async (transaction) => {
      const current = await transaction.get(reference);
      const lockRecord = await transaction.get(lock);
      if (!current.exists || current.get('ended') === true) return;
      const listing = await transaction.get(live.doc(reference.id));
      transaction.update(reference, { ended: true });
      transaction.delete(listing.ref);
      if (lockRecord.get('room') === reference.id) transaction.delete(lock);
      if (current.get('startedAt') || listing.exists) {
        transaction.set(
          db.doc(`chatmiuBroadcastHistory/${hostUid}/entries/${reference.id}`), {
            title: current.get('profile.title') ?? current.get('profile.hostName'),
            createdAt: current.get('startedAt') ?? current.get('createdAt'),
            endedAt: FieldValue.serverTimestamp(),
          },
        );
      }
    });
  }

  let refreshing = false;
  async function refresh() {
    if (refreshing) return;
    refreshing = true;
    try {
      const active = await sessions.where('ended', '==', false).get();
      if (active.empty) return;
      const rooms = new Set((await rtc.listRooms(active.docs.map((doc) => doc.id)))
        .map((room) => room.name));
      for (const session of active.docs) {
        const { hostUid, profile, createdAt, startedAt, lastSeenAt } = session.data();
        if (await suspended(hostUid) || !await creator(hostUid)) {
          await finish(session.ref, hostUid);
          if (rooms.has(session.id)) await rtc.deleteRoom(session.id);
          continue;
        }
        const participants = rooms.has(session.id) ? await rtc.listParticipants(session.id) : [];
        const host = participants.find((item) => item.identity === hostUid && item.state === 2);
        if (!host) {
          if (Date.now() - (lastSeenAt ?? createdAt).toMillis() >= grace) {
            await finish(session.ref, hostUid);
            if (rooms.has(session.id)) await rtc.deleteRoom(session.id);
          }
          continue;
        }
        const connected = [hostUid];
        const viewerCount = await activeViewers(participants, hostUid, async (uid) => {
          if (await suspended(uid) || !await verifiedAdult(uid) || await blocked(hostUid, uid) ||
              (await memberRef(session.id, uid).get()).get('blocked') === true) {
            await memberRef(session.id, uid).set({ expiresAt: Timestamp.fromMillis(0) }, { merge:true });
            await rtc.removeParticipant(session.id, uid);
            return false;
          }
          connected.push(uid);
          return true;
        });
        const publishing = host.tracks.some((track) => track.source === TrackSource.CAMERA && !track.muted);
        const visible = publishing || startedAt != null;
        if (visible) {
          const expiresAt = Timestamp.fromMillis(Date.now() + 15_000);
          // Merge to preserve a moderation decision made during the sweep.
          const writer = db.bulkWriter();
          const writes = connected.map(uid => writer.set(memberRef(session.id, uid), {expiresAt}, {merge:true}));
          await Promise.all([writer.close(), ...writes]);
        }
        const followerCount = visible ? (await db.collection('chatmiuFollows').doc(hostUid)
          .collection('followers').count().get()).data().count : 0;
        const level = followerCount >= 1000 ? 5 : followerCount >= 250 ? 4
          : followerCount >= 50 ? 3 : followerCount >= 10 ? 2 : 1;
        await db.runTransaction(async (transaction) => {
          const fresh = await transaction.get(session.ref);
          if (fresh.get('ended') !== false) return;
          transaction.update(session.ref, {
            lastSeenAt: FieldValue.serverTimestamp(),
            ...(publishing && !startedAt ? { startedAt: FieldValue.serverTimestamp() } : {}),
          });
          if (visible) {
            transaction.set(live.doc(session.id), {
              ...profile, hostUid, viewerCount, followerCount, level,
              startedAt: startedAt ?? FieldValue.serverTimestamp(),
              confirmedAt: FieldValue.serverTimestamp(),
            });
            transaction.set(db.doc(`chatmiuCreatorStats/${hostUid}`), { followerCount, level });
          } else {
            transaction.delete(live.doc(session.id));
          }
        });
      }
    } finally {
      refreshing = false;
    }
  }

  const reportReasons = new Set(['spam', 'harassment', 'inappropriateContent', 'fakeProfile', 'other']);

  async function reportBroadcast(uid, room, { reason, description, messageId }) {
    if (!reportReasons.has(reason) || typeof description !== 'string' || [...description].length > 500) {
      return null;
    }
    if (messageId != null && (typeof messageId !== 'string' || !/^[A-Za-z0-9]{20}$/.test(messageId))) return null;
    const report = db.doc(`chatmiuBroadcastReports/${room}_${uid}${messageId ? '_' + messageId : ''}`);
    return db.runTransaction(async (transaction) => {
      const [existing, broadcast] = await transaction.getAll(report, live.doc(room));
      if (existing.exists) return false;
      const host = broadcast.get('hostUid');
      if (!host || (!messageId && host === uid)) return null;
      const message = messageId ? (await transaction.get(live.doc(room).collection('comments').doc(messageId))).data() : null;
      if (messageId && (!message || message.authorUid === uid)) return null;
      transaction.create(report, {
        room, reporterUid: uid, hostUid: host, reason, description,
        status: 'pending', createdAt: FieldValue.serverTimestamp(),
        ...(message ? {messageId, subjectUid: message.authorUid, messageText: message.text} : {}),
      });
      return true;
    });
  }

  const yotiKey = process.env.CHATMIU_YOTI_API_KEY?.trim();
  const yotiSdk = process.env.CHATMIU_YOTI_SDK_ID?.trim();
  const yotiEnabled = prefix === '/broadcast' && Boolean(yotiKey && yotiSdk);
  const yotiOrigin = 'https://age.yoti.com';
  const yotiThreshold = 21;
  const yotiSessionPattern = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

  async function yotiRequest(path, payload) {
    const response = await fetch(yotiOrigin + '/api/v1/sessions' + path, {
      method: payload ? 'POST' : 'GET',
      headers: {
        Authorization: 'Bearer ' + yotiKey,
        'Yoti-SDK-Id': yotiSdk,
        'Content-Type': 'application/json',
      },
      body: payload ? JSON.stringify(payload) : undefined,
      redirect: 'error',
      signal: AbortSignal.timeout(7000),
    });
    if (!response.ok) throw new Error('Yoti request failed');
    return response.json();
  }

  function yotiView(id) {
    const url = new URL(yotiOrigin);
    url.search = new URLSearchParams({ sessionId: id, sdkId: yotiSdk, locale: 'tr' });
    return { status: 'pending', url: url.href };
  }

  async function ageVerification(path, uid, send) {
    if (await verifiedAdult(uid)) return send(200, { status: 'verified' });
    if (!yotiEnabled) return send(503, { code: 'age-verification-unavailable' });
    const ref = db.doc(`chatmiuAgeVerificationSessions/${uid}`);
    if (path === '/age/start') {
      const reference = randomUUID();
      const now = Date.now();
      const current = await db.runTransaction(async tx => {
        const state = (await tx.get(ref)).data();
        if (state?.expiresAt?.toMillis() > now) return state;
        tx.set(ref, { reference, expiresAt: Timestamp.fromMillis(now + 30_000) });
        return null;
      });
      if (current) {
        return current.id ? send(200, yotiView(current.id)) : send(429, { code: 'age-verification-busy' });
      }
      const session = await yotiRequest('', {
        type: 'OVER',
        ttl: 600,
        reference_id: reference,
        age_estimation: { allowed: true, threshold: yotiThreshold, level: 'PASSIVE' },
        digital_id: { allowed: false },
        doc_scan: { allowed: false },
        credit_card: { allowed: false },
        mobile: { allowed: false },
        biometric_consent_required: true,
      });
      const expiry = Date.parse(session.expires_at);
      if (!yotiSessionPattern.test(session.id) || !Number.isFinite(expiry) || expiry <= Date.now()) {
        throw new Error('Invalid Yoti session');
      }
      const saved = await db.runTransaction(async tx => {
        if ((await tx.get(ref)).get('reference') !== reference) return false;
        tx.set(ref, { reference, id: session.id, expiresAt: Timestamp.fromMillis(expiry) });
        return true;
      });
      return saved ? send(200, yotiView(session.id)) : send(429, { code: 'age-verification-busy' });
    }
    const state = (await ref.get()).data();
    if (!state?.id || state.expiresAt.toMillis() <= Date.now()) {
      return send(200, { status: 'expired' });
    }
    const result = await yotiRequest('/' + state.id + '/result');
    if (result.status === 'PENDING' || result.status === 'IN_PROGRESS') {
      return send(200, { status: 'pending' });
    }
    const passed = result.status === 'COMPLETE' &&
      result.id === state.id && result.reference_id === state.reference &&
      result.sdk_id === yotiSdk && result.type === 'OVER' &&
      result.method === 'AGE_ESTIMATION' &&
      result.age_estimation?.threshold === yotiThreshold;
    const applied = await db.runTransaction(async tx => {
      const latest = (await tx.get(ref)).data();
      if (latest?.id !== state.id || latest.expiresAt.toMillis() <= Date.now()) return false;
      if (passed) {
        tx.set(permissions.doc(uid), {
          adultVerified: true,
          ageVerifiedAt: FieldValue.serverTimestamp(),
          ageVerificationProvider: 'yoti',
        }, { merge: true });
      }
      tx.delete(ref);
      return passed;
    });
    return send(200, { status: applied ? 'verified' : 'unverified' });
  }

  const routes = new Set(['/token', '/end', '/report', '/moderate', '/age/start', '/age/status']);
  const handler = async (request, response) => {
    const path = request.url?.slice(prefix.length);
    const send = (status, result = {}) => {
      response.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      response.end(JSON.stringify(result));
    };
    const origin = request.headers.origin;
    if (origin) {
      if (!/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) return send(403);
      response.setHeader('Access-Control-Allow-Origin', origin);
      response.setHeader('Vary', 'Origin');
      response.setHeader('Access-Control-Allow-Headers', 'authorization, content-type');
      response.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
    }
    if (request.method === 'OPTIONS') return send(204);
    if (request.method !== 'POST' || !routes.has(path)) return send(404);
    try {
      const authorization = request.headers.authorization;
      if (!authorization?.startsWith('Bearer ')) return send(401);
      const token = await auth.verifyIdToken(authorization.slice(7), true).catch(() => null);
      if (!token || !uidPattern.test(token.uid)) return send(401);
      if (await suspended(token.uid)) return send(403);
      if (path === '/age/start' || path === '/age/status') {
        return await ageVerification(path, token.uid, send);
      }
      // Owners can still end a room if their age verification has been revoked.
      if (path !== '/end' && !await verifiedAdult(token.uid)) {
        return send(403, {code: 'adult-verification-required'});
      }
      let raw = '';
      for await (const chunk of request) {
        raw += chunk;
        if (raw.length > 2048) return send(413);
      }
      let payload;
      try { payload = JSON.parse(raw); } catch { return send(400); }
      const { role, room } = payload ?? {};
      if (room != null && (typeof room !== 'string' || !roomPattern.test(room))) return send(400);
      if (path === '/report') {
        if (!room) return send(400);
        if (!await roomMember(room, token.uid)) return send(403);
        const submitted = await reportBroadcast(token.uid, room, payload);
        return submitted == null ? send(403) : send(200, { submitted });
      }
      if (path === '/moderate') {
        const { target, action } = payload;
        if (!room || typeof target !== 'string' || !uidPattern.test(target) ||
            !['mute', 'unmute', 'block'].includes(action)) return send(400);
        const host = await roomMember(room, token.uid);
        if (!host || host === target || (host !== token.uid && token.admin !== true)) return send(403);
        const targetRef = memberRef(room, target);
        const recorded = await db.runTransaction(async transaction => {
          const [listing, member] = await transaction.getAll(live.doc(room), targetRef);
          if (!listing.exists || !member.exists) return false;
          transaction.set(targetRef, action === 'block'
            ? { blocked:true, expiresAt:Timestamp.fromMillis(0) }
            : { muted:action === 'mute' }, {merge:true});
          transaction.create(db.collection('chatmiuBroadcastModerationAudit').doc(), {
            room, target, actor:token.uid, action, createdAt:FieldValue.serverTimestamp(),
          });
          return true;
        });
        if (!recorded) return send(403);
        if (action === 'block') await rtc.removeParticipant(room, target).catch(() => {});
        return send(200);
      }
      if (path === '/end') {
        if (!room) return send(400);
        const reference = sessions.doc(room);
        if ((await reference.get()).get('hostUid') !== token.uid) return send(403);
        await finish(reference, token.uid);
        await rtc.deleteRoom(room).catch(() => {});
        return send(200);
      }
      let name = room;
      if (role === 'host') {
        const profile = await creator(token.uid);
        if (!profile) return send(403, { code: 'adult-verification-required' });
        const details = broadcastDetails(payload);
        if (!details) return send(400, { code: 'invalid-broadcast-details' });
        name = await reserve(token.uid, { ...profile, ...details });
        if (room && room !== name) return send(409);
      } else if (role === 'viewer' && room) {
        const listed = await live.doc(room).get();
        const host = listed.get('hostUid');
        const confirmedAt = listed.get('confirmedAt')?.toMillis();
        if (!host || !Number.isFinite(confirmedAt) || confirmedAt < Date.now() - grace ||
            host === token.uid || !await verifiedAdult(host) || await suspended(host) || await blocked(host, token.uid) ||
            (await memberRef(room, token.uid).get()).get('blocked') === true) return send(403);
      } else {
        return send(400);
      }
      const publishing = role === 'host';
      const access = new AccessToken(key, secret, { identity: token.uid, ttl: '2m' });
      access.addGrant({
        roomJoin: true, room: name, canPublish: publishing,
        canPublishSources: publishing ? [TrackSource.CAMERA, TrackSource.MICROPHONE] : [],
        canSubscribe: !publishing, canPublishData: false,
      });
      send(200, { room: name, url: clientUrl.origin, token: await access.toJwt() });
    } catch {
      send(503);
    }
  };

  const timer = setInterval(() => refresh().catch(error =>
    console.error('Canlı yayın rehberi güncellenemedi:', error.code ?? error.name)), 3500);
  timer.unref();
  return { handler, close: () => clearInterval(timer) };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const projectId = 'demo-sohbet-app';
  process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099';
  process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8081';
  const app = initializeApp({ projectId });
  const db = getFirestore(app);
  const auth = getAuth(app);
  const apiUrl = new URL(process.env.LIVEKIT_API_URL ?? '');
  const clientUrl = new URL(process.env.LIVEKIT_CLIENT_URL ?? '');
  const key = process.env.LIVEKIT_API_KEY;
  const secret = process.env.LIVEKIT_API_SECRET;
  if (process.env.CHATMIU_ISOLATED_BROADCASTS !== 'true' ||
      !key || !secret || !isolatedMedia(apiUrl, clientUrl)) {
    throw new Error('Yayın testi açık onay ve yerel LiveKit adresleri gerektirir.');
  }
  const broadcast = broadcastService({ db, auth, apiUrl, clientUrl, key, secret });
  const server = createServer(broadcast.handler);
  server.requestTimeout = 10_000;
  server.on('close', broadcast.close);
  server.listen(8780, '127.0.0.1', () => console.log('Chatmiu yerel medya servisi hazır.'));
}
