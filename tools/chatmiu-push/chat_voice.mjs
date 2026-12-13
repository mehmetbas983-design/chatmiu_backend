import { FieldValue } from 'firebase-admin/firestore';

const uidPattern = /^[a-zA-Z0-9-]{1,128}$/;
const messagePattern = /^[a-zA-Z0-9]{20}$/;
const maxAudioBytes = 716_800;

export function sendChatVoice(db) {
  return async (uid, { peer, messageId, audio, duration, replyTo }) => {
    if (typeof peer !== 'string' || !uidPattern.test(peer) || peer === uid ||
        typeof messageId !== 'string' || !messagePattern.test(messageId) ||
        typeof duration !== 'string' || !/^[1-9][0-9]{0,2}$/.test(duration) ||
        Number(duration) > 60 || typeof audio !== 'string' ||
        audio.length > Math.ceil(maxAudioBytes / 3) * 4 ||
        !/^[A-Za-z0-9+/]+={0,2}$/.test(audio) ||
        (replyTo !== undefined && (typeof replyTo !== 'string' || !messagePattern.test(replyTo)))) return 400;
    const bytes = Buffer.from(audio, 'base64');
    if (bytes.length < 16 || bytes.length > maxAudioBytes || bytes.toString('base64') !== audio ||
        bytes.toString('ascii', 4, 8) !== 'ftyp') return 400;
    const members = [uid, peer].sort();
    const thread = db.doc(`demoChats/${members.join('_')}`);
    const messages = thread.collection('messages');
    const ref = messages.doc(messageId);
    const seconds = Number(duration);
    const clock = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
    const text = `🎤 Sesli Mesaj (${clock})`;

    return db.runTransaction(async tx => {
      const [chat, existing, senderModeration, recipientModeration, recipient,
        outgoingBlock, incomingBlock] = await tx.getAll(
        thread, ref, db.doc(`accountModeration/${uid}`), db.doc(`accountModeration/${peer}`),
        db.doc(`users/${peer}`), db.doc(`demoChatBlocks/${uid}/peers/${peer}`),
        db.doc(`demoChatBlocks/${peer}/peers/${uid}`),
      );
      const stored = chat.get('members');
      if (!Array.isArray(stored) || stored.length !== 2 ||
          !stored.every((member, index) => member === members[index]) || !recipient.exists) return 404;
      if (senderModeration.get('suspended') === true || recipientModeration.get('suspended') === true ||
          outgoingBlock.exists || incomingBlock.exists) return 403;
      if (existing.exists) {
        const previous = existing.get('audioBytes');
        return existing.get('senderUid') === uid && existing.get('recipientUid') === peer &&
          existing.get('text') === text && existing.get('replyTo') === replyTo &&
          Buffer.isBuffer(previous) && previous.equals(bytes) ? 204 : 409;
      }
      if (replyTo && !(await tx.get(messages.doc(replyTo))).exists) return 404;
      tx.create(ref, {
        senderUid: uid,
        recipientUid: peer,
        text,
        audioBytes: bytes,
        createdAt: FieldValue.serverTimestamp(),
        ...(replyTo ? { replyTo } : {}),
      });
      return 204;
    });
  };
}
