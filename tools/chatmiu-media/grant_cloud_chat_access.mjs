import { applicationDefault, deleteApp, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const projectId = 'chatmiu';
const uids = [...new Set(process.argv.slice(2))];

async function grant() {
  if (process.env.CHATMIU_ENV !== 'cloud' ||
      process.env.CHATMIU_FIREBASE_PROJECT_ID !== projectId ||
      process.env.FIREBASE_AUTH_EMULATOR_HOST || process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Bu işlem açıkça belirtilen chatmiu bulut ortamını gerektirir.');
  }
  if (uids.length < 1 || uids.length > 10 ||
      uids.some(uid => !/^[A-Za-z0-9]{1,128}$/.test(uid))) {
    throw new Error('Yetkilendirilecek 1–10 mevcut Firebase Auth UID değeri gerekir.');
  }
  const app = initializeApp({ projectId, credential: applicationDefault() });
  try {
    const auth = getAuth(app);
    const db = getFirestore(app);
    const { users, notFound } = await auth.getUsers(uids.map(uid => ({ uid })));
    if (notFound.length || users.some(user =>
      user.disabled || !user.emailVerified || user.customClaims?.admin === true)) {
      throw new Error('Tüm hesaplar etkin, e-postası doğrulanmış ve normal kullanıcı olmalıdır.');
    }

    const created = await db.runTransaction(async transaction => {
      const accounts = await Promise.all(uids.map(async uid => {
        const access = db.doc(`demoChatAccess/${uid}`);
        const [profile, moderation, eligibility, existing] = await transaction.getAll(
          db.doc(`users/${uid}`),
          db.doc(`accountModeration/${uid}`),
          db.doc(`chatmiuCreatorEligibility/${uid}`),
          access,
        );
        if (profile.get('declaredAdult') !== true ||
            eligibility.get('adultVerified') !== true ||
            moderation.get('suspended') === true) {
          throw new Error('Tüm hesapların yetişkin uygunluğu doğrulanmış ve erişimi etkin olmalıdır.');
        }
        return { access, exists: existing.exists };
      }));

      const pending = accounts.filter(account => !account.exists);
      for (const { access } of pending) transaction.create(access, {});
      return pending.length;
    });

    console.log(`${created} sohbet izni oluşturuldu. Mevcut izinler korundu.`);
  } finally {
    await deleteApp(app);
  }
}

grant().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
