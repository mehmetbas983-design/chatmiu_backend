import assert from 'node:assert/strict';
import { deleteApp, initializeApp } from 'firebase-admin/app';
import { Timestamp, getFirestore } from 'firebase-admin/firestore';
import { sendGift } from './gifts.mjs';

export async function verifyGifts(uid, host) {
  process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:18081';
  const app = initializeApp({ projectId: 'demo-sohbet-admin-test' }, 'gift-test');
  try {
    const db = getFirestore(app);
    const room = 'gift-test';
    await db.doc(`chatmiuLive/${room}`).set({
      hostUid: host, viewerCount: 0, confirmedAt: Timestamp.now(), startedAt: Timestamp.now(),
    });
    await db.doc('chatmiuGiftPrices/gift_1').set({ price: 1 });
    const send = (giftId, operation, expectedPrice) =>
      sendGift(db, uid, room, { giftId, operation: operation.repeat(20), expectedPrice });

    assert.equal(await send('gift_1', 'o', 2), 'price-changed');
    const replay = await Promise.all([send('gift_1', 'a', 1), send('gift_1', 'a', 1)]);
    assert.deepEqual(replay, [null, null]);
    const conflict = await Promise.all([send('gift_31', 'b', 4), send('gift_31', 'c', 4)]);
    assert.deepEqual(conflict.sort(), ['insufficient-coins', null]);
    const wallet = await db.doc(`chatmiuWallets/${uid}`).get();
    assert.equal(wallet.get('bonus'), 0);
    assert.equal(wallet.get('purchased'), 0);
    const ledger = await wallet.ref.collection('ledger').where('kind', '==', 'gift').get();
    assert.equal(ledger.size, 2);
    assert.equal(ledger.docs.reduce((total, doc) => total + doc.get('fromBonus'), 0), 5);
    assert.equal(ledger.docs.reduce((total, doc) => total + doc.get('fromPurchased'), 0), 0);
    await db.doc(`demoChatBlocks/${host}/peers/${uid}`).set({ label: 'Test' });
    assert.equal(await send('gift_1', 'd', 1), 'gift-forbidden');
    await db.doc(`demoChatBlocks/${host}/peers/${uid}`).delete();
  } finally {
    await deleteApp(app);
  }
}
