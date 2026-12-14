import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { sendLiveGift } from './live_gifts.mjs';

export function liveGiftServer({ db, auth, sendGift = sendLiveGift }) {
  return createServer(async (request, response) => {
    const send = (status, body) => {
      response.writeHead(status, {
        'Content-Type': 'application/json',
        'Cache-Control': 'no-store',
      });
      response.end(JSON.stringify(body));
    };
    if (request.method === 'GET' && request.url === '/healthz') {
      return send(200, { status: 'ok' });
    }
    if (request.method !== 'POST' || request.url !== '/gift') {
      return send(404, { code: 'not-found' });
    }
    try {
      const header = request.headers.authorization;
      if (!header?.startsWith('Bearer ')) return send(401, { code: 'unauthenticated' });
      const token = await auth.verifyIdToken(header.slice(7), true).catch(() => null);
      if (!token || !/^[A-Za-z0-9]{1,128}$/.test(token.uid)) {
        return send(401, { code: 'unauthenticated' });
      }
      const eligibility = await db.doc(`chatmiuCreatorEligibility/${token.uid}`).get();
      if (eligibility.get('adultVerified') !== true) {
        return send(403, { code: 'adult-verification-required' });
      }
      const chunks = [];
      let length = 0;
      for await (const chunk of request) {
        length += chunk.length;
        if (length > 2048) return send(413, { code: 'invalid-gift' });
        chunks.push(chunk);
      }
      let payload;
      try {
        payload = JSON.parse(Buffer.concat(chunks).toString('utf8'));
      } catch {
        return send(400, { code: 'invalid-gift' });
      }
      if (typeof payload?.room !== 'string' ||
          !/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(payload.room)) {
        return send(400, { code: 'invalid-gift' });
      }
      const error = await sendGift(db, token.uid, payload.room, payload);
      if (error) return send(error === 'gift-forbidden' ? 403 : 409, { code: error });
      return send(200, { sent: true });
    } catch {
      return send(503, { code: 'gift-service-unavailable' });
    }
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const projectId = process.env.CHATMIU_FIREBASE_PROJECT_ID;
  if (!projectId) throw new Error('CHATMIU_FIREBASE_PROJECT_ID is required');
  const app = initializeApp({ projectId });
  liveGiftServer({ db: getFirestore(app), auth: getAuth(app) })
    .listen(Number(process.env.PORT ?? 8783), process.env.CHATMIU_GIFTS_BIND ?? '127.0.0.1');
}
