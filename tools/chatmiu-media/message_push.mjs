import { createHash } from 'node:crypto';
import { getApps, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { onRequest } from 'firebase-functions/v2/https';

const region = 'europe-west3';
const devices = 'chatmiuPushDevices';
const adminApp = () =>
  getApps().find(app => app.name === 'chatmiu-push') ??
  initializeApp({}, 'chatmiu-push');

export const chatmiuPushDevice = onRequest({
  region,
  invoker: 'public',
  maxInstances: 3,
  timeoutSeconds: 15,
}, async (request, response) => {
  if (request.method !== 'POST') {
    response.status(405).end();
    return;
  }
  const { installation, token } = request.body ?? {};
  if (typeof installation !== 'string' || !/^[A-Za-z0-9_-]{32}$/.test(installation) ||
      typeof token !== 'string' || !/^[A-Za-z0-9_:\-]{20,512}$/.test(token)) {
    response.status(400).end();
    return;
  }

  const app = adminApp();
  let uid;
  try {
    const authorization = request.get('Authorization') ?? '';
    const idToken = /^Bearer (\S+)$/.exec(authorization)?.[1];
    if (!idToken) {
      response.status(401).end();
      return;
    }
    ({ uid } = await getAuth(app).verifyIdToken(idToken, true));
  } catch {
    response.status(401).end();
    return;
  }
  const db = getFirestore(app);
  const id = createHash('sha256').update(installation).digest('hex');
  await db.collection(devices).doc(id).set({ uid, token, updatedAt: FieldValue.serverTimestamp() });
  response.status(204).end();
});

const uidPattern = /^[A-Za-z0-9]{1,128}$/;
const invalidTokenErrors = new Set([
  'messaging/invalid-registration-token',
  'messaging/registration-token-not-registered',
]);

export const chatmiuMessagePush = onDocumentCreated({
  document: 'demoChats/{chatId}/messages/{messageId}',
  region,
  maxInstances: 5,
}, async event => {
  const { senderUid, recipientUid } = event.data?.data() ?? {};
  if (typeof recipientUid !== 'string' || !uidPattern.test(recipientUid) ||
      typeof senderUid !== 'string' || senderUid === recipientUid ||
      !(senderUid === 'chatmiu_system' || uidPattern.test(senderUid))) return;

  const app = adminApp();
  const db = getFirestore(app);
  const [chat, profile, moderation] = await db.getAll(
    event.data.ref.parent.parent,
    db.collection('users').doc(recipientUid),
    db.collection('accountModeration').doc(recipientUid),
  );

  const members = chat.get('members');
  if (!Array.isArray(members) || members.length !== 2 ||
      !members.includes(senderUid) || !members.includes(recipientUid) ||
      !profile.exists || profile.get('notifications_messages') === false ||
      moderation.get('suspended') === true) return;

  const registrations = await db.collection(devices).where('uid', '==', recipientUid).limit(50).get();
  const byToken = new Map();
  for (const device of registrations.docs) {
    const token = device.get('token');
    if (typeof token !== 'string') continue;
    if (!byToken.has(token)) byToken.set(token, []);
    byToken.get(token).push(device);
  }
  const tokens = [...byToken.keys()];
  if (tokens.length === 0) return;

  const result = await getMessaging(app).sendEachForMulticast({
    tokens,
    notification: { title: 'Chatmiu', body: 'Yeni mesajın var.' },
    android: {
      priority: 'high',
      ttl: 60 * 60 * 1000,
      notification: {
        channelId: 'chatmiu_messages',
        defaultSound: true,
        tag: event.params.messageId,
      },
    },
  });
  await Promise.all(result.responses.flatMap((reply, index) => {
    if (!invalidTokenErrors.has(reply.error?.code)) return [];
    return byToken.get(tokens[index]).map(device =>
      device.ref.delete({ lastUpdateTime: device.updateTime }).catch(error => {
        if (error.code !== 5 && error.code !== 9) throw error;
      }));
  }));
});
