import { createServer } from 'node:http';
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { matchHttpHandler } from './match_http.mjs';
import { videoService } from './match_video.mjs';
import { matchDeployment } from './deployment.mjs';

const isolated = process.argv.includes('--isolated-test');
const deployment = matchDeployment(process.env, isolated);
if (process.argv.includes('--cloud-only') && !deployment.cloud) {
  throw new Error('Bu sunucu yalnızca Chatmiu bulut modunda başlatılabilir.');
}
if (!deployment.cloud) {
  process.env.FIREBASE_AUTH_EMULATOR_HOST = isolated ? '127.0.0.1:19099' : '127.0.0.1:9099';
  process.env.FIRESTORE_EMULATOR_HOST = isolated ? '127.0.0.1:18081' : '127.0.0.1:8081';
}

const app = initializeApp({
  projectId:deployment.projectId,
  ...(deployment.cloud ? {credential:applicationDefault()} : {}),
});
const db = getFirestore(app);
const auth = getAuth(app);
const video = !isolated && (!deployment.cloud || deployment.pilot)
  ? videoService(db, process.env.CHATMIU_VIDEO_KEY, process.env.CHATMIU_VIDEO_SECRET, deployment)
  : null;
const server = createServer(matchHttpHandler({ deployment, auth, db, video }));
server.requestTimeout = 10_000;
server.listen(isolated ? 0 : deployment.port ?? 8781, deployment.host ?? '127.0.0.1', () => {
  console.log(deployment.cloud ? `Chatmiu bulut eşleşme servisi: ${server.address().port}` :
    `Yerel eşleşme ve test ödeme servisi: ${server.address().port}`);
});
