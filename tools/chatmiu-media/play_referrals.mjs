import { createHash, randomBytes } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';

const packageName = 'com.chatmiu.app';
const reward = 30;
const monthlyLimit = 5;
const monthFormatter = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Europe/Istanbul', year: 'numeric', month: '2-digit',
});
const referrerLifetime = 90 * 24 * 60 * 60 * 1000;
const clockTolerance = 5 * 60 * 1000;
const codeFormat = /^[A-Za-z0-9_-]{24}$/;
const deviceFormat = /^[a-f0-9]{64}$/;

export class ReferralError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
  }
}

export function createReferralService({ db, auth, integrity, now = Date.now }) {
  async function issue(uid, device) {
    if (typeof device !== 'string' || !deviceFormat.test(device)) {
      throw new ReferralError(400, 'invalid-device');
    }
    const profile = db.doc(`users/${uid}`);
    const owner = db.doc(`chatmiuReferralOwners/${uid}`);
    const ownDevice = owner.collection('devices').doc(device);
    const candidate = randomBytes(18).toString('base64url');
    const code = await db.runTransaction(async tx => {
      const [account, current] = await tx.getAll(profile, owner);
      if (account.get('declaredAdult') !== true) {
        throw new ReferralError(403, 'account-incomplete');
      }
      if (current.exists) {
        tx.set(ownDevice, { registered: true }, { merge: true });
        return current.get('code');
      }
      tx.create(owner, { code: candidate });
      tx.create(db.doc(`chatmiuReferralCodes/${candidate}`), {
        uid, issuedAt: FieldValue.serverTimestamp(),
      });
      tx.create(ownDevice, { registered: true });
      return candidate;
    });
    const link = new URL('https://play.google.com/store/apps/details');
    link.searchParams.set('id', packageName);
    link.searchParams.set('referrer', `chatmiu_invite=${code}`);
    return { link: link.toString() };
  }

  async function claim(uid, { code, device, click, installed, proof }) {
    if (typeof code !== 'string' || !codeFormat.test(code) ||
        typeof device !== 'string' || !deviceFormat.test(device) ||
        !Number.isSafeInteger(click) || !Number.isSafeInteger(installed) ||
        typeof proof !== 'string' || !proof || proof.length > 20000) {
      throw new ReferralError(400, 'invalid-referral');
    }
    const currentTime = now();
    const clickTime = click * 1000;
    const installTime = installed * 1000;
    const claimRef = db.doc(`chatmiuReferralClaims/${uid}`);
    const codeRef = db.doc(`chatmiuReferralCodes/${code}`);
    const [previous, invite] = await db.getAll(claimRef, codeRef);
    if (previous.exists) return { credited: false, alreadyCredited: true };
    const inviter = invite.get('uid');
    const issuedAt = invite.get('issuedAt')?.toMillis();
    if (!inviter || inviter === uid || !Number.isFinite(issuedAt) ||
        clickTime < issuedAt - clockTolerance || clickTime > installTime ||
        installTime > currentTime + clockTolerance || currentTime - installTime > referrerLifetime) {
      throw new ReferralError(409, 'ineligible-referral');
    }
    const account = await auth.getUser(uid);
    const created = Date.parse(account.metadata.creationTime);
    if (!Number.isFinite(created) || created < installTime - 1000 || created > currentTime + clockTolerance) {
      throw new ReferralError(409, 'existing-account');
    }
    const requestHash = createHash('sha256').update(`referral-v1:${uid}:${code}:${device}:${click}:${installed}`)
      .digest('base64url');
    const { data } = await integrity.request({
      method: 'POST',
      url: `https://playintegrity.googleapis.com/v1/${packageName}:decodeIntegrityToken`,
      data: { integrity_token: proof },
      timeout: 10000,
    });
    const verdict = data?.tokenPayloadExternal;
    const request = verdict?.requestDetails;
    const age = currentTime - Number(request?.timestampMillis);
    if (request?.requestPackageName !== packageName || request.requestHash !== requestHash ||
        !Number.isFinite(age) || age < -30000 || age > 120000 ||
        verdict.appIntegrity?.appRecognitionVerdict !== 'PLAY_RECOGNIZED' ||
        verdict.appIntegrity.packageName !== packageName ||
        verdict.accountDetails?.appLicensingVerdict !== 'LICENSED' ||
        !verdict.deviceIntegrity?.deviceRecognitionVerdict?.includes('MEETS_DEVICE_INTEGRITY')) {
      throw new ReferralError(403, 'unverified-play-install');
    }

    const profile = db.doc(`users/${uid}`);
    const inviterProfile = db.doc(`users/${inviter}`);
    const inviterDevice = db.doc(`chatmiuReferralOwners/${inviter}/devices/${device}`);
    const install = db.doc(`chatmiuReferralDevices/${device}`);
    const wallet = db.doc(`chatmiuWallets/${inviter}`);
    const month = monthFormatter.formatToParts(created);
    const year = month.find(part => part.type === 'year').value;
    const monthNumber = month.find(part => part.type === 'month').value;
    const monthly = db.doc(`chatmiuReferralOwners/${inviter}/months/${year}-${monthNumber}`);
    return db.runTransaction(async tx => {
      const [claimed, deviceClaim, ownDevice, invitedAccount, invitingAccount, monthlyRewards] =
        await tx.getAll(claimRef, install, inviterDevice, profile, inviterProfile, monthly);
      if (claimed.exists) return { credited: false, alreadyCredited: true };
      if (deviceClaim.exists || ownDevice.exists || invitingAccount.get('declaredAdult') !== true ||
          invitedAccount.get('declaredAdult') !== true) {
        throw new ReferralError(409, 'ineligible-referral');
      }
      const rewardedCount = monthlyRewards.get('rewardedCount') ?? 0;
      if (rewardedCount >= monthlyLimit) return { credited: false, monthlyLimitReached: true };

      const createdAt = FieldValue.serverTimestamp();
      tx.set(monthly, { rewardedCount: rewardedCount + 1 }, { merge: true });
      tx.create(claimRef, { inviter, code, amount: reward, createdAt });
      tx.create(install, { createdAt });
      tx.set(wallet, { purchased: FieldValue.increment(reward) }, { merge: true });
      tx.create(wallet.collection('ledger').doc(`referral_${uid}`), {
        kind: 'referralReward', amount: reward, createdAt,
      });
      return { credited: true };
    });
  }

  return { issue, claim };
}
