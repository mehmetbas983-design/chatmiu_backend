import assert from 'node:assert/strict';
import test from 'node:test';
import { createPlayCoinService } from './play_coin_purchase.mjs';
import { playAccountId } from './play_subscription.mjs';

function fixture({ state = 'PURCHASED', testPurchase = false, failConsume = false } = {}) {
  const documents = new Map();
  const writes = [];
  const ref = path => ({ path, collection: name => ({ doc: id => ref(`${path}/${name}/${id}`) }) });
  const db = {
    doc: ref,
    async runTransaction(callback) {
      const pending = [];
      const result = await callback({
        get: async ({ path }) => ({
          exists: documents.has(path),
          get: key => documents.get(path)?.[key],
        }),
        create: (reference, data) => pending.push({ ...reference, data }),
        set: (reference, data) => pending.push({ ...reference, data }),
      });
      for (const { path, data } of pending) {
        documents.set(path, data);
        writes.push(path);
      }
      return result;
    },
  };
  let consumed = false;
  const publisher = {
    async request({ method, url }) {
      if (url.includes('/oneTimeProducts/')) {
        return { data: { purchaseOptions: [{ state: 'ACTIVE', buyOption: {} }] } };
      }
      if (method === 'POST') {
        if (failConsume) {
          failConsume = false;
          throw new Error('temporary consume failure');
        }
        consumed = true;
        return {};
      }
      return {
        data: {
          obfuscatedExternalAccountId: playAccountId('buyer'),
          purchaseStateContext: { purchaseState: state },
          ...(testPurchase ? { testPurchaseContext: {} } : {}),
          productLineItem: [{
            productId: 'coin_pack_75',
            productOfferDetails: {
              quantity: 1,
              refundableQuantity: 1,
              consumptionState: consumed
                ? 'CONSUMPTION_STATE_CONSUMED'
                : 'CONSUMPTION_STATE_YET_TO_BE_CONSUMED',
            },
          }],
        },
      };
    },
  };
  return { service: createPlayCoinService({ db, publisher }), writes };
}

test('one Play purchase credits the wallet once and survives a consumption retry', async () => {
  const { service, writes } = fixture({ failConsume: true });
  assert.deepEqual(await service.prepare('buyer', 'coin_pack_75'), {
    accountId: playAccountId('buyer'),
  });
  await assert.rejects(service.redeem('buyer', 'coin_pack_75', 'receipt'), /temporary/);
  assert.deepEqual(await service.redeem('buyer', 'coin_pack_75', 'receipt'), { coins: 75, test: false });
  assert.deepEqual(await service.redeem('buyer', 'coin_pack_75', 'receipt'), { coins: 75, test: false });
  assert.equal(writes.filter(path => path === 'chatmiuWallets/buyer').length, 1);
  assert.equal(writes.filter(path => path.includes('/ledger/')).length, 1);
});

test('wrong account, wrong product, pending and canceled purchases credit nothing', async () => {
  const { service, writes } = fixture();
  await assert.rejects(service.redeem('otherBuyer', 'coin_pack_75', 'receipt'), /unverified/);
  await assert.rejects(service.redeem('buyer', 'coin_pack_150', 'receipt'), /unverified/);
  assert.deepEqual(writes, []);
  for (const state of ['PENDING', 'CANCELLED']) {
    const pending = fixture({ state });
    await assert.rejects(pending.service.redeem('buyer', 'coin_pack_75', 'receipt'), /unverified/);
    assert.deepEqual(pending.writes, []);
  }
});

test('a verified license test purchase credits only the test wallet once', async () => {
  const { service, writes } = fixture({ testPurchase: true });
  assert.deepEqual(await service.redeem('buyer', 'coin_pack_75', 'receipt'), { coins: 75, test: true });
  assert.deepEqual(await service.redeem('buyer', 'coin_pack_75', 'receipt'), { coins: 75, test: true });
  assert.equal(writes.filter(path => path === 'chatmiuPlayTestWallets/buyer').length, 1);
  assert.equal(writes.filter(path => path.startsWith('chatmiuPlayTestWallets/buyer/ledger/')).length, 1);
  assert.equal(writes.some(path => path.startsWith('chatmiuWallets/')), false);
});
