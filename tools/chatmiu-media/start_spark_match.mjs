import { randomUUID } from 'node:crypto';
import { applicationDefault, deleteApp, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { RoomServiceClient } from 'livekit-server-sdk';
import { hasCurrentMatchAge } from './match_age.mjs';

const projectId = 'chatmiu';
const host = 'chatmiu-of30v8bj.livekit.cloud';

const firebaseOnly = process.argv.includes('--firebase-only');
const emulatorCheck = process.argv.includes('--emulator-check');
const checkOnly = process.argv.includes('--check-only') || firebaseOnly || emulatorCheck;
const checkProject = emulatorCheck ? 'demo-sohbet-admin-test' : projectId;

class StartupDiagnostic extends Error {}

function describeFirebaseFailure(service, error) {
  const code = error?.code;
  const details = new Map([
    [7, 'PERMISSION_DENIED: Firestore sunucu kimliğinin okuma izni reddedildi.'],
    [16, 'UNAUTHENTICATED: Firebase sunucu kimliği doğrulanamadı.'],
    [5, 'NOT_FOUND: Firestore veritabanı veya proje bulunamadı.'],
    [4, 'DEADLINE_EXCEEDED: Firestore yanıt süresi doldu.'],
    [14, 'UNAVAILABLE: Firestore hizmetine ulaşılamadı.'],
    [8, 'RESOURCE_EXHAUSTED: Firestore hizmeti bir kota veya kaynak sınırı bildirdi.'],
    ['auth/insufficient-permission', 'auth/insufficient-permission: Auth okuma yetkisi reddedildi.'],
    ['app/invalid-credential', 'app/invalid-credential: ADC edinilemedi veya geçersiz.'],
    ['ENOENT', 'ENOENT: Yapılandırılan kimlik dosyası bulunamadı.'],
  ]);
  return new StartupDiagnostic(`${service} [${checkProject}]: ${details.get(code) ??
    'Firebase SDK tanınan bir hata kodu döndürmedi.'}`);
}

async function start() {
  if (emulatorCheck) {
    if (process.env.FIREBASE_AUTH_EMULATOR_HOST !== '127.0.0.1:19099' ||
        process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:18081') {
      throw new StartupDiagnostic('Emülatör kontrolü yalnızca izole yerel portları kullanır.');
    }
  } else if (process.env.FIREBASE_AUTH_EMULATOR_HOST || process.env.FIRESTORE_EMULATOR_HOST) {
    throw new StartupDiagnostic('Canlı eşleşme emülatör ayarlarıyla başlatılamaz.');
  }
  const key = process.env.CHATMIU_VIDEO_KEY;
  const secret = process.env.CHATMIU_VIDEO_SECRET;
  if (!checkOnly && (!key || !secret)) {
    throw new StartupDiagnostic('Sunucu ortamında CHATMIU_VIDEO_KEY ve CHATMIU_VIDEO_SECRET gerekli.');
  }
  const app = initializeApp({
    projectId: checkProject,
    ...(emulatorCheck ? {} : {credential: applicationDefault()}),
  }, 'chatmiu-spark-check');
  try {
    if (!emulatorCheck) {
      try {
        await app.options.credential.getAccessToken();
      } catch (error) {
        const cause = error?.cause ?? error;
        const diagnostic = describeFirebaseFailure('Firebase ADC', cause);
        if (cause.code == null) {
          throw new StartupDiagnostic('Firebase ADC [chatmiu]: erişim belirteci alınamadı. Kimlik kaynağı veya belirteç erişimi doğrulanamadı.');
        }
        throw diagnostic;
      }
    }
    await getFirestore(app).doc('chatmiuConfig/revenue').get().catch(error => {
      throw describeFirebaseFailure('Firestore okuma', error);
    });
    await getAuth(app).getUser(randomUUID()).catch(error => {
      if (error.code !== 'auth/user-not-found') {
        throw describeFirebaseFailure('Firebase Auth okuma', error);
      }
    });
    if (firebaseOnly || emulatorCheck) {
      console.log(`Firebase Auth ve Firestore okuma kontrolleri başarılı [${checkProject}].`);
      return;
    }
    if (!key || !secret) {
      throw new StartupDiagnostic('Firebase kontrolleri geçti. LiveKit kontrolü için sunucu anahtarları gerekli.');
    }
    const testPair = process.env.CHATMIU_MATCH_TEST_PAIR?.split(',').map(uid => uid.trim());
    if (testPair) {
      if (testPair.length !== 2 || new Set(testPair).size !== 2 ||
          testPair.some(uid => !/^[A-Za-z0-9]{1,128}$/.test(uid))) {
        throw new StartupDiagnostic('İzole test için iki farklı Firebase Auth UID değeri gerekir.');
      }
      const accounts = await getAuth(app).getUsers(testPair.map(uid => ({ uid })));
      if (accounts.notFound.length || accounts.users.some(user =>
          !user.emailVerified || user.disabled || user.customClaims?.admin === true)) {
        throw new StartupDiagnostic('İki etkin, e-postası doğrulanmış normal test hesabı gerekir.');
      }
      const db = getFirestore(app);
      for (const uid of testPair) {
        const [profile, trust, access, moderation] = await db.getAll(
          db.doc(`users/${uid}`), db.doc(`chatmiuCreatorEligibility/${uid}`),
          db.doc(`demoChatAccess/${uid}`), db.doc(`accountModeration/${uid}`),
        );
        if (profile.get('declaredAdult') !== true || !hasCurrentMatchAge(trust) ||
            !access.exists || moderation.get('suspended') === true) {
          throw new StartupDiagnostic('İki test hesabının da mevcut yaş ve eşleşme denetimlerini geçmesi gerekir.');
        }
      }
    }
    try {
      await new RoomServiceClient(`https://${host}`, key, secret, { requestTimeout: 8 }).listRooms();
    } catch (error) {
      const status = Number(error?.status);
      const code = error?.cause?.code;
      if (['TimeoutError', 'AbortError'].includes(error?.name) ||
          ['ETIMEDOUT', 'UND_ERR_CONNECT_TIMEOUT'].includes(code)) {
        throw new StartupDiagnostic('LiveKit oda API isteği zaman aşımına uğradı.');
      }
      if ([401, 403].includes(status)) {
        throw new StartupDiagnostic(`LiveKit oda API yetkilendirmeyi reddetti (HTTP ${status}).`);
      }
      if (status === 429) {
        throw new StartupDiagnostic('LiveKit oda API istek sınırı döndürdü (HTTP 429).');
      }
      if (['ENOTFOUND', 'EAI_AGAIN'].includes(code)) {
        throw new StartupDiagnostic('LiveKit oda API adresi DNS üzerinden çözümlenemedi.');
      }
      throw new StartupDiagnostic('LiveKit oda API kontrolü tamamlanamadı.');
    }
  } finally {
    await deleteApp(app);
  }

  console.log('Firebase Auth, Firestore ve LiveKit oda API kontrolleri başarılı.');
  if (checkOnly) return;

  Object.assign(process.env, {
    CHATMIU_ENV: 'cloud',
    CHATMIU_FIREBASE_PROJECT_ID: projectId,
    CHATMIU_CLOUD_MATCH: 'pilot',
    CHATMIU_HTTP_BIND: 'loopback',
    CHATMIU_LIVEKIT_API_URL: `https://${host}`,
    CHATMIU_LIVEKIT_URL: `wss://${host}`,
  });
  await import('./match_server.mjs');
}

start().catch(error => {
  console.error(error instanceof StartupDiagnostic
    ? error.message : 'Başlatma sırasında beklenmeyen hata. Hassas SDK ayrıntıları gizlendi.');
  process.exitCode = 1;
});
