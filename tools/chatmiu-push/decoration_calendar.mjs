const dayMillis = 86_400_000;
const auroraFrame = 'auroraFrame';

function totalClaims(snapshot) {
  const total = snapshot.get('totalDailyClaims');
  const legacy = snapshot.get('dailyCount');
  if (Number.isSafeInteger(total) && total >= 0) return total;
  return Number.isSafeInteger(legacy) && legacy >= 0 ? Math.min(legacy, 7) : 0;
}

export function decorationCalendar(db, serverTimestamp, now = Date.now) {
  return async (uid, { action, profileUid }) => {
    if (action === 'frame') {
      if (typeof profileUid !== 'string' ||
          !/^[a-zA-Z0-9_-]{1,128}$/.test(profileUid)) return 400;
      const [selection, viewerStatus, profileStatus, outgoing, incoming] = await db.getAll(
        db.doc(`chatmiuDecorations/${profileUid}/display/profile`),
        db.doc(`accountModeration/${uid}`),
        db.doc(`accountModeration/${profileUid}`),
        db.doc(`demoChatBlocks/${uid}/peers/${profileUid}`),
        db.doc(`demoChatBlocks/${profileUid}/peers/${uid}`),
      );
      if (viewerStatus.get('suspended') === true || profileStatus.get('suspended') === true ||
          outgoing.exists || incoming.exists) return 403;
      return { status: 200, auroraFrame: selection.get('gift') === auroraFrame };
    }

    if (!['claim', 'equipAurora'].includes(action)) return 400;
    const root = db.doc(`chatmiuDecorations/${uid}`);
    return db.runTransaction(async tx => {
      const [calendar, profile, moderation] = await tx.getAll(
        root, db.doc(`users/${uid}`), db.doc(`accountModeration/${uid}`),
      );
      if (profile.get('declaredAdult') !== true || moderation.get('suspended') === true) return 403;
      const total = totalClaims(calendar);
      if (action === 'equipAurora') {
        if (total < 8) return 403;
        tx.set(root.collection('display').doc('profile'), { gift: auroraFrame });
        return 204;
      }

      const today = Math.floor(now() / dayMillis);
      const previous = calendar.get('claimedAt')?.toMillis();
      if (typeof previous === 'number' && Math.floor(previous / dayMillis) >= today) return 409;
      const next = total + 1;
      tx.set(root, {
        // The existing rules use this value to authorize the original seven decorations.
        dailyCount: Math.min(next, 7),
        totalDailyClaims: next,
        claimedAt: serverTimestamp(),
      }, { merge: true });
      return 204;
    });
  };
}
