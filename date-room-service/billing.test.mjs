import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { after, test } from 'node:test';
import { initializeApp as initializeAdmin, deleteApp as deleteAdmin } from 'firebase-admin/app';
import { getFirestore as adminFirestore } from 'firebase-admin/firestore';
import { initializeApp, deleteApp } from 'firebase/app';
import { connectFirestoreEmulator, doc, getFirestore, setDoc } from 'firebase/firestore/lite';
import {
  admissionStatus,
  cancelAdmission,
  openAdmission,
  readPaidRoom,
  selectCard,
  settlePair,
} from './billing.mjs';

const endpoint = process.env.FIRESTORE_EMULATOR_HOST;
assert.match(endpoint ?? '', /^127\.0\.0\.1:\d+$/);
const port = Number(endpoint.split(':')[1]);
const projectId = 'demo-date-room-billing';
const clients = [];
const adminApp = initializeAdmin({ projectId }, 'date-billing-test-fixtures');
const admin = adminFirestore(adminApp);

function client(uid, billing = false) {
  const app = initializeApp({ projectId, apiKey: 'demo-key' }, randomUUID());
  clients.push(app);
  const db = getFirestore(app);
  connectFirestoreEmulator(db, '127.0.0.1', port, {
    mockUserToken: { sub: uid, dateRoomBilling: billing },
  });
  return db;
}

const db = client('chatmiu-date-room-billing-v1', true);
const amount = { purchased: 7, bonus: 35, untouched: true };

async function fixture() {
  const wallet = admin.collection('chatmiuWallets').doc();
  await wallet.set(amount);
  return wallet;
}

const attempt = () => admin.collection('unused-test-ids').doc().id;
const walletValue = async wallet => {
  const { purchased, bonus, untouched } = (await wallet.get()).data();
  return { purchased, bonus, untouched };
};

after(async () => {
  await Promise.all(clients.map(app => deleteApp(app)));
  await deleteAdmin(adminApp);
});

test('the entry and refund are idempotent and restore both coin buckets', async () => {
  const wallet = await fixture();
  const id = attempt();
  await Promise.all([openAdmission(wallet.id, id, db), openAdmission(wallet.id, id, db)]);
  assert.deepEqual(await walletValue(wallet), { purchased: 0, bonus: 27, untouched: true });
  assert.equal((await wallet.collection('ledger').doc(`dateRoomEntry_${id}`).get()).get('amount'), -15);

  await Promise.all([cancelAdmission(wallet.id, id, db), cancelAdmission(wallet.id, id, db)]);
  assert.deepEqual(await walletValue(wallet), amount);
  assert.equal((await wallet.collection('ledger').doc(`dateRoomRefund_${id}`).get()).get('amount'), 15);

  const another = attempt();
  await openAdmission(wallet.id, another, db);
  assert.deepEqual(await walletValue(wallet), { purchased: 0, bonus: 27, untouched: true });
});

test('a charge arriving after cancellation cannot reopen that entry', async () => {
  const wallet = await fixture();
  const id = attempt();
  assert.equal((await cancelAdmission(wallet.id, id, db)).state, 'cancelled');
  assert.equal((await openAdmission(wallet.id, id, db)).state, 'cancelled');
  assert.deepEqual(await walletValue(wallet), amount);
});

async function waitingPair() {
  const [first, second] = await Promise.all([fixture(), fixture()]);
  const firstId = attempt(), secondId = attempt();
  await openAdmission(first.id, firstId, db);
  await openAdmission(second.id, secondId, db);
  await selectCard(first.id, firstId, 'Love', 'female', db);
  await selectCard(second.id, secondId, 'Love', 'male', db);
  const room = {
    id: randomUUID(), card: 'Love', members: [first.id, second.id],
    expiresAt: Date.now() + 60_000, closed: false,
  };
  return { first, second, firstId, secondId, room };
}

test('a completed match keeps both charges and persists the room', async () => {
  const { first, second, firstId, secondId, room } = await waitingPair();
  await settlePair(first.id, firstId, second.id, secondId, room, db);
  assert.deepEqual(await cancelAdmission(first.id, firstId, db), { state: 'matched', roomId: room.id });
  assert.deepEqual(await cancelAdmission(second.id, secondId, db), { state: 'matched', roomId: room.id });
  assert.equal((await readPaidRoom(room.id, db)).card, 'Love');
  const remaining = { purchased: 0, bonus: 27, untouched: true };
  assert.deepEqual(await walletValue(first), remaining);
  assert.deepEqual(await walletValue(second), remaining);
});

test('matching and cancelling concurrently never produce a refund in a paid room', async () => {
  const { first, second, firstId, secondId, room } = await waitingPair();
  await Promise.all([
    cancelAdmission(first.id, firstId, db),
    settlePair(first.id, firstId, second.id, secondId, room, db),
  ]);
  const firstState = await admissionStatus(first.id, firstId, db);
  const secondState = await admissionStatus(second.id, secondId, db);
  if (firstState.state === 'refunded') {
    assert.equal(secondState.state, 'reserved');
    assert.equal(await readPaidRoom(room.id, db), undefined);
    assert.deepEqual(await walletValue(first), amount);
  } else {
    assert.equal(firstState.state, 'matched');
    assert.equal(secondState.state, 'matched');
    assert.equal((await readPaidRoom(room.id, db)).id, room.id);
    assert.equal((await walletValue(first)).bonus, 27);
  }
});

test('a regular account cannot write the billing state', async () => {
  const wallet = await fixture();
  const regular = client(wallet.id);
  const billingState = doc(regular, 'chatmiuDateRoomBilling', wallet.id);
  await assert.rejects(setDoc(billingState, { activeId: attempt() }), { code: 'permission-denied' });
});
