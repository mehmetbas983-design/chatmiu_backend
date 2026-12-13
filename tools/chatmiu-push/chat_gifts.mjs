const giftCatalog = new Map([
  ['rose', ['🌹', 'Gül', 1]], ['heart', ['❤️', 'Kalp', 2]],
  ['coffee', ['☕', 'Kahve', 3]], ['cake', ['🧁', 'Kek', 5]],
  ['chocolate', ['🍫', 'Çikolata', 8]], ['bear', ['🧸', 'Oyuncak Ayı', 10]],
  ['rainbow', ['🌈', 'Gökkuşağı', 15]], ['surprise', ['🎁', 'Sürpriz Kutu', 25]],
  ['diamond', ['💎', 'Elmas', 35]], ['crown', ['👑', 'Taç', 50]],
]);

function walletBalance(wallet) {
  const purchased = wallet.get('purchased') ?? 0;
  const bonus = wallet.get('bonus') ?? 0;
  return [purchased, bonus, purchased + bonus].every(
    amount => Number.isSafeInteger(amount) && amount >= 0,
  ) ? { purchased, bonus } : null;
}

export function sendChatGift(db, serverTimestamp, uid, { peer, giftId, messageId, replyTo }) {
  const gift = giftCatalog.get(giftId);
  const validMessageId = value => typeof value === 'string' && /^[a-zA-Z0-9]{20}$/.test(value);
  if (!gift || typeof peer !== 'string' || !/^[a-zA-Z0-9-]{1,128}$/.test(peer) ||
      peer === uid || !validMessageId(messageId) ||
      (replyTo !== undefined && (!validMessageId(replyTo) || replyTo === messageId))) return 400;

  const members = [uid, peer].sort();
  const chat = db.doc(`demoChats/${members.join('_')}`);
  const message = chat.collection('messages').doc(messageId);
  const sender = db.doc(`chatmiuWallets/${uid}`);
  const recipient = db.doc(`chatmiuWallets/${peer}`);
  const receipt = sender.collection('ledger').doc(`chat_gift_${messageId}`);
  const operation = db.collection('chatmiuChatGiftOperations').doc(`${uid}_${messageId}`);
  const [emoji, name, price] = gift;

  return db.runTransaction(async tx => {
    const [thread, existing, sent, ownWallet, peerWallet, ownState, peerState, outgoing, incoming] =
      await tx.getAll(chat, message, operation, sender, recipient,
        db.doc(`accountModeration/${uid}`), db.doc(`accountModeration/${peer}`),
        db.doc(`demoChatBlocks/${uid}/peers/${peer}`), db.doc(`demoChatBlocks/${peer}/peers/${uid}`));
    const stored = thread.get('members');
    if (!Array.isArray(stored) || stored.length !== 2 ||
        !members.every((member, index) => stored[index] === member) ||
        ownState.get('suspended') === true || peerState.get('suspended') === true ||
        outgoing.exists || incoming.exists) return 403;
    if (sent.exists) {
      return sent.get('giftId') === giftId &&
        sent.get('peerUid') === peer ? 204 : 422;
    }
    if (existing.exists) return 422;
    if (replyTo && !(await tx.get(chat.collection('messages').doc(replyTo))).exists) return 422;

    const own = walletBalance(ownWallet);
    const other = walletBalance(peerWallet);
    if (!own || !other || !Number.isSafeInteger(other.bonus + price + other.purchased)) return 422;
    if (own.purchased + own.bonus < price) return 409;

    const fromPurchased = Math.min(own.purchased, price);
    tx.set(sender, {
      purchased: own.purchased - fromPurchased,
      bonus: own.bonus - (price - fromPurchased),
    }, { merge: true });
    tx.set(recipient, { bonus: other.bonus + price }, { merge: true });
    tx.create(operation, { giftId, peerUid: peer, createdAt: serverTimestamp() });
    tx.create(receipt, { kind: 'chatGiftSent', peerUid: peer, giftId, amount: -price, createdAt: serverTimestamp() });
    tx.create(recipient.collection('ledger').doc(`chat_gift_${messageId}`), {
      kind: 'chatGiftReceived', peerUid: uid, giftId, amount: price, createdAt: serverTimestamp(),
    });
    tx.create(message, {
      senderUid: uid,
      recipientUid: peer,
      text: `🎁 [Hediye] ${name} gönderdi! ${emoji} (${price} Coin)`,
      createdAt: serverTimestamp(),
      ...(replyTo ? { replyTo } : {}),
    });
    return 204;
  });
}
