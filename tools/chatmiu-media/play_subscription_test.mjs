import assert from 'node:assert/strict';
import test from 'node:test';
import { createPlayVipService, playAccountId, verifyPlaySubscription } from './play_subscription.mjs';

const params = { uid: 'account1', purchaseToken: 'fixture', productIds: new Set(['vip']) };
const expiresAt = Date.now() + 60_000;
const active = {
  subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE',
  acknowledgementState: 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED',
  externalAccountIdentifiers: { obfuscatedExternalAccountId: playAccountId(params.uid) },
  lineItems: [{ productId: 'vip', expiryTime: new Date(expiresAt).toISOString() }],
};
const client = data => ({ request: async () => ({ data }) });

test('canceled VIP retains the paid period, but renewal and expiry use Play dates', async () => {
  const canceled = {...active, subscriptionState: 'SUBSCRIPTION_STATE_CANCELED'};
  assert.deepEqual(await verifyPlaySubscription(client(canceled), params), {productId:'vip', expiresAt});
  const renewedExpiry = expiresAt + 60_000;
  assert.deepEqual(await verifyPlaySubscription(client({
    ...active, lineItems: [{productId:'vip', expiryTime:new Date(renewedExpiry).toISOString()}],
  }), params), {productId:'vip', expiresAt:renewedExpiry});
  assert.equal(await verifyPlaySubscription(client({
    ...canceled, lineItems: [{productId:'vip', expiryTime:'2020-01-01T00:00:00Z'}],
  }), params), null);
});

test('malformed and revoked Play responses cannot grant VIP', async () => {
  for (const lineItems of [{}, [null], [{productId: 'vip', expiryTime: 2099}]]) {
    assert.equal(await verifyPlaySubscription(client({...active, lineItems}), params), null);
  }
  for (const subscriptionState of ['SUBSCRIPTION_STATE_EXPIRED', 'SUBSCRIPTION_STATE_ON_HOLD']) {
    assert.equal(await verifyPlaySubscription(client({...active, subscriptionState}), params), null);
  }
});

test('only a current, acknowledged purchase bound to the authenticated account verifies', async () => {
  assert.deepEqual(await verifyPlaySubscription(client(active), params), { productId: 'vip', expiresAt });
  assert.equal(await verifyPlaySubscription(client(active), { ...params, uid: 'account2' }), null);
  assert.equal(await verifyPlaySubscription(client({ ...active, testPurchase: {} }), params), null);
  assert.equal(await verifyPlaySubscription(client({ ...active, acknowledgementState: 'ACKNOWLEDGEMENT_STATE_PENDING' }), params), null);
  assert.equal(await verifyPlaySubscription(client({ ...active, lineItems: [{ productId: 'vip', expiryTime: '2020-01-01T00:00:00Z' }] }), params), null);
});

test('server acknowledges verified VIP, writes expiry and clears it after revocation', async () => {
  const documents = new Map();
  const ref = path => ({
    path,
    async get() {
      return { get: field => documents.get(path)?.[field] };
    },
  });
  const db = {
    doc: ref,
    async runTransaction(update) {
      return update({
        get: reference => reference.get(),
        set: (reference, data, options) => documents.set(reference.path, {
          ...(options?.merge ? documents.get(reference.path) : {}),
          ...data,
        }),
      });
    },
  };
  let purchase = {
    ...active,
    acknowledgementState: 'ACKNOWLEDGEMENT_STATE_PENDING',
    lineItems: [{ productId: 'vip_monthly', expiryTime: new Date(expiresAt).toISOString() }],
  };
  let acknowledgements = 0;
  const publisher = {
    async request({ method, url }) {
      if (method === 'POST') {
        assert.match(url, /\/subscriptions\/vip_monthly\/tokens\/fixture:acknowledge$/);
        acknowledgements++;
        purchase = { ...purchase, acknowledgementState: 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED' };
        return {};
      }
      return { data: purchase };
    },
  };
  const service = createPlayVipService({ db, publisher });
  assert.equal(await service.redeem('otherAccount', 'fixture'), null);
  assert.equal(acknowledgements, 0);
  assert.deepEqual(await service.redeem(params.uid, 'fixture'), { expiresAt });
  assert.equal(acknowledgements, 1);
  assert.equal(documents.get(`users/${params.uid}`).vipExpiresAt.toMillis(), expiresAt);
  const badges = `chatmiuPublicProfiles/${params.uid}/showcase/badges`;
  assert.deepEqual(Object.keys(documents.get(badges)), ['vipExpiresAt']);
  assert.equal(documents.get(badges).vipExpiresAt.toMillis(), expiresAt);
  assert.deepEqual(await service.redeem(params.uid, 'fixture'), { expiresAt });
  assert.equal(acknowledgements, 1);
  purchase = { ...purchase, subscriptionState: 'SUBSCRIPTION_STATE_EXPIRED' };
  assert.equal(await service.refresh(params.uid), null);
  assert.equal(documents.get(`users/${params.uid}`).vipExpiresAt, null);
  assert.equal(documents.get(badges).vipExpiresAt, null);
});

