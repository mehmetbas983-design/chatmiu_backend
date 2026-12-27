import { createServer } from 'node:http';
import { applicationDefault, cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { GoogleAuth } from 'google-auth-library';
import { CoinPurchaseError, createPlayCoinService } from './play_coin_purchase.mjs';
import { playPublisherScope } from './play_subscription.mjs';

const firebaseCredentials = process.env.FIREBASE_SERVICE_ACCOUNT
  ? JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT)
  : undefined;
const publisherCredentials = process.env.CHATMIU_PLAY_SERVICE_ACCOUNT
  ? JSON.parse(process.env.CHATMIU_PLAY_SERVICE_ACCOUNT)
  : undefined;
const app = initializeApp({
  projectId: 'chatmiu',
  credential: firebaseCredentials ? cert(firebaseCredentials) : applicationDefault(),
});
const auth = getAuth(app);
const publisher = new GoogleAuth({
  credentials: publisherCredentials, scopes: [playPublisherScope],
});
const service = createPlayCoinService({
  db: getFirestore(app), publisher, testUid: process.env.CHATMIU_PLAY_TEST_UID,
});

const server = createServer(async (request, response) => {
  const send = (status, body) => {
    response.writeHead(status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    });
    response.end(JSON.stringify(body));
  };
  if (request.method === 'GET' && request.url === '/healthz') {
    return send(200, { status: 'ok' });
  }
  if (request.method !== 'POST' || !['/prepare', '/redeem'].includes(request.url)) {
    return send(404, { error: 'not-found' });
  }
  const bearer = request.headers.authorization;
  if (!bearer?.startsWith('Bearer ')) return send(401, { error: 'auth-required' });
  let user;
  try {
    user = await auth.verifyIdToken(bearer.slice(7), true);
  } catch {
    return send(401, { error: 'auth-required' });
  }
  let payload;
  try {
    const chunks = [];
    let size = 0;
    for await (const chunk of request.iterator({ destroyOnReturn: false })) {
      size += chunk.length;
      if (size > 8192) {
        request.resume();
        return send(413, { error: 'body-too-large' });
      }
      chunks.push(chunk);
    }
    payload = JSON.parse(Buffer.concat(chunks));
    if (payload == null || typeof payload !== 'object') throw new Error();
  } catch {
    return send(400, { error: 'invalid-body' });
  }
  try {
    const result = request.url === '/prepare'
      ? await service.prepare(user.uid, payload.productId)
      : await service.redeem(user.uid, payload.productId, payload.purchaseToken);
    return send(200, result);
  } catch (error) {
    if (error instanceof CoinPurchaseError) return send(error.status, { error: error.message });
    const upstreamStatus = error?.response?.status;
    console.warn('Play coin request failed', request.url, Number(upstreamStatus) || 'unavailable');
    return send(503, { error: 'play-verification-unavailable' });
  }
});
server.listen(Number(process.env.PORT || 10000), '0.0.0.0');
