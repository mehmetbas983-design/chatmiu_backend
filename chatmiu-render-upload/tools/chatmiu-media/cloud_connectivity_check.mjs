import {randomUUID} from 'node:crypto';
import {applicationDefault, deleteApp, initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {RoomServiceClient} from 'livekit-server-sdk';
import {matchDeployment, secureOrigin} from './deployment.mjs';

async function check(label, probe) {
  try {
    await probe();
    console.log(`${label}: OK`);
    return true;
  } catch (error) {
    const allowedCodes = new Set([
      4, 7, 14, 16, 'auth/insufficient-permission', 'auth/invalid-credential',
      'permission_denied', 'unauthenticated', 'deadline_exceeded', 'unavailable',
    ]);
    const code = allowedCodes.has(error?.code) ? ` (${error.code})` : '';
    console.error(`${label}: FAIL${code}`);
    return false;
  }
}

async function main() {
  const deployment = matchDeployment(process.env);
  if (!deployment.cloud || !deployment.readinessOnly || deployment.pilot ||
      process.env.CHATMIU_CLOUD_MATCH !== 'off') {
    throw new Error('Closed readiness mode required');
  }
  const api = secureOrigin(process.env.CHATMIU_LIVEKIT_API_URL, 'https');
  const signal = secureOrigin(process.env.CHATMIU_LIVEKIT_URL, 'wss');
  const key = process.env.CHATMIU_VIDEO_KEY;
  const secret = process.env.CHATMIU_VIDEO_SECRET;
  if (!api || !signal || new URL(api).host !== new URL(signal).host ||
      !new URL(api).hostname.endsWith('.livekit.cloud') || !key || !secret ||
      !process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    throw new Error('Cloud probe configuration missing');
  }

  const id = `connectivity-${randomUUID()}`;
  const app = initializeApp({projectId: deployment.projectId, credential: applicationDefault()});
  try {
    const results = await Promise.all([
      check('Firebase Auth', async () => {
        try {
          await getAuth(app).getUser(id);
        } catch (error) {
          if (error?.code === 'auth/user-not-found') return;
          throw error;
        }
        throw new Error('Synthetic UID unexpectedly exists');
      }),
      check('Firestore', async () => {
        const document = await getFirestore(app).doc(`isolatedConnectivityFixtures/${id}`).get();
        if (document.exists) throw new Error('Synthetic document unexpectedly exists');
      }),
      check('LiveKit Cloud HTTPS', async () => {
        const rooms = await new RoomServiceClient(api, key, secret, {requestTimeout: 8}).listRooms([id]);
        if (rooms.length) throw new Error('Synthetic room unexpectedly exists');
      }),
    ]);
    if (results.includes(false)) process.exitCode = 1;
  } finally {
    await deleteApp(app);
  }
}

const deadline = setTimeout(() => {
  console.error('Cloud connectivity check: TIMEOUT');
  process.exit(1);
}, 30_000);
try {
  await main();
} catch {
  console.error('Cloud connectivity check: FAIL (check closed mode and configuration)');
  process.exitCode = 1;
} finally {
  clearTimeout(deadline);
}
