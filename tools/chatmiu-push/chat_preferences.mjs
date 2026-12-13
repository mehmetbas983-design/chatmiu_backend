import { FieldValue } from 'firebase-admin/firestore';

const uidPattern = /^[a-zA-Z0-9-]{1,128}$/;
const messagePattern = /^[a-zA-Z0-9]{20}$/;

export function chatMute(db, uid, peer) {
  return db.doc(`chatmiuChatPreferences/${uid}/muted/${peer}`);
}

function validPeer(uid, peer) {
  return typeof peer === 'string' && peer !== uid && uidPattern.test(peer);
}

function threadFor(db, uid, peer) {
  return db.doc(`demoChats/${[uid, peer].sort().join('_')}`);
}

function belongsTo(thread, uid, peer) {
  const members = thread.get('members');
  return Array.isArray(members) && members.length === 2 &&
    members.includes(uid) && members.includes(peer);
}

export function chatPreferences(db) {
  return async (uid, { action, peer, value }) => {
    if (action === 'list') {
      const snapshot = await db.collection(`chatmiuChatPreferences/${uid}/muted`).get();
      return { status: 200, muted: snapshot.docs.map(doc => doc.id) };
    }
    if (action !== 'mute' || !validPeer(uid, peer) || !['true', 'false'].includes(value)) return 400;
    const reference = chatMute(db, uid, peer);
    if (value === 'false') {
      await reference.delete();
      return 204;
    }
    if (!belongsTo(await threadFor(db, uid, peer).get(), uid, peer)) return 404;
    await reference.set({ updatedAt: FieldValue.serverTimestamp() });
    return 204;
  };
}

const reactionChoices = new Set(['❤️', '👍', '😂', '😮', '😢', '🙏']);

export function reactToChatMessage(db) {
  return async (uid, { peer, messageId, reaction }) => {
    if ((!validPeer(uid, peer) && peer !== 'chatmiu_system') ||
        typeof messageId !== 'string' || !/^[a-zA-Z0-9_-]{1,128}$/.test(messageId) ||
        messageId.startsWith('call_') || (reaction !== '' && !reactionChoices.has(reaction))) return 400;
    const thread = threadFor(db, uid, peer);
    const message = thread.collection('messages').doc(messageId);
    return db.runTransaction(async tx => {
      const [chat, saved, moderation, outgoing, incoming] = await tx.getAll(
        thread, message, db.doc(`accountModeration/${uid}`),
        db.doc(`demoChatBlocks/${uid}/peers/${peer}`),
        db.doc(`demoChatBlocks/${peer}/peers/${uid}`),
      );
      if (!belongsTo(chat, uid, peer) || !saved.get('createdAt') ||
          ![uid, peer].includes(saved.get('senderUid')) ||
          ![uid, peer].includes(saved.get('recipientUid')) ||
          saved.get('senderUid') === saved.get('recipientUid') ||
          saved.get('callEvent') != null) return 404;
      if (moderation.get('suspended') === true || outgoing.exists || incoming.exists) return 403;
      const stored = saved.get('reactions');
      const reactions = Object.fromEntries([uid, peer]
        .filter(member => reactionChoices.has(stored?.[member]))
        .map(member => [member, stored[member]]));
      if (reaction === '') delete reactions[uid];
      else reactions[uid] = reaction;
      tx.update(message, { reactions });
      return 204;
    });
  };
}

function isPlainText(text) {
  return typeof text === 'string' && text.trim().length > 0 && [...text].length <= 2000 &&
    !text.startsWith('🖼️ Görsel|') && !text.startsWith('🎤') &&
    !text.startsWith('🎁 [Hediye]');
}

export function editChatMessage(db) {
  return async (uid, { peer, messageId, text, original }) => {
    if (!validPeer(uid, peer) || typeof messageId !== 'string' ||
        !messagePattern.test(messageId) || !isPlainText(text) || !isPlainText(original)) return 400;
    const thread = threadFor(db, uid, peer);
    const message = thread.collection('messages').doc(messageId);
    return db.runTransaction(async tx => {
      const [chat, saved, moderation, outgoing, incoming] = await tx.getAll(
        thread, message, db.doc(`accountModeration/${uid}`),
        db.doc(`demoChatBlocks/${uid}/peers/${peer}`),
        db.doc(`demoChatBlocks/${peer}/peers/${uid}`),
      );
      if (!belongsTo(chat, uid, peer) || saved.get('senderUid') !== uid ||
          saved.get('recipientUid') !== peer || !saved.get('createdAt')) return 404;
      if (moderation.get('suspended') === true || outgoing.exists || incoming.exists) return 403;
      if (!isPlainText(saved.get('text')) || saved.get('imageBytes') != null || saved.get('callEvent') != null) return 400;
      if (saved.get('text') === text) return 204;
      if (saved.get('text') !== original) return 409;
      tx.update(message, { text, editedAt: FieldValue.serverTimestamp() });
      return 204;
    });
  };
}
