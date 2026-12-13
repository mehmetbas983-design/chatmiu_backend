const profileId = /^[a-zA-Z0-9_-]{1,128}$/;

export function profileFollowCounts(db) {
  return async (viewer, { uid }) => {
    if (typeof uid !== 'string' || !profileId.test(uid)) return 400;
    const references = [db.doc(`accountModeration/${viewer}`)];
    if (viewer !== uid) {
      references.push(
        db.doc(`accountModeration/${uid}`),
        db.doc(`demoChatBlocks/${viewer}/peers/${uid}`),
        db.doc(`demoChatBlocks/${uid}/peers/${viewer}`),
      );
    }
    const [viewerStatus, profileStatus, outgoingBlock, incomingBlock] = await db.getAll(...references);
    if (viewerStatus.get('suspended') === true || profileStatus?.get('suspended') === true ||
        outgoingBlock?.exists || incomingBlock?.exists) return 403;
    const accepted = db.collection('chatmiuProfileFollows').where('status', '==', 'accepted');
    const [followers, following] = await Promise.all([
      accepted.where('to', '==', uid).count().get(),
      accepted.where('from', '==', uid).count().get(),
    ]);
    return {
      status: 200,
      followers: followers.data().count,
      following: following.data().count,
    };
  };
}
