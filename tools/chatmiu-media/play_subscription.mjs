import { createHash } from 'node:crypto';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';

export const playPublisherScope = 'https://www.googleapis.com/auth/androidpublisher';
const packageName = 'com.chatmiu.app';
const publisherUrl = 'https://androidpublisher.googleapis.com/androidpublisher/v3';

export function playAccountId(uid) {
  return createHash('sha256').update(`chatmiu:play:${uid}`).digest('hex');
}

// Pass a server OAuth client with the Android Publisher scope and an
// allowlist from server configuration. This verifier does not grant access.
export async function verifyPlaySubscription(oauthClient, {
  uid, purchaseToken, productIds, allowPendingAcknowledgement = false,
}) {
  if (typeof uid !== 'string' || !uid || typeof purchaseToken !== 'string' ||
      !purchaseToken || purchaseToken.length > 4096 || !productIds?.size) {
    return null;
  }
  const token = encodeURIComponent(purchaseToken);
  const url = `${publisherUrl}/applications/${packageName}/purchases/subscriptionsv2/tokens/${token}`;
  let purchase;
  try {
    ({ data: purchase } = await oauthClient.request({ url, method: 'GET', timeout: 5000 }));
  } catch (error) {
    if (error?.response?.status === 410) return null;
    // Publisher errors may include the purchase token in their request URL.
    throw new Error('Google Play aboneliği doğrulanamadı.');
  }
  if (!purchase || purchase.testPurchase != null ||
      purchase.externalAccountIdentifiers?.obfuscatedExternalAccountId !== playAccountId(uid) ||
      ![
        'SUBSCRIPTION_STATE_ACTIVE',
        'SUBSCRIPTION_STATE_IN_GRACE_PERIOD',
        'SUBSCRIPTION_STATE_CANCELED',
      ].includes(purchase.subscriptionState) ||
      (purchase.acknowledgementState !== 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED' &&
       !(allowPendingAcknowledgement && purchase.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING'))) {
    return null;
  }
  const now = Date.now();
  if (!Array.isArray(purchase.lineItems)) return null;
  const validItems = purchase.lineItems
    .filter(item => item != null && productIds.has(item.productId) &&
      typeof item.expiryTime === 'string' && Date.parse(item.expiryTime) > now)
    .map(item => ({ productId: item.productId, expiresAt: Date.parse(item.expiryTime) }))
    .sort((a, b) => b.expiresAt - a.expiresAt);
  const verified = validItems[0];
  if (!verified) return null;
  return purchase.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING'
    ? { ...verified, needsAcknowledgement: true }
    : verified;
}

export const vipProductId = 'vip_monthly';
const vipProducts = new Set([vipProductId]);
const purchaseKey = token => createHash('sha256').update(token).digest('hex');

export function createPlayVipService({ db, publisher }) {
  const record = uid => db.doc(`chatmiuPlayVip/${uid}`);

  async function sync(uid, purchaseToken, allowAcknowledgement) {
    if (typeof purchaseToken !== 'string' || !purchaseToken || purchaseToken.length > 4096) return null;
    const checkedAt = Date.now();
    const params = { uid, purchaseToken, productIds: vipProducts };
    let verified = await verifyPlaySubscription(publisher, {
      ...params, allowPendingAcknowledgement: allowAcknowledgement,
    });
    if (verified?.needsAcknowledgement) {
      const token = encodeURIComponent(purchaseToken);
      try {
        await publisher.request({
          method: 'POST', timeout: 5000, data: {},
          url: `${publisherUrl}/applications/${packageName}/purchases/subscriptions/${vipProductId}/tokens/${token}:acknowledge`,
        });
      } catch {
        verified = await verifyPlaySubscription(publisher, params);
        if (!verified) throw new Error('Google Play aboneliği onaylanamadı.');
      }
    }

    const entitlement = record(uid);
    const profile = db.doc(`users/${uid}`);
    const badges = db.doc(`chatmiuPublicProfiles/${uid}/showcase/badges`);
    return db.runTransaction(async tx => {
      const current = await tx.get(entitlement);
      const currentToken = current.get('purchaseToken');
      const currentExpiry = current.get('expiresAt')?.toMillis() ?? 0;
      const active = currentExpiry > Date.now() ? { expiresAt: currentExpiry } : null;
      if (!verified) {
        if (purchaseToken === currentToken && checkedAt >= (current.get('checkedAt') ?? 0)) {
          tx.set(entitlement, { expiresAt: null, checkedAt }, { merge: true });
          tx.set(profile, { vip: false, vipExpiresAt: null }, { merge: true });
          tx.set(badges, { vipExpiresAt: null }, { merge: true });
          return null;
        }
        return allowAcknowledgement ? null : active;
      }
      if (checkedAt < (current.get('checkedAt') ?? 0) ||
          (!allowAcknowledgement && currentToken !== purchaseToken) ||
          (currentToken !== purchaseToken && currentExpiry > verified.expiresAt)) return active;

      const expiresAt = Timestamp.fromMillis(verified.expiresAt);
      tx.set(entitlement, { purchaseToken, purchaseKey: purchaseKey(purchaseToken), expiresAt, checkedAt });
      tx.set(badges, { vipExpiresAt: expiresAt }, { merge: true });
      tx.set(profile, {
        vip: true, vipExpiresAt: expiresAt,
        ...(currentToken !== purchaseToken ? { vipStartedAt: FieldValue.serverTimestamp() } : {}),
      }, { merge: true });
      return { expiresAt: verified.expiresAt };
    });
  }

  return {
    redeem: (uid, purchaseToken) => sync(uid, purchaseToken, true),
    async refresh(uid) {
      const snapshot = await record(uid).get();
      const token = snapshot.get('purchaseToken');
      return token ? sync(uid, token, false) : null;
    },
    async refreshFromNotification(token) {
      if (typeof token !== 'string' || !token || token.length > 4096) return;
      const matches = await db.collection('chatmiuPlayVip').where('purchaseKey', '==', purchaseKey(token)).limit(1).get();
      const owner = matches.docs[0]?.id;
      if (owner) await sync(owner, token, false);
    },
  };
}
