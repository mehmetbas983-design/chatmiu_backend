import { createHash } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { playAccountId } from './play_subscription.mjs';

const app = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.chatmiu.app';
const coinProducts = new Map(
  [75, 150, 225, 450, 800, 1600, 4200, 7500].map(coins => [`coin_pack_${coins}`, coins]),
);

const campaignOffers = new Map([
  ['coin_pack_75', 'jeton-75-35'],
  ['coin_pack_150', 'jeton-150-80'],
  ['coin_pack_225', 'jeton-225-110'],
  ['coin_pack_450', 'jeton-450-235'],
]);

export class CoinPurchaseError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
  }
}

export function createPlayCoinService({ db, publisher }) {
  const campaignMarker = uid => db.doc(`chatmiuCoinCampaignPurchases/launch/participants/${uid}`);

  async function campaignStatus(uid) {
    return { purchased: (await campaignMarker(uid).get()).exists };
  }

  async function prepare(uid, productId) {
    if (!coinProducts.has(productId)) throw new CoinPurchaseError(400, 'unknown-product');
    const { data } = await publisher.request({
      url: `${app}/oneTimeProducts/${productId}`, timeout: 5000,
    });
    if (!data?.purchaseOptions?.some(option => option.state === 'ACTIVE' && option.buyOption)) {
      throw new CoinPurchaseError(409, 'product-unavailable');
    }
    return { accountId: playAccountId(uid) };
  }

  async function redeem(uid, productId, token) {
    const unitCoins = coinProducts.get(productId);
    if (!unitCoins || typeof token !== 'string' || !token || token.length > 4096) {
      throw new CoinPurchaseError(400, 'invalid-purchase');
    }
    const encodedToken = encodeURIComponent(token);
    const purchaseUrl = `${app}/purchases/productsv2/tokens/${encodedToken}`;
    const readPurchase = async () => (await publisher.request({
      url: purchaseUrl, timeout: 5000,
    })).data;
    const purchase = await readPurchase();
    const items = purchase?.productLineItem;
    const item = items?.[0];
    const offer = item?.productOfferDetails;
    const test = purchase?.testPurchaseContext != null;
    if (purchase?.purchaseStateContext?.purchaseState !== 'PURCHASED' ||
        purchase.obfuscatedExternalAccountId !== playAccountId(uid) ||
        items?.length !== 1 || item.productId !== productId ||
        !Number.isSafeInteger(offer?.quantity) || offer.quantity < 1 ||
        !Number.isSafeInteger(unitCoins * offer.quantity)) {
      throw new CoinPurchaseError(409, 'unverified-purchase');
    }
    const coins = unitCoins * offer.quantity;
    const campaignPurchased = !test && typeof offer.offerId === 'string' &&
        campaignOffers.get(productId) === offer.offerId;
    const key = createHash('sha256').update(token).digest('hex');
    const receipt = db.doc(`chatmiuPlayCoinReceipts/${key}`);
    const walletCollection = test ? 'chatmiuPlayTestWallets' : 'chatmiuWallets';
    const wallet = db.doc(`${walletCollection}/${uid}`);
    const consumed = offer.consumptionState === 'CONSUMPTION_STATE_CONSUMED';

    await db.runTransaction(async tx => {
      const existing = await tx.get(receipt);
      if ((await tx.get(db.doc(`chatmiuPlayCoinVoids/${key}`))).exists) {
        throw new CoinPurchaseError(409, 'purchase-refunded');
      }
      if (existing.exists) {
        if (existing.get('uid') !== uid || existing.get('productId') !== productId ||
            existing.get('test') !== test || existing.get('coins') !== coins) {
          throw new CoinPurchaseError(409, 'receipt-conflict');
        }
        return;
      }
      if (consumed || offer.consumptionState !== 'CONSUMPTION_STATE_YET_TO_BE_CONSUMED' ||
          offer.refundableQuantity !== offer.quantity) {
        throw new CoinPurchaseError(409, 'unverified-purchase');
      }
      tx.create(receipt, {
        uid, productId, coins, test, orderId: purchase.orderId ?? null,
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.set(wallet, { purchased: FieldValue.increment(coins) }, { merge: true });
      if (campaignPurchased) {
        tx.set(campaignMarker(uid), { purchased: true }, { merge: true });
      }
      tx.create(wallet.collection('ledger').doc(`play_purchase_${key}`), {
        kind: 'playPurchase', productId, amount: coins, createdAt: FieldValue.serverTimestamp(),
      });
    });

    if (!consumed) {
      try {
        await publisher.request({
          method: 'POST', timeout: 5000,
          url: `${app}/purchases/products/${productId}/tokens/${encodedToken}:consume`,
        });
      } catch (error) {
        // A concurrent delivery or lost response can leave the order already consumed.
        const current = await readPurchase();
        if (current?.productLineItem?.[0]?.productOfferDetails?.consumptionState !==
            'CONSUMPTION_STATE_CONSUMED') throw error;
      }
    }
    return { coins, test, ...(campaignPurchased && { campaignPurchased: true }) };
  }
  async function refund({ productType, refundType, purchaseToken: token, orderId }) {
    if (productType !== 2 || ![1, 2].includes(refundType) ||
        typeof token !== 'string' || !token || token.length > 4096 ||
        typeof orderId !== 'string' || !orderId) return;
    const key = createHash('sha256').update(token).digest('hex');
    const receipt = db.doc(`chatmiuPlayCoinReceipts/${key}`);
    const marker = db.doc(`chatmiuPlayCoinVoids/${key}`);
    // Only authenticated Play push events reach here. Partial events give no count.
    let remaining = 0;
    if (refundType === 2) {
      const { data } = await publisher.request({
        url: `${app}/purchases/productsv2/tokens/${encodeURIComponent(token)}`, timeout: 5000,
      });
      const offer = data?.productLineItem?.[0]?.productOfferDetails;
      remaining = offer?.refundableQuantity;
      if (data?.orderId !== orderId || !Number.isSafeInteger(remaining) ||
          remaining < 0 || !(remaining < offer.quantity)) throw new Error('refund-not-ready');
    }
    await db.runTransaction(async tx => {
      const record = await tx.get(receipt);
      const prior = await tx.get(marker);
      if (!record.exists) {
        // Serialize against a delivery already in flight when the refund arrived.
        if (!prior.exists) tx.create(marker, { orderId, credited: false });
        return;
      }
      if (record.get('test') || record.get('orderId') !== orderId) return;
      const unit = coinProducts.get(record.get('productId'));
      const original = record.get('coins');
      if (!unit || !Number.isSafeInteger(original) || original <= 0 ||
          original % unit || remaining >= original / unit) throw new Error('invalid-refund');
      const total = original - remaining * unit;
      const delta = total - (prior.get('refunded') ?? 0);
      if (delta <= 0) return;
      const uid = record.get('uid');
      const wallet = db.doc(`chatmiuWallets/${uid}`);
      const balance = (await tx.get(wallet)).get('purchased') ?? 0;
      if (!Number.isSafeInteger(balance)) throw new Error('invalid-wallet');
      const debit = Math.min(delta, Math.max(0, balance));
      if (debit) tx.set(wallet, { purchased: balance - debit }, { merge: true });
      tx.set(marker, { uid, orderId, refunded: total,
        unrecovered: (prior.get('unrecovered') ?? 0) + delta - debit,
        updatedAt: FieldValue.serverTimestamp() });
      tx.create(wallet.collection('ledger').doc(`play_refund_${key}_${total}`), {
        kind: 'playRefund', productId: record.get('productId'), amount: -debit,
        unrecovered: delta - debit, createdAt: FieldValue.serverTimestamp(),
      });
    });
  }

  return { prepare, redeem, campaignStatus, refund };
}
