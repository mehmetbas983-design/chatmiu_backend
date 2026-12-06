import { FieldValue } from 'firebase-admin/firestore';

const prices = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 20, 25, 30, 40,
  55, 75, 100, 160, 250, 350, 500, 750, 1000, 1250, 1500, 1750, 2000, 2250, 2500,
];

export async function sendGift(db, uid, room, { giftId, operation, expectedPrice }) {
  if (typeof giftId !== 'string' || !/^gift_([1-9]|[1-9][0-9]|1[01][0-9]|120)$/.test(giftId) ||
      typeof operation !== 'string' || !/^[A-Za-z0-9]{20}$/.test(operation) ||
      !Number.isSafeInteger(expectedPrice) || expectedPrice < 1 || expectedPrice > 2500) {
    return 'invalid-gift';
  }
  const wallet = db.doc(`chatmiuWallets/${uid}`);
  const receipt = wallet.collection('ledger').doc(`gift_${operation}`);
  return db.runTransaction(async (transaction) => {
    const previous = await transaction.get(receipt);
    if (previous.exists) {
      return previous.get('giftId') === giftId && previous.get('room') === room
        ? null : 'invalid-gift';
    }

    const [listing, balance, override] = await transaction.getAll(
      db.doc(`chatmiuLive/${room}`), wallet, db.doc(`chatmiuGiftPrices/${giftId}`),
    );
    const host = listing.get('hostUid');
    if (!host || host === uid || listing.get('confirmedAt')?.toMillis() < Date.now() - 30_000) {
      return 'gift-forbidden';
    }
    const [actorStatus, hostStatus, outbound, inbound] = await transaction.getAll(
      db.doc(`accountModeration/${uid}`),
      db.doc(`accountModeration/${host}`),
      db.doc(`demoChatBlocks/${uid}/peers/${host}`),
      db.doc(`demoChatBlocks/${host}/peers/${uid}`),
    );
    if (actorStatus.get('suspended') === true || hostStatus.get('suspended') === true ||
        outbound.exists || inbound.exists) return 'gift-forbidden';

    const index = Number(giftId.slice(5)) - 1;
    const price = override.get('price') ?? prices[index >= 100 ? 10 + index - 100 : Math.floor(index / 10)];
    if (price !== expectedPrice) return 'price-changed';
    const bonus = balance.get('bonus') ?? 0;
    const purchased = balance.get('purchased') ?? 0;
    if (!Number.isSafeInteger(bonus) || !Number.isSafeInteger(purchased) || bonus < 0 || purchased < 0) {
      return 'invalid-wallet';
    }
    const fromBonus = Math.min(bonus, price);
    const fromPurchased = price - fromBonus;
    if (purchased < fromPurchased) return 'insufficient-coins';
    transaction.set(wallet, { bonus: bonus - fromBonus, purchased: purchased - fromPurchased }, { merge: true });
    transaction.create(receipt, {
      kind: 'gift', giftId, room, recipientUid: host, amount: -price, fromBonus, fromPurchased,
      createdAt: FieldValue.serverTimestamp(),
    });
    return null;
  });
}
