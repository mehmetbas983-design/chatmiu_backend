import { createServer } from 'node:http';
import { applicationDefault, cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { GoogleAuth, OAuth2Client } from 'google-auth-library';
import { CoinPurchaseError, createPlayCoinService } from './play_coin_purchase.mjs';
import { ReferralError, createReferralService } from './play_referrals.mjs';
import { createPlayVipService, playAccountId, playPublisherScope, vipProductId } from './play_subscription.mjs';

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
const db = getFirestore(app);
const service = createPlayCoinService({ db, publisher });
const vip = createPlayVipService({ db, publisher });
const integrity = new GoogleAuth({
  credentials: publisherCredentials, scopes: ['https://www.googleapis.com/auth/playintegrity'],
});
const referrals = createReferralService({ db, auth, integrity });
const pushAuth = new OAuth2Client();
const pushAudience = process.env.CHATMIU_PLAY_PUSH_AUDIENCE;
const pushEmail = process.env.CHATMIU_PLAY_PUSH_EMAIL;

const server = createServer(async (request, response) => {
  const send = (status, body) => {
    if (request.method === 'POST' && request.url === '/redeem') {
      console.info('Play redemption completed', status, body.error ?? 'delivered');
    }
    response.writeHead(status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    });
    response.end(JSON.stringify(body));
  };
  if (request.method === 'GET' && request.url === '/healthz') {
    return send(200, { status: 'ok', version: 'vip-badges-1' });
  }
  if (request.method !== 'POST' || ![
    '/prepare', '/redeem', '/vip-status', '/play-notifications', '/referral-link', '/referral-claim',
    '/campaign-status',
  ].includes(request.url)) {
    return send(404, { error: 'not-found' });
  }
  const bearer = request.headers.authorization;
  if (!bearer?.startsWith('Bearer ')) return send(401, { error: 'auth-required' });
  const isPush = request.url === '/play-notifications';
  let user;
  try {
    if (isPush) {
      if (!pushAudience || !pushEmail) return send(503, { error: 'push-unavailable' });
      const ticket = await pushAuth.verifyIdToken({ idToken: bearer.slice(7), audience: pushAudience });
      const claims = ticket.getPayload();
      if (claims?.email_verified !== true || claims.email !== pushEmail) {
        return send(403, { error: 'push-not-authorized' });
      }
    } else {
      user = await auth.verifyIdToken(bearer.slice(7), true);
    }
  } catch {
    return send(401, { error: 'auth-required' });
  }
  let payload;
  try {
    const chunks = [];
    let size = 0;
    for await (const chunk of request.iterator({ destroyOnReturn: false })) {
      size += chunk.length;
      if (size > (request.url === '/referral-claim' ? 24000 : 8192)) {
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
    if (isPush) {
      const encoded = payload.message?.data;
      if (typeof encoded !== 'string') return send(400, { error: 'invalid-notification' });
      let event;
      try {
        event = JSON.parse(Buffer.from(encoded, 'base64').toString('utf8'));
      } catch {
        return send(400, { error: 'invalid-notification' });
      }
      if (event?.packageName === 'com.chatmiu.app' && event.subscriptionNotification) {
        await vip.refreshFromNotification(event.subscriptionNotification.purchaseToken);
      }
      if (event?.packageName === 'com.chatmiu.app' && event.voidedPurchaseNotification) {
        await service.refund(event.voidedPurchaseNotification);
      }
      return send(200, { received: true });
    }
    if (request.url === '/referral-link') {
      return send(200, await referrals.issue(user.uid, payload.device));
    }
    if (request.url === '/referral-claim') {
      return send(200, await referrals.claim(user.uid, payload));
    }
    if (request.url === '/campaign-status') {
      return send(200, await service.campaignStatus(user.uid));
    }
    if (request.url === '/vip-status') {
      return send(200, { vip: await vip.refresh(user.uid) });
    }
    if (payload.productId === vipProductId) {
      if (request.url === '/prepare') return send(200, { accountId: playAccountId(user.uid) });
      const membership = await vip.redeem(user.uid, payload.purchaseToken);
      return membership ? send(200, membership) : send(409, { error: 'unverified-subscription' });
    }
    const result = request.url === '/prepare'
      ? await service.prepare(user.uid, payload.productId)
      : await service.redeem(user.uid, payload.productId, payload.purchaseToken);
    return send(200, result);
  } catch (error) {
    if (error instanceof CoinPurchaseError || error instanceof ReferralError) {
      return send(error.status, { error: error.message });
    }
    const upstreamStatus = error?.response?.status;
    console.warn('Play coin request failed', request.url, Number(upstreamStatus) || 'unavailable');
    return send(503, { error: 'play-verification-unavailable' });
  }
});
server.listen(Number(process.env.PORT || 10000), '0.0.0.0');
