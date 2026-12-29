import { createHash } from 'node:crypto';
import { existsSync } from 'node:fs';
import { createServer } from 'node:http';
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldPath, FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { sendChatGift } from './chat_gifts.mjs';
import { chatCalls } from './chat_calls.mjs';
import { sendChatVoice } from './chat_voice.mjs';
import { profileFollowCounts } from './profile_follow_counts.mjs';
import { decorationCalendar } from './decoration_calendar.mjs';
import { dailyTasks } from './daily_tasks.mjs';
import { chatMute, chatPreferences, editChatMessage, reactToChatMessage } from './chat_preferences.mjs';

const projectId = process.env.CHATMIU_FIREBASE_PROJECT_ID;
if (!projectId) throw new Error('CHATMIU_FIREBASE_PROJECT_ID must be set.');
const app = initializeApp({ projectId, credential: applicationDefault() });
const db = getFirestore(app);
const uidPattern = /^[a-zA-Z0-9-]{1,128}$/;
const messageIdPattern = /^[a-zA-Z0-9]{20}$/;
const installations = db.collection('chatmiuPushDevices');
const invalidTokens = new Set([
  'messaging/invalid-registration-token',
  'messaging/registration-token-not-registered',
]);

const messageBody = new Map([
  ['tr', 'Yeni mesajın var.'],
  ['en', 'You have a new message.'],
  ['de', 'Du hast eine neue Nachricht.'],
  ['fr', 'Vous avez un nouveau message.'],
  ['es', 'Tienes un mensaje nuevo.'],
  ['ar', 'لديك رسالة جديدة.'],
  ['ru', 'У вас новое сообщение.'],
]);

async function register(uid, { installation, token, language, messageSound }) {
  if (typeof installation !== 'string' || !/^[A-Za-z0-9_-]{32}$/.test(installation) ||
      typeof token !== 'string' || !/^[A-Za-z0-9_:-]{20,512}$/.test(token)) return 400;
  const key = createHash('sha256').update(installation).digest('hex');
  await installations.doc(key).set({
    uid, token, customPing: messageSound === 'chatmiu_ping', language: messageBody.has(language) ? language : 'tr',
    updatedAt: FieldValue.serverTimestamp(),
  });
  return 204;
}

async function send(uid, { peer, messageId }) {
  if (typeof peer !== 'string' || !uidPattern.test(peer) || peer === uid ||
      typeof messageId !== 'string' || !messageIdPattern.test(messageId)) return 400;
  const members = [uid, peer].sort();
  const chat = db.collection('demoChats').doc(members.join('_'));
  const message = chat.collection('messages').doc(messageId);
  const [thread, saved, profile, moderation, outgoingBlock, incomingBlock, mute] = await db.getAll(
    chat, message, db.doc(`users/${peer}`), db.doc(`accountModeration/${peer}`),
    db.doc(`demoChatBlocks/${uid}/peers/${peer}`), db.doc(`demoChatBlocks/${peer}/peers/${uid}`),
    chatMute(db, peer, uid),
  );
  const storedMembers = thread.get('members');
  const age = Date.now() - (saved.get('createdAt')?.toMillis() ?? 0);
  if (!Array.isArray(storedMembers) || storedMembers.length !== 2 ||
      !members.every((member, index) => storedMembers[index] === member) ||
      saved.get('senderUid') !== uid || saved.get('recipientUid') !== peer ||
      age > 5 * 60_000 || age < -30_000) return 404;
  if (!profile.exists || mute.exists || profile.get('notifications_messages') === false ||
      moderation.get('suspended') === true || outgoingBlock.exists || incomingBlock.exists) return 204;

  const snapshot = await installations.where('uid', '==', peer).limit(50).get();
  const byToken = new Map();
  for (const device of snapshot.docs) {
    const token = device.get('token');
    if (typeof token !== 'string') continue;
    if (!byToken.has(token)) byToken.set(token, []);
    byToken.get(token).push(device);
  }
  if (byToken.size === 0) return 204;

  const marker = db.collection('chatmiuPushDispatches').doc(messageId);
  const claimed = await db.runTransaction(async (transaction) => {
    if ((await transaction.get(marker)).exists) return false;
    transaction.create(marker, { createdAt: FieldValue.serverTimestamp() });
    return true;
  });
  if (!claimed) return 204;

  let result;
  const tokens = [...byToken.keys()];
  try {
    result = await getMessaging(app).sendEach(tokens.map(token => ({
      token,
      notification: {
        title: 'Chatmiu',
        body: messageBody.get(byToken.get(token)[0].get('language')) ?? messageBody.get('tr'),
      },
      data: { destination: 'message_inbox' },
      android: {
        priority: 'high',
        ttl: 60 * 60 * 1000,
        notification: byToken.get(token)[0].get('customPing') === true
          ? { channelId: 'chatmiu_messages_v2', tag: messageId, sound: 'chatmiu_ping' }
          : { channelId: 'chatmiu_messages', tag: messageId, defaultSound: true },
      },
    })));
  } catch (error) {
    await marker.delete();
    throw error;
  }
  await Promise.allSettled(result.responses.flatMap((reply, index) => (
    invalidTokens.has(reply.error?.code)
      ? byToken.get(tokens[index]).map(device => device.ref.delete({ lastUpdateTime: device.updateTime }))
      : []
  )));
  return 204;
}

const routes = new Map([
  ['/devices', register],
  ['/chat-calls', chatCalls(db, getMessaging(app), installations)],
  ['/chat-preferences', chatPreferences(db)],
  ['/profile-follow-counts', profileFollowCounts(db)],
  ['/decoration-calendar', decorationCalendar(db, () => FieldValue.serverTimestamp())],
  ['/daily-tasks', dailyTasks(db, () => FieldValue.serverTimestamp(), uid => new FieldPath('seen', uid))],
  ['/chat-message-edit', editChatMessage(db)],
  ['/chat-voice', sendChatVoice(db)],
  ['/chat-message-reaction', reactToChatMessage(db)],
  ['/messages', send],
  ['/gifts', (uid, data) => sendChatGift(db, () => FieldValue.serverTimestamp(), uid, data)],
]);
const server = createServer(async (request, response) => {
  response.setHeader('Cache-Control', 'no-store');
  if (request.method === 'GET' && request.url === '/healthz') {
    response.writeHead(200).end();
    return;
  }
  const handler = routes.get(request.url);
  if (!handler || request.method !== 'POST') {
    response.writeHead(404).end();
    return;
  }
  const token = /^Bearer (\S+)$/.exec(request.headers.authorization ?? '')?.[1];
  const identity = token ? await getAuth(app).verifyIdToken(token, true).catch(error => {
    const code = typeof error?.code === 'string' && /^[a-zA-Z0-9/_-]{1,80}$/.test(error.code)
      ? error.code : 'unknown';
    console.warn('Push authentication rejected:', code);
    return null;
  }) : null;
  if (!identity || !uidPattern.test(identity.uid)) {
    response.writeHead(401).end();
    return;
  }

  const chunks = [];
  let size = 0;
  const limit = request.url === '/chat-voice' ? 960_000
    : request.url === '/chat-message-edit' ? 50_000 : 4096;
  try {
    for await (const chunk of request) {
      size += chunk.length;
      if (size > limit) {
        response.writeHead(413).end();
        return;
      }
      chunks.push(chunk);
    }
    const data = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (data == null || typeof data !== 'object' || Array.isArray(data)) {
      response.writeHead(400).end();
      return;
    }
    const result = await handler(identity.uid, data);
    if (typeof result === 'number') {
      response.writeHead(result).end();
    } else {
      const { status, closeRoom, ...payload } = result;
      response.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(payload));
    }
  } catch (error) {
    response.writeHead(error instanceof SyntaxError ? 400 : 503).end();
  }
});
server.listen(Number(process.env.PORT ?? 8080), '0.0.0.0', () => {
  const credentials = process.env.GOOGLE_APPLICATION_CREDENTIALS;
  console.info('Push service ready. Credential file available:', Boolean(credentials && existsSync(credentials)));
});
