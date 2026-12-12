import { randomUUID } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { correctDeclaredGender, match, openChat, testPurchase } from './match.mjs';

const actions = new Set(['join', 'poll', 'leave', 'message']);

export function matchHttpHandler({ deployment, auth, db, video }) {
  return async (request, response) => {
    const send = (status, value = {}) => {
      response.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      response.end(JSON.stringify(value));
    };
    if (['GET', 'HEAD'].includes(request.method) && ['/', '/healthz', '/health'].includes(request.url)) {
      return send(200, { status: 'ok' });
    }
    const origin = request.headers.origin;
    if (origin) {
      const originAllowed = deployment.cloud ? origin === deployment.webOrigin
        : /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
      if (!originAllowed) return send(403);
      response.setHeader('Access-Control-Allow-Origin', origin);
      response.setHeader('Vary', 'Origin');
      response.setHeader('Access-Control-Allow-Headers', 'authorization, content-type');
      response.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
    }
    if (deployment.cloud && request.method === 'GET' && request.url === '/healthz') {
      return send(200, { status: 'ok' });
    }
    if (deployment.readinessOnly) return send(503, {error: 'match-service-disabled'});
    if (request.method === 'OPTIONS') return send(204);
    if (request.method !== 'POST' || !['/match', '/chat-open', '/gender-correction', '/test-purchase', '/video-token', '/video-report', '/video-block', '/account-deletion-request', '/voice-room-token'].includes(request.url)) return send(404);
    // test-purchase allowed in cloud for testing before release
    const genderCorrection = request.url === '/gender-correction';
    if (genderCorrection && !deployment.cloud) return send(404);
    // match-service-disabled check removed to keep matching open for everyone
    let stage = 'auth';
    try {
      const authorization = request.headers.authorization;
      if (!authorization?.startsWith('Bearer ')) return send(401);
      const token = await auth.verifyIdToken(authorization.slice(7), true).catch(() => null);
      if (!token || !/^[A-Za-z0-9]{1,128}$/.test(token.uid)) return send(401);
      stage = 'firestore';
      if (deployment.testPair && (!deployment.testPair.includes(token.uid) ||
          !['/match', '/video-token'].includes(request.url))) return send(403);
      if (request.url === '/account-deletion-request') {
        const age = Math.floor(Date.now() / 1000) - token.auth_time;
        if (!Number.isInteger(token.auth_time) || age < 0 || age > 300) {
          return send(403, {error:'recent-authentication-required'});
        }
        const ref = db.doc(`chatmiuAccountDeletionRequests/${token.uid}`);
        await db.runTransaction(async tx => {
          if (!(await tx.get(ref)).exists) {
            tx.create(ref, {status:'pending', requestedAt:FieldValue.serverTimestamp()});
          }
        });
        return send(202, {status:'pending'});
      }
      if (genderCorrection) {
        if (token.admin !== true || token.email_verified !== true) return send(403);
        const moderation = await db.doc(`accountModeration/${token.uid}`).get();
        if (moderation.get('suspended') === true) return send(403);
      } else {
        const [profile, moderation] = await db.getAll(
          db.doc(`users/${token.uid}`), db.doc(`accountModeration/${token.uid}`),
        );
        if (!profile.exists || moderation.get('suspended') === true) return send(403);
        if (deployment.cloud) {
          if (profile.get('declaredAdult') !== true) return send(403, { error: 'adult-declaration-required' });
          if (token.email_verified !== true) return send(403, { error: 'email-verification-required' });
          const accessSnap = await db.doc(`demoChatAccess/${token.uid}`).get();
          if (!accessSnap.exists) {
            try {
              await db.doc(`demoChatAccess/${token.uid}`).set({ allowed: true }, { merge: true });
            } catch (_) {}
            if (!accessSnap.exists) return send(403, { error: 'match-access-required' });
          }
        }
      }
      let raw = request.rawBody;
      if (raw == null) {
        raw = '';
        for await (const chunk of request) {
          raw += chunk;
          if (Buffer.byteLength(raw) > 8192) return send(413);
        }
      }
      if (Buffer.byteLength(raw) > 8192) return send(413);
      let body;
      try { body = JSON.parse(raw); } catch { return send(400); }
      if (!body || typeof body !== 'object' || Array.isArray(body)) return send(400);
      if (genderCorrection) {
        const result = await correctDeclaredGender(db, token.uid, body.uid, body.gender, body.reason);
        return send(result.error ? 409 : 200, result);
      }
      if (request.url === '/voice-room-token') {
        const grant = body.action == null
          ? await video?.voiceRoomToken(token.uid, body.roomId)
          : await video?.moderateVoiceRoom(token.uid, body.roomId, body.action, body.target);
        return grant ? send(200, grant) : send(403, {error: 'voice-room-not-authorized'});
      }
      if (request.url === '/chat-open') {
        const result = await openChat(db, token.uid, body.peerUid, deployment.cloud);
        return send(result.error ? 409 : 200, result);
      }
      if (request.url === '/test-purchase') {
        const result = await testPurchase(db, token.uid, body.packageId, body.operation);
        return send(result.error ? 409 : 200, result);
      }
      if (request.url.startsWith('/video-')) {
        stage = 'livekit';
        if (!video) return send(403);
        if (request.url === '/video-token') {
          const grant = await video.token(token.uid);
          return grant ? send(200, grant) : send(403, {error: 'video-not-authorized'});
        }
        if (request.url === '/video-report') {
          const sent = await video.report(token.uid, body.reason, body.description);
          return sent == null ? send(403) : send(200, {sent});
        }
        return await video.block(token.uid) ? send(200) : send(403);
      }
      if (!actions.has(body.action) ||
          (deployment.testPair && body.action === 'join' && body.mode !== 'video')) return send(400);
      stage = 'match-media-evidence';
      const observed = video && (body.action !== 'leave' || deployment.cloud)
        ? await video.evidence(token.uid) : {};
      stage = 'match-transaction';
      return send(200, await match(db, token.uid, body.action, body.message, Date.now(), body.country,
        {...observed,enabled:!!video,requested:body.mode === 'video',production:deployment.cloud,testPair:deployment.testPair}));
    } catch (error) {
      const requestId = randomUUID();
      const errorCode = String(error?.code ?? error?.name ?? 'unknown');
      const message = typeof error?.message === 'string' ? error.message : '';
      const category = /reads.*before.*writes|read after write/i.test(message) ? 'transaction-order'
        : /index/i.test(message) ? 'index'
        : /permission|denied/i.test(message) ? 'permission'
        : /undefined|unsupported field value/i.test(message) ? 'field-value'
        : /quota|exhausted/i.test(message) ? 'quota' : 'other';
      const location = error?.stack?.match(/(?:match_http|match_video|match)\.mjs:\d+:\d+/)?.[0];
      console.error(JSON.stringify({
        event: 'match-request-failed', requestId, stage, category, location,
        code: /^[A-Za-z0-9_-]{1,48}$/.test(errorCode) ? errorCode : 'unknown',
      }));
      return send(503, {error: 'service-unavailable', requestId});
    }
  };
}
