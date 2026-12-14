import { FieldValue } from 'firebase-admin/firestore';

const prices = new Map([
  ['ring', 500], ['kiss', 100], ['crown', 200], ['rose', 50],
  ['chocolate', 10], ['lipstick', 30], ['bouquet', 800], ['purse', 800],
]);

function split(price, policy) {
  const { platform = 55, reserve = 10, host = 35 } = policy ?? {};
  if (![platform, reserve, host].every(value => Number.isSafeInteger(value) && value >= 0) ||
      platform + reserve + host !== 100) return null;
  const platformCoins = Math.floor(price * platform / 100);
  const reserveCoins = Math.floor(price * reserve / 100);
  return { platformCoins, reserveCoins, hostCoins: price - platformCoins - reserveCoins };
}

export async function sendLiveGift(db, uid, room, { giftId, operation, expectedPrice }) {
  const price = prices.get(giftId);
  if (!price || typeof operation !== 'string' || !/^[A-Za-z0-9]{20}$/.test(operation)) {
    return 'invalid-gift';
  }
  if (price !== expectedPrice) return 'price-changed';

  const wallet = db.doc(`chatmiuWallets/${uid}`);
  const receipt = db.doc(`chatmiuWallets/${uid}/ledger/live_gift_${operation}`);
  const event = db.doc(`chatmiuLive/${room}/gifts/${uid}_${operation}`);
  return db.runTransaction(async tx => {
    const previous = await tx.get(receipt);
    if (previous.exists) {
      return previous.get('giftId') === giftId && previous.get('room') === room
        ? null : 'invalid-gift';
    }

    const [session, listing, member, balance, policy, profile, user] = await tx.getAll(
      db.doc(`chatmiuBroadcastSessions/${room}`), db.doc(`chatmiuLive/${room}`),
      db.doc(`chatmiuBroadcastMembers/${room}/users/${uid}`), wallet,
      db.doc('chatmiuConfig/revenue'), db.doc(`chatmiuPublicProfiles/${uid}`),
      db.doc(`users/${uid}`),
    );
    const host = session.get('hostUid');
    const now = Date.now();
    if (!host || host === uid || session.get('ended') !== false || !session.get('startedAt') ||
        listing.get('hostUid') !== host || (listing.get('confirmedAt')?.toMillis() ?? 0) <= now - 30_000 ||
        (member.get('expiresAt')?.toMillis() ?? 0) <= now || member.get('blocked') === true) {
      return 'gift-forbidden';
    }
    const [actorStatus, hostStatus, eligibility, outbound, inbound] = await tx.getAll(
      db.doc(`accountModeration/${uid}`), db.doc(`accountModeration/${host}`),
      db.doc(`chatmiuCreatorEligibility/${host}`),
      db.doc(`demoChatBlocks/${uid}/peers/${host}`),
      db.doc(`demoChatBlocks/${host}/peers/${uid}`),
    );
    if (actorStatus.get('suspended') === true || hostStatus.get('suspended') === true ||
        eligibility.get('adultVerified') !== true || outbound.exists || inbound.exists) {
      return 'gift-forbidden';
    }

    const purchased = balance.get('purchased') ?? 0;
    if (!Number.isSafeInteger(purchased) || purchased < 0) return 'invalid-wallet';
    if (purchased < price) return 'insufficient-coins';
    const shares = split(price, policy.data());
    if (!shares) return 'invalid-revenue-policy';
    const senderName = [user.get('username'), profile.get('name'), user.get('displayName')]
      .find(value => typeof value === 'string' && value.trim())?.trim().slice(0, 80)
      ?? `Kullanıcı ${uid.slice(0, 8)}`;

    tx.set(wallet, { purchased: purchased - price }, { merge: true });
    tx.create(receipt, {
      kind: 'gift', giftId, room, recipientUid: host, amount: -price, fromBonus: 0,
      fromPurchased: price, ...shares, createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(db.doc(`chatmiuEarnings/${host}`), {
      pendingLiveGiftCoins: FieldValue.increment(shares.hostCoins),
      liveGiftCount: FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    tx.create(event, { giftId, senderName, createdAt: FieldValue.serverTimestamp() });
    return null;
  });
}
