import { getAuth as getAdminAuth } from 'firebase-admin/auth';
import { deleteApp, initializeApp } from 'firebase/app';
import { getAuth, signInWithCustomToken } from 'firebase/auth';
import { doc, getDoc, getFirestore, runTransaction, serverTimestamp, snapshotEqual } from 'firebase/firestore/lite';

const entryPrice = 15;
const billingUid = 'chatmiu-date-room-billing-v1';
const attemptPattern = /^[a-zA-Z0-9]{20}$/;
const projectId = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON ?? '{}').project_id;
// This is the same public Firebase API key distributed in the Chatmiu app.
const apiKey = process.env.DATE_ROOM_FIREBASE_API_KEY ||
  (projectId === 'chatmiu' ? 'AIzaSyCD6bBnfjb4Vbcp0xu_BBFThONbmTz3EXE' : undefined);
export const billingConfigured = Boolean(projectId && apiKey);

export class BillingError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

let store;

async function connect() {
  if (!billingConfigured) throw new BillingError(503, 'billing_unavailable');
  const app = initializeApp({ apiKey, projectId }, 'date-room-billing');
  try {
    const token = await getAdminAuth().createCustomToken(billingUid, { dateRoomBilling: true });
    await signInWithCustomToken(getAuth(app), token);
    return getFirestore(app);
  } catch (error) {
    await deleteApp(app);
    throw error;
  }
}

function database() {
  store ??= connect().catch(error => {
    store = undefined;
    throw error;
  });
  return store;
}

async function runBillingTransaction(db, action) {
  for (let retry = 0; ; retry++) {
    const reads = new Map();
    try {
      return await runTransaction(db, transaction => {
        reads.clear();
        return action(transaction, async ref => {
          const snapshot = await transaction.get(ref);
          reads.set(ref, snapshot);
          return snapshot.data();
        });
      });
    } catch (error) {
      // Rules can observe a concurrent commit before Firestore returns its
      // normal transaction-conflict status. Only retry with proven stale data.
      if (error.code !== 'permission-denied' || retry === 3) throw error;
      const changed = await Promise.all([...reads].map(async ([ref, before]) =>
        !snapshotEqual(before, await getDoc(ref))));
      if (!changed.some(Boolean)) throw error;
    }
  }
}

function references(db, uid, id) {
  if (typeof id !== 'string' || !attemptPattern.test(id)) {
    throw new BillingError(400, 'invalid_admission');
  }
  const billing = doc(db, 'chatmiuDateRoomBilling', uid);
  return {
    billing,
    attempt: doc(billing, 'attempts', id),
    wallet: doc(db, 'chatmiuWallets', uid),
  };
}

function balance(wallet, field) {
  const value = wallet?.[field] ?? 0;
  if (!Number.isSafeInteger(value) || value < 0) {
    throw new BillingError(409, 'invalid_wallet');
  }
  return value;
}

function publicState(attempt) {
  if (attempt.state === 'matched') {
    return { state: 'matched', roomId: attempt.roomId };
  }
  return { state: attempt.state };
}

export async function activeAdmission(uid, db) {
  db ??= await database();
  const record = await getDoc(doc(db, 'chatmiuDateRoomBilling', uid));
  return { id: record.data()?.activeId || null };
}

export async function openAdmission(uid, id, db) {
  db ??= await database();
  const { billing, attempt, wallet } = references(db, uid, id);
  return runBillingTransaction(db, async (transaction, read) => {
    const existing = (await read(attempt));
    if (existing) return publicState(existing);
    const active = (await read(billing))?.activeId;
    if (active) throw new BillingError(409, 'admission_in_progress');
    const walletData = (await read(wallet));
    const purchased = balance(walletData, 'purchased');
    const bonus = balance(walletData, 'bonus');
    if (purchased + bonus < entryPrice) {
      throw new BillingError(409, 'insufficient_coins');
    }

    const chargedPurchased = Math.min(entryPrice, purchased);
    const chargedBonus = entryPrice - chargedPurchased;
    transaction.update(wallet, {
      purchased: purchased - chargedPurchased,
      bonus: bonus - chargedBonus,
      dateRoomOperationId: id,
    });
    transaction.set(attempt, {
      state: 'reserved',
      purchased: chargedPurchased,
      bonus: chargedBonus,
      createdAt: serverTimestamp(),
    });
    transaction.set(billing, { activeId: id });
    transaction.set(doc(wallet, 'ledger', `dateRoomEntry_${id}`), {
      kind: 'dateRoomEntry',
      amount: -entryPrice,
      createdAt: serverTimestamp(),
    });
    return { state: 'reserved' };
  });
}

export async function cancelAdmission(uid, id, db) {
  db ??= await database();
  const { billing, attempt, wallet } = references(db, uid, id);
  return runBillingTransaction(db, async (transaction, read) => {
    const existing = (await read(attempt));
    if (!existing) {
      transaction.set(attempt, { state: 'cancelled', createdAt: serverTimestamp() });
      return { state: 'cancelled' };
    }
    if (existing.state !== 'reserved') return publicState(existing);

    const walletData = (await read(wallet));
    const purchased = balance(walletData, 'purchased');
    const bonus = balance(walletData, 'bonus');
    transaction.update(wallet, {
      purchased: purchased + existing.purchased,
      bonus: bonus + existing.bonus,
      dateRoomOperationId: id,
    });
    transaction.update(attempt, { state: 'refunded', resolvedAt: serverTimestamp() });
    transaction.set(billing, { activeId: '' });
    transaction.set(doc(wallet, 'ledger', `dateRoomRefund_${id}`), {
      kind: 'dateRoomRefund',
      amount: entryPrice,
      createdAt: serverTimestamp(),
    });
    return { state: 'refunded' };
  });
}

export async function admissionStatus(uid, id, db) {
  db ??= await database();
  const { attempt } = references(db, uid, id);
  const admission = (await getDoc(attempt)).data();
  if (!admission) throw new BillingError(404, 'admission_not_found');
  return publicState(admission);
}

export async function selectCard(uid, id, card, gender, db) {
  db ??= await database();
  const { attempt } = references(db, uid, id);
  const selection = (transaction, current) => {
    if (current?.state === 'matched') return publicState(current);
    if (!current || current.state !== 'reserved') {
      throw new BillingError(409, 'admission_closed');
    }
    if (current.card && (current.card !== card || current.gender !== gender)) {
      throw new BillingError(409, 'admission_card_locked');
    }
    if (!current.card) transaction.update(attempt, { card, gender });
    return publicState(current);
  };

  const current = (await getDoc(attempt)).data();
  if (current?.card) return selection(null, current);
  return runBillingTransaction(db, async (transaction, read) =>
    selection(transaction, await read(attempt)));
}

export async function settlePair(uid, id, peer, peerId, room, db) {
  db ??= await database();
  const first = references(db, uid, id);
  const second = references(db, peer, peerId);
  return runBillingTransaction(db, async (transaction, read) => {
    const own = (await read(first.attempt));
    const other = (await read(second.attempt));
    if (own?.state !== 'reserved' || other?.state !== 'reserved') {
      return { own: own?.state, roomId: own?.roomId, other: other?.state };
    }

    if (own.card !== room.card || other.card !== room.card ||
        !['female', 'male'].includes(own.gender) || !['female', 'male'].includes(other.gender) ||
        own.gender === other.gender) {
      throw new BillingError(409, 'card_pair_ineligible');
    }
    const resolution = { state: 'matched', roomId: room.id, resolvedAt: serverTimestamp() };
    transaction.update(first.attempt, resolution);
    transaction.update(second.attempt, resolution);
    transaction.set(first.billing, { activeId: '' });
    transaction.set(second.billing, { activeId: '' });
    transaction.set(doc(db, 'chatmiuDateRoomPaidRooms', room.id), {
      ...room, admissions: [id, peerId],
    });
    return { own: 'matched', roomId: room.id, other: 'matched' };
  });
}

export async function readPaidRoom(id, db) {
  db ??= await database();
  return (await getDoc(doc(db, 'chatmiuDateRoomPaidRooms', id))).data();
}

export async function closePaidRoom(id, db) {
  db ??= await database();
  return runBillingTransaction(db, async (transaction, read) => {
    const room = doc(db, 'chatmiuDateRoomPaidRooms', id);
    const current = (await read(room));
    if (current && !current.closed) transaction.update(room, { closed: true });
  });
}
