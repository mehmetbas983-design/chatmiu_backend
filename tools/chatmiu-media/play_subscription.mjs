import { createHash } from 'node:crypto';

export const playPublisherScope = 'https://www.googleapis.com/auth/androidpublisher';
const packageName = 'com.chatmiu.app';
const publisher = 'https://androidpublisher.googleapis.com/androidpublisher/v3';

export function playAccountId(uid) {
  return createHash('sha256').update(`chatmiu:play:${uid}`).digest('hex');
}

// Pass a server OAuth client with the Android Publisher scope and an
// allowlist from server configuration. This verifier does not grant access.
export async function verifyPlaySubscription(oauthClient, { uid, purchaseToken, productIds }) {
  if (typeof uid !== 'string' || !uid || typeof purchaseToken !== 'string' ||
      !purchaseToken || purchaseToken.length > 4096 || !productIds?.size) {
    return null;
  }
  const token = encodeURIComponent(purchaseToken);
  const url = `${publisher}/applications/${packageName}/purchases/subscriptionsv2/tokens/${token}`;
  let purchase;
  try {
    ({ data: purchase } = await oauthClient.request({ url, method: 'GET', timeout: 5000 }));
  } catch {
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
      purchase.acknowledgementState !== 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED') {
    return null;
  }
  const now = Date.now();
  if (!Array.isArray(purchase.lineItems)) return null;
  const validItems = purchase.lineItems
    .filter(item => item != null && productIds.has(item.productId) &&
      typeof item.expiryTime === 'string' && Date.parse(item.expiryTime) > now)
    .map(item => ({ productId: item.productId, expiresAt: Date.parse(item.expiryTime) }))
    .sort((a, b) => b.expiresAt - a.expiresAt);
  return validItems[0] ?? null;
}
