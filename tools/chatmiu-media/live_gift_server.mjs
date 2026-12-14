import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { applicationDefault, cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { sendLiveGift } from './live_gifts.mjs';

const rejectedTokens = new Set([
  'auth/argument-error', 'auth/invalid-id-token', 'auth/id-token-expired',
  'auth/id-token-revoked', 'auth/user-disabled', 'auth/user-not-found',
]);

function reportServiceError(stage, error) {
  console.warn('Live gifts', stage, { code: error?.code ?? 'unknown' });
}

export function liveGiftServer({ db, auth, sendGift = sendLiveGift, readiness }) {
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
    if (request.method === 'GET' && request.url === '/readyz' && readiness) {
      try {
        await readiness();
        return send(200, { status: 'ready' });
      } catch (error) {
        reportServiceError('readiness', error);
        return send(503, { code: 'firebase-unavailable' });
      }
    }
    if (request.method !== 'POST' || request.url !== '/gift') {
      return send(404, { code: 'not-found' });
    }
    try {
      const header = request.headers.authorization;
      if (!header?.startsWith('Bearer ')) return send(401, { code: 'unauthenticated' });
      let token;
      try {
        token = await auth.verifyIdToken(header.slice(7), true);
      } catch (error) {
        reportServiceError('verify-id-token', error);
        if (rejectedTokens.has(error?.code)) {
          return send(401, { code: 'unauthenticated' });
        }
        return send(503, { code: 'gift-auth-unavailable' });
      }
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
    } catch (error) {
      reportServiceError('send-gift', error);
      return send(503, { code: 'gift-service-unavailable' });
    }
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const projectId = process.env.CHATMIU_FIREBASE_PROJECT_ID;
  if (!projectId) throw new Error('CHATMIU_FIREBASE_PROJECT_ID is required');
  const credentialsPath = process.env.GOOGLE_APPLICATION_CREDENTIALS;
  let credential;
  try {
    if (credentialsPath) {
      if (credentialsPath.length > 512 || /[\r\n{}]/.test(credentialsPath)) {
        throw new Error('invalid-credential-path');
      }
      const file = JSON.parse(await readFile(credentialsPath, 'utf8'));
      if (file.type !== 'service_account' || file.project_id !== projectId) {
        throw new Error('invalid-service-account');
      }
      credential = cert(file);
    } else {
      credential = applicationDefault();
    }
  } catch {
    // File errors can include the supplied path, and a misconfigured path may contain a secret.
    console.error('Live gifts startup: set GOOGLE_APPLICATION_CREDENTIALS to the service account file path.');
    process.exit(1);
  }

  const app = initializeApp({ projectId, credential });
  const db = getFirestore(app);
  const auth = getAuth(app);
  let readinessResult;
  let nextReadinessCheck = 0;
  const readiness = () => {
    const now = Date.now();
    if (now >= nextReadinessCheck) {
      nextReadinessCheck = now + 30_000;
      readinessResult = Promise.all([
        auth.getUser('chatmiu-gifts-readiness-probe').catch(error => {
          if (error?.code !== 'auth/user-not-found') throw error;
        }),
        db.doc('chatmiuConfig/revenue').get(),
      ]);
    }
    return readinessResult;
  };
  liveGiftServer({ db, auth, readiness })
    .listen(Number(process.env.PORT ?? 8783), process.env.CHATMIU_GIFTS_BIND ?? '127.0.0.1');
}
