import { createHash } from 'node:crypto';
import { FieldValue } from 'firebase-admin/firestore';
import { playAccountId } from './play_subscription.mjs';

const app = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.chatmiu.app';
const coinProducts = new Map(
  [75, 150, 225, 450, 800, 1600, 4200, 7500].map(coins => [`coin_pack_${coins}`, coins]),
);

export class CoinPurchaseError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
  }
}

export function createPlayCoinService({ db, publisher }) {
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
    const key = createHash('sha256').update(token).digest('hex');
    const receipt = db.doc(`chatmiuPlayCoinReceipts/${key}`);
    const walletCollection = test ? 'chatmiuPlayTestWallets' : 'chatmiuWallets';
    const wallet = db.doc(`${walletCollection}/${uid}`);
    const consumed = offer.consumptionState === 'CONSUMPTION_STATE_CONSUMED';

    await db.runTransaction(async tx => {
      const existing = await tx.get(receipt);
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
    return { coins, test };
  }
  return { prepare, redeem };
}
