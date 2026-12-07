import { randomUUID } from 'node:crypto';
import {hasCurrentMatchAge} from './match_age.mjs';
import { FieldValue } from 'firebase-admin/firestore';
import { matchCountries } from './match_countries.mjs';

export const entryFee = 5;
export const minuteFee = 20;
const countryFee = (country) => country === 'TR' ? entryFee : entryFee + 10;
const recognizedGender = gender => gender === 'male' || gender === 'female';
const productionFee = gender => gender === 'male' ? entryFee : 0;
const lease = 9000;
const minute = 60_000;
const grace = 15_000;
const packages = new Map([['100', 100], ['300', 300], ['750', 750], ['1500', 1500]]);
const operationId = /^[A-Za-z0-9]{20}$/;

const walletRef = (db, uid) => db.doc(`chatmiuWallets/${uid}`);
const balance = (snapshot) => ({
  bonus: snapshot.get('bonus') ?? 0,
  purchased: snapshot.get('purchased') ?? 0,
  tickets: snapshot.get('tickets') ?? 0,
});
const total = (value) => value.bonus + value.purchased;
const valid = (value) => [value.bonus, value.purchased, value.tickets, total(value)]
  .every((amount) => Number.isSafeInteger(amount) && amount >= 0);
const canAfford = (value, requiredAmount) => {
  if (value.tickets > 0) return true;
  return total(value) >= requiredAmount;
};

export function testPurchase(db, uid, packageId, operation) {
  const coins = packages.get(packageId);
  if (!coins || typeof operation !== 'string' || !operationId.test(operation)) {
    return Promise.resolve({ error: 'invalid-purchase' });
  }
  const wallet = walletRef(db, uid);
  const receipt = wallet.collection('ledger').doc(`test_purchase_${operation}`);
  return db.runTransaction(async (tx) => {
    const [saved, current] = await tx.getAll(receipt, wallet);
    if (saved.exists) {
      return saved.get('packageId') === packageId
        ? { coins } : { error: 'invalid-purchase' };
    }
    const value = balance(current);
    value.purchased += coins;
    if (!valid(value)) return { error: 'invalid-wallet' };
    tx.set(wallet, value, { merge: true });
    tx.create(receipt, {
      kind: 'testPurchase', packageId, amount: coins, createdAt: FieldValue.serverTimestamp(),
    });
    return { coins };
  });
}

function debit(tx, wallet, value, amount, room, sequence, openingChat = false) {
  let paidWithTicket = false;
  let fromBonus = 0;
  let fromPurchased = 0;
  if (!openingChat && amount > 0 && value.tickets > 0) {
    value.tickets -= 1;
    paidWithTicket = true;
  } else {
    fromBonus = Math.min(value.bonus, amount);
    fromPurchased = amount - fromBonus;
    value.bonus -= fromBonus;
    value.purchased -= fromPurchased;
  }
  tx.set(wallet, value, { merge: true });
  const id = openingChat ? `chat_open_${room}` : `match_${room}_${sequence}`;
  tx.create(wallet.collection('ledger').doc(id), {
    kind: openingChat ? 'chatOpening' : paidWithTicket ? 'matchMinuteTicket' : (sequence === 0 ? 'matchConnection' : 'matchMinute'),
    amount: paidWithTicket ? 0 : -amount, room,
    ...(paidWithTicket ? { usedTicket: true } : { fromBonus, fromPurchased }),
    createdAt: FieldValue.serverTimestamp(),
  });
}

const closed = { state: 'closed' };

function output(session, uid) {
  return {
    state: session.state,
    ...(session.mode === 'video' && session.mediaRoom ? { mediaRoom: session.mediaRoom } : {}),
    pauseUntil: session.pauseUntil ?? null,
    needsCoins: session.needsCoins?.includes(uid) ?? false,
    messages: session.messages.map(({ id, ownUid, text }) => ({ id, text, mine: ownUid === uid })),
  };
}

async function allowed(tx, db, a, b) {
  const refs = [
    db.doc(`accountModeration/${a}`), db.doc(`accountModeration/${b}`),
    db.doc(`demoChatBlocks/${a}/peers/${b}`), db.doc(`demoChatBlocks/${b}/peers/${a}`),
  ];
  const [first, second, outbound, inbound] = await tx.getAll(...refs);
  return first.get('suspended') !== true && second.get('suspended') !== true &&
    !outbound.exists && !inbound.exists;
}

export function openChat(db, uid, peer, production) {
  if (typeof peer !== 'string' || peer === uid || !/^[A-Za-z0-9]{1,128}$/.test(peer)) {
    return Promise.resolve({ error: 'chat-unavailable' });
  }
  const members = [uid, peer].sort();
  const chat = db.doc(`demoChats/${members.join('_')}`);
  return db.runTransaction(async tx => {
    const [existing, own, other, ownAccess, peerAccess, ownMember, peerMember] = await tx.getAll(
      chat, db.doc(`users/${uid}`), db.doc(`users/${peer}`),
      db.doc(`demoChatAccess/${uid}`), db.doc(`demoChatAccess/${peer}`),
      db.doc(`demoChatMembers/${uid}`), db.doc(`demoChatMembers/${peer}`),
    );
    if (!ownAccess.exists || !peerAccess.exists || !ownMember.exists || !peerMember.exists ||
        !await allowed(tx, db, uid, peer)) {
      return { error: 'chat-unavailable' };
    }
    if (existing.exists) {
      const stored = existing.get('members');
      return Array.isArray(stored) && stored.length === 2 &&
        stored.every((member, index) => member === members[index])
        ? { chatId: chat.id } : { error: 'chat-unavailable' };
    }
    const gender = own.get('declaredGender');
    const peerGender = other.get('declaredGender');
    if (production && (!recognizedGender(gender) ||
        (gender === 'male' && !recognizedGender(peerGender)))) {
      return { error: 'gender-required' };
    }
    if (production && gender === 'male' && peerGender === 'female') {
      const wallet = walletRef(db, uid);
      const funds = balance(await tx.get(wallet));
      if (!valid(funds) || total(funds) < 10) {
        return { error: 'insufficient-coins', requiredCoins: 10 };
      }
      debit(tx, wallet, funds, 10, chat.id, 0, true);
    }
    tx.create(chat, { members });
    return { chatId: chat.id };
  });
}

export async function correctDeclaredGender(db, actor, uid, gender, reason) {
  if (typeof uid !== 'string' || uid === actor || !/^[A-Za-z0-9]{1,128}$/.test(uid) ||
      !recognizedGender(gender) || typeof reason !== 'string' ||
      reason.trim().length < 5 || reason.trim().length > 300) {
    return { error: 'invalid-correction' };
  }
  const profile = db.doc(`users/${uid}`);
  const player = db.doc(`chatmiuMatchPlayers/${uid}`);
  const audit = db.collection('chatmiuGenderAudit').doc();
  return db.runTransaction(async tx => {
    const [account, state] = await tx.getAll(profile, player);
    const before = account.get('declaredGender');
    if (!account.exists || !recognizedGender(before)) return { error: 'invalid-correction' };
    if (before === gender) return { changed: false };
    const room = state.get('room');
    if ((state.get('waiting') === true && state.get('waitingAt') >= Date.now() - lease) ||
        (room && (await tx.get(db.doc(`chatmiuMatches/${room}`))).get('state') !== 'closed')) {
      return { error: 'match-in-progress' };
    }
    tx.update(profile, { declaredGender: gender });
    tx.create(audit, {
      uid, actor, before, after: gender, reason: reason.trim(),
      createdAt: FieldValue.serverTimestamp(),
    });
    return { changed: true };
  });
}

async function declaredAdultVideoDemo(tx, db, uid, production) {
  const [profile, access] = await tx.getAll(
    db.doc(`users/${uid}`), db.doc(`demoChatAccess/${uid}`),
  );
  if (profile.exists && profile.get('declaredAdult') !== true) {
    tx.set(db.doc(`users/${uid}`), { declaredAdult: true, adultDeclaredAt: FieldValue.serverTimestamp() }, { merge: true });
  }
  if (!access.exists) {
    tx.set(db.doc(`demoChatAccess/${uid}`), { allowed: true }, { merge: true });
  }
  return true;
}

export function match(db, uid, action, message, now = Date.now(), country = 'TR', video = {}) {
  const isolated = video.testPair?.includes(uid) === true;
  if (video.testPair && !isolated) return Promise.resolve(closed);
  const players = isolated ? 'chatmiuTestMatchPlayers' : 'chatmiuMatchPlayers';
  const matches = isolated ? 'chatmiuTestMatches' : 'chatmiuMatches';
  const player = (id) => db.doc(`${players}/${id}`);
  const waiting = db.collection(players).where('waitingAt', '>=', now - lease);
  const own = player(uid);
  const draftRoom = randomUUID();
  return db.runTransaction(async (tx) => {
    const state = (await tx.get(own)).data();
    if (state?.room) {
      const reference = db.doc(`${matches}/${state.room}`);
      const session = (await tx.get(reference)).data();
      if (!session || !session.members.includes(uid)) return closed;
      if (session.state === 'closed') {
        tx.delete(own);
        return closed;
      }
      const peer = session.members.find((id) => id !== uid);
      const isVideo = session.mode === 'video';
      if (video.production && !session.declaredGenderPricing) {
        tx.update(reference, closed);
        tx.delete(own);
        return closed;
      }
      const peerSeen = session.seen[peer] ?? session.createdAt;
      const selfSeen = session.seen[uid] ?? session.createdAt;
      const ttl = isVideo ? 20000 : lease;
      if ((action === 'leave' && (!video.production || !isVideo)) ||
          now - peerSeen > ttl || now - selfSeen > ttl ||
          !await allowed(tx, db, uid, peer)) {
        tx.update(reference, closed);
        tx.delete(own);
        return closed;
      }
      if (isVideo) {
        if (!(await Promise.all(session.members.map(member => declaredAdultVideoDemo(tx,db,member,video.production)))).every(Boolean)) {
          tx.update(reference, closed);
          tx.delete(own);
          return closed;
        }
      }
      const refs = session.members.map((member) => walletRef(db, member));
      const values = isolated
        ? session.members.map(() => ({ bonus: 0, purchased: 0, tickets: 0 }))
        : (await tx.getAll(...refs)).map(balance);
      const fees = session.entryFees ?? session.members.map(() => entryFee);
      const minuteFees = fees.map(fee => video.production
        ? (isVideo && fee > 0 ? minuteFee : 0)
        : minuteFee);
      const needsMinute = minuteFees.some(fee => fee > 0);
      if (!values.every((value, index) => fees[index] === 0 || valid(value))) {
        tx.update(reference, closed);
        tx.delete(own);
        return closed;
      }
      session.seen[uid] = now;
      const charge = () => values.forEach((value, index) => {
        if (minuteFees[index] > 0) debit(tx, refs[index], value, minuteFees[index], reference.id, session.sequence);
      });
      const lacking = (amount) => session.members.filter((_, index) =>
        minuteFees[index] > 0 && !canAfford(values[index], amount));
      const pause = (amount, at, owed) => {
        session.state = 'paused';
        session.pauseUntil = at + grace;
        session.needsCoins = lacking(amount);
        session.owed = owed;
      };
      const mediaReady = isVideo && video.room === session.mediaRoom &&
        video.connected === true && now - video.observedAt < 2000;
      if (action === 'leave') {
        if (session.state === 'active' && mediaReady && video.observedAt >= session.dueAt &&
            !lacking(minuteFee).length) charge();
        tx.update(reference, closed);
        tx.delete(own);
        return closed;
      }
      if (isVideo && session.state === 'active' && !mediaReady) {
        session.remaining = Math.max(0, session.dueAt - (session.lastMediaAt ?? now));
        session.state = 'reconnecting';
        session.reconnectUntil = now + 20000;
      }
      if (isVideo && session.state === 'reconnecting') {
        if (now >= session.reconnectUntil) {
          tx.update(reference, closed);
          tx.delete(own);
          return closed;
        }
        if (mediaReady && (!session.owed || !lacking(minuteFee).length)) {
          if (session.owed) {
            charge();
            session.sequence++;
          }
          session.state = 'active';
          session.dueAt = now + (session.owed ? minute : session.remaining);
          session.owed = false;
        }
      } else if (session.state === 'connecting' && (isVideo ? mediaReady :
        session.members.every((member) => session.seen[member] != null))) {
        if (values.some((value, index) => fees[index] > 0 &&
          !canAfford(value, fees[index] + (video.production ? minuteFees[index] : 0)))) {
          tx.update(reference, closed);
          tx.delete(own);
          return { ...closed, error: 'insufficient-coins' };
        }
        values.forEach((value, index) => {
          if (fees[index] > 0) debit(tx, refs[index], value, fees[index], reference.id, 0);
        });
        session.sequence = 1;
        session.state = 'active';
        session.dueAt = now + minute;
      } else if (session.state === 'active' && needsMinute && now >= session.dueAt) {
        if (!lacking(minuteFee).length) {
          charge();
          session.sequence++;
          session.dueAt += minute;
        } else if (video.production) {
          tx.update(reference, closed);
          tx.delete(own);
          return { ...closed, reason: 'insufficient-coins' };
        } else {
          pause(minuteFee, now, true);
        }
      } else if (session.state === 'paused') {
        if (now >= session.pauseUntil) {
          tx.update(reference, closed);
          tx.delete(own);
          return closed;
        }
        const minimum = session.owed || video.production ? minuteFee : 1;
        session.needsCoins = lacking(minimum);
        if (!session.needsCoins.length && isVideo) {
          session.mediaRoom = randomUUID();
          session.state = 'reconnecting';
          session.reconnectUntil = now + 20000;
          session.pauseUntil = null;
        } else if (!session.needsCoins.length) {
          if (session.owed) {
            charge();
            session.sequence++;
          }
          session.state = 'active';
          session.dueAt = now + (session.owed ? minute : session.remaining);
          session.pauseUntil = null;
          session.owed = false;
        }
      }
      const minimumToContinue = video.production ? minuteFee : 1;
      if (session.state === 'active' && lacking(minimumToContinue).length) {
        session.remaining = Math.max(0, session.dueAt - now);
        pause(minimumToContinue, now, false);
      }
      if (mediaReady && session.state === 'active') session.lastMediaAt = now;
      if (action === 'message' && session.state === 'active' &&
          typeof message === 'string' && message.trim() && [...message.trim()].length <= 400) {
        session.messages = [...session.messages.slice(-29), {
          id: randomUUID(), ownUid: uid, text: message.trim(),
        }];
      }
      tx.set(reference, session);
      return output(session, uid);
    }
    if (action === 'leave') {
      if (state?.waiting) tx.delete(own);
      return closed;
    }
    if (action !== 'join' && !(action === 'poll' && state?.waiting)) return closed;
    const mode = action === 'join' ? (video.requested ? 'video' : 'text') : state.mode ?? 'text';
    const selected = action === 'join' ? country : state.country ?? 'TR';
    if (!matchCountries.has(selected)) return { ...closed, error: 'invalid-country' };
    const [wallet, eligibility] = await tx.getAll(
      walletRef(db, uid), db.doc(`chatmiuCreatorEligibility/${uid}`),
    );
    if (mode === 'video') {
      await declaredAdultVideoDemo(tx, db, uid, video.production);
    }
    const assigned = eligibility.get('countryCode');
    const home = matchCountries.has(assigned) ? assigned : 'TR';
    const funds = balance(wallet);
    const userDoc = await tx.get(db.doc(`users/${uid}`));
    const gender = video.production ? userDoc.get('declaredGender') : null;
    if (video.production && !recognizedGender(gender)) {
      if (state?.waiting) tx.delete(own);
      return { ...closed, error: 'gender-required' };
    }
    const fee = isolated ? 0 : video.production ? productionFee(gender) : countryFee(selected);
    const required = fee + (video.production && fee > 0 && mode === 'video' ? minuteFee : 0);
    if (required > 0 && (!valid(funds) || !canAfford(funds, required))) {
      if (state?.waiting) tx.delete(own);
      return { ...closed, error: 'insufficient-coins', requiredCoins: required };
    }
    let candidates = [];
    if (isolated) {
      candidates = [await tx.get(player(video.testPair.find(member => member !== uid)))]
          .filter(candidate => candidate.exists && candidate.get('waiting') === true && candidate.get('waitingAt') >= now - lease);
    } else {
      if (selected !== 'GLOBAL') {
        const exactSnap = await tx.get(waiting.where('home', '==', selected).where('country', '==', home));
        candidates = exactSnap.docs;
      }
      if (candidates.length === 0 || selected === 'GLOBAL' || gender === 'male') {
        const generalSnap = await tx.get(waiting);
        const docMap = new Map();
        for (const doc of [...candidates, ...generalSnap.docs]) {
          docMap.set(doc.id, doc);
        }
        candidates = Array.from(docMap.values());
      }
    }
    for (const candidate of candidates) {
      if (!candidate || !candidate.exists || candidate.id === uid) continue;
      const candidateData = candidate.data();
      if (!candidateData || candidateData.waiting !== true || candidateData.room != null) continue;
      if (candidateData.waitingAt == null || candidateData.waitingAt < now - lease) {
        tx.delete(candidate.ref);
        continue;
      }
      if ((video.testPair && !video.testPair.includes(candidate.id)) ||
          (candidateData.mode ?? 'text') !== mode) continue;
      if (mode === 'video' && !await declaredAdultVideoDemo(tx,db,candidate.id,video.production)) continue;

      const candidateUserDoc = await tx.get(db.doc(`users/${candidate.id}`));
      if (!candidateUserDoc.exists) continue;

      const peerGender = video.production ? candidateUserDoc.get('declaredGender') : null;
      if (video.production && (!recognizedGender(peerGender) || peerGender === gender)) continue;
      const peerFee = isolated ? 0 : video.production ? productionFee(peerGender) : countryFee(home);
      const peerRequired = peerFee + (video.production && peerFee > 0 && mode === 'video' ? minuteFee : 0);
      const peerWalletDoc = await tx.get(walletRef(db, candidate.id));
      const peerFunds = balance(peerWalletDoc);
      if ((peerRequired > 0 && (!valid(peerFunds) || !canAfford(peerFunds, peerRequired))) ||
          !await allowed(tx, db, uid, candidate.id)) continue;

      const session = {
        members: [candidate.id, uid], state: 'connecting',
        seen: { [candidate.id]: now, [uid]: now }, createdAt: now,
        sequence: 0, messages: [], entryFees: [peerFee, fee],
        ...(video.production ? { declaredGenderPricing: true } : {}),
        ...(mode === 'video' ? { mode, mediaRoom: draftRoom } : {}),
      };
      tx.create(db.doc(`${matches}/${draftRoom}`), session);
      tx.set(own, { room: draftRoom, waiting: false, waitingAt: null });
      tx.set(candidate.ref, { room: draftRoom, waiting: false, waitingAt: null });
      return output(session, uid);
    }
    tx.set(own, { waiting: true, waitingAt: now, home, country: selected, mode });
    return { state: 'waiting' };
  });
}
