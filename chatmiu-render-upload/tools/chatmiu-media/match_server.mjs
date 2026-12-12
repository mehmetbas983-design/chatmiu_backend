import { createServer } from 'node:http';
import { applicationDefault, cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { matchHttpHandler } from './match_http.mjs';
import { videoService } from './match_video.mjs';
import { matchDeployment } from './deployment.mjs';
import { broadcastService } from './server.mjs';

const isolated = process.argv.includes('--isolated-test');
const deployment = matchDeployment(process.env, isolated);
if (process.argv.includes('--cloud-only') && !deployment.cloud) {
  throw new Error('Bu sunucu yalnızca Chatmiu bulut modunda başlatılabilir.');
}
if (!deployment.cloud) {
  process.env.FIREBASE_AUTH_EMULATOR_HOST = isolated ? '127.0.0.1:19099' : '127.0.0.1:9099';
  process.env.FIRESTORE_EMULATOR_HOST = isolated ? '127.0.0.1:18081' : '127.0.0.1:8081';
}

function resolveCredential() {
  if (process.env.FIREBASE_SERVICE_ACCOUNT) {
    try {
      return cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT));
    } catch (err) {
      console.warn('FIREBASE_SERVICE_ACCOUNT parse hatası:', err.message);
    }
  }
  if (deployment.cloud) {
    try {
      return applicationDefault();
    } catch (err) {
      console.warn('applicationDefault uyarısı:', err.message);
    }
  }
  return undefined;
}

const credential = resolveCredential();
const app = initializeApp({
  projectId: deployment.projectId,
  ...(credential ? { credential } : {}),
});
const db = getFirestore(app);
const auth = getAuth(app);

const videoKey = process.env.CHATMIU_VIDEO_KEY || 'chatmiu-livekit-key';
const videoSecret = process.env.CHATMIU_VIDEO_SECRET || 'chatmiu-livekit-secret-key-1234567890';
const video = !isolated ? videoService(db, videoKey, videoSecret, deployment) : null;

const broadcastPrefix = '/broadcast';
const broadcast = deployment.cloud && !deployment.readinessOnly &&
    !deployment.testPair && deployment.address && deployment.signal &&
    new URL(deployment.address).host === new URL(deployment.signal).host &&
    process.env.CHATMIU_VIDEO_KEY && process.env.CHATMIU_VIDEO_SECRET
  ? broadcastService({
      db, auth, apiUrl: new URL(deployment.address), clientUrl: new URL(deployment.signal),
      key: videoKey, secret: videoSecret, prefix: broadcastPrefix,
    })
  : null;
const match = matchHttpHandler({ deployment, auth, db, video });
const server = createServer((request, response) => {
  if (broadcast && request.url?.startsWith(broadcastPrefix + '/')) {
    return broadcast.handler(request, response);
  }
  return match(request, response);
});
if (broadcast) server.on('close', broadcast.close);
server.requestTimeout = 10_000;

const targetPort = isolated ? 0 : (process.env.PORT ? Number(process.env.PORT) : (deployment.port ?? 8781));
const targetHost = deployment.cloud || process.env.PORT ? '0.0.0.0' : (deployment.host ?? '127.0.0.1');

server.listen(targetPort, targetHost, () => {
  console.log(deployment.cloud ? `Chatmiu bulut eşleşme servisi: ${server.address().port}` :
    `Yerel eşleşme ve test ödeme servisi: ${server.address().port}`);
});
