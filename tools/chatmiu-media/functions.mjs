import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { onRequest } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import { matchDeployment } from './deployment.mjs';
import { matchHttpHandler } from './match_http.mjs';
import { videoService } from './match_video.mjs';

export { chatmiuMessagePush, chatmiuPushDevice } from './message_push.mjs';

const key = defineSecret('CHATMIU_VIDEO_KEY');
const secret = defineSecret('CHATMIU_VIDEO_SECRET');
let handler;

function buildHandler() {
  if (process.env.FUNCTIONS_EMULATOR === 'true') {
    throw new Error('Chatmiu eşleşme işlevi yalnızca bulut ortamında çalışır.');
  }
  const pilot = process.env.CHATMIU_ROOM_SWEEPER_READY === 'true';
  const deployment = matchDeployment({
    ...process.env,
    CHATMIU_ENV: 'cloud',
    CHATMIU_FIREBASE_PROJECT_ID: 'chatmiu',
    CHATMIU_CLOUD_MATCH: pilot ? 'pilot' : 'off',
    CHATMIU_HTTP_BIND: 'loopback',
    CHATMIU_LIVEKIT_API_URL: 'https://chatmiu-of30v8bj.livekit.cloud',
    CHATMIU_LIVEKIT_URL: 'wss://chatmiu-of30v8bj.livekit.cloud',
    CHATMIU_VIDEO_KEY: pilot ? key.value() : '',
    CHATMIU_VIDEO_SECRET: pilot ? secret.value() : '',
  });
  const app = initializeApp({ projectId: deployment.projectId, credential: applicationDefault() });
  const db = getFirestore(app);
  const video = pilot
    ? videoService(db, key.value(), secret.value(), { ...deployment, sweepRooms: false })
    : null;
  return matchHttpHandler({ deployment, auth: getAuth(app), db, video });
}

export const chatmiuMatch = onRequest({
  region: 'europe-west3',
  invoker: 'public',
  secrets: [key, secret],
  timeoutSeconds: 15,
  maxInstances: 3,
}, async (request, response) => {
  try {
    handler ??= buildHandler();
  } catch {
    response.status(503).set('Cache-Control', 'no-store').json({ error: 'service-unavailable' });
    return;
  }
  await handler(request, response);
});
