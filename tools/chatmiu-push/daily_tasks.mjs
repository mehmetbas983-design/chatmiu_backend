const dayMillis = 86_400_000;
const tasks = {
  follow: { target: 1, amount: 10 },
  post: { target: 1, amount: 10 },
  matches: { target: 5, amount: 15 },
  broadcast: { target: 1, amount: 20 },
};

export function dailyTasks(db, serverTimestamp, matchSeenField, now = Date.now) {
  const claims = uid => db.collection(`chatmiuDailyTaskClaims/${uid}/claims`);
  const rewardedFollows = uid => db.collection(`chatmiuDailyTaskEvidence/${uid}/follows`);

  async function progress(tx, uid, task, start, end) {
    const duringDay = time => typeof time === 'number' && time >= start && time < end;
    if (task === 'post') {
      const posts = await tx.get(db.collection('chatmiuPosts')
        .where('uid', '==', uid).select('createdAt'));
      return {
        count: posts.docs.some(doc => duringDay(doc.get('createdAt')?.toMillis())) ? 1 : 0,
      };
    }
    if (task === 'broadcast') {
      const sessions = await tx.get(db.collection('chatmiuBroadcastSessions')
        .where('hostUid', '==', uid).select('startedAt'));
      return {
        count: sessions.docs.some(doc => duringDay(doc.get('startedAt')?.toMillis())) ? 1 : 0,
      };
    }
    if (task === 'matches') {
      // Each participant's existing heartbeat field is indexed independently.
      const matches = await tx.get(db.collection('chatmiuMatches')
        .where(matchSeenField(uid), '>=', start).select('createdAt', 'members', 'sequence'));
      return {
        count: Math.min(tasks.matches.target, matches.docs.filter(doc =>
          duringDay(doc.get('createdAt')) && Array.isArray(doc.get('members')) &&
          doc.get('members').includes(uid) && doc.get('sequence') >= 1).length),
      };
    }

    const follows = await tx.get(db.collection('chatmiuProfileFollows')
      .where('from', '==', uid).select('status', 'to', 'createdAt'));
    const candidates = follows.docs.filter(doc => doc.get('status') === 'accepted' &&
      duringDay(doc.updateTime?.toMillis() ?? doc.get('createdAt')?.toMillis()) &&
      typeof doc.get('to') === 'string' && /^[a-zA-Z0-9_-]{1,128}$/.test(doc.get('to')) &&
      doc.get('to') !== uid);
    if (!candidates.length) return { count: 0 };
    const evidence = await tx.getAll(...candidates.map(doc => rewardedFollows(uid).doc(doc.get('to'))));
    const fresh = evidence.find(doc => !doc.exists);
    return fresh ? { count: 1, evidence: fresh.ref } : { count: 0 };
  }

  return async (uid, { action, task, expectedDay }) => {
    if (!['status', 'claim'].includes(action) ||
        (action === 'claim' && !Object.hasOwn(tasks, task))) return 400;

    return db.runTransaction(async tx => {
      const serviceTime = now();
      const day = Math.floor(serviceTime / dayMillis);
      const [profile, moderation] = await tx.getAll(
        db.doc(`users/${uid}`), db.doc(`accountModeration/${uid}`),
      );
      const gender = profile.get('declaredGender');
      if (profile.get('declaredAdult') !== true || !['male', 'female'].includes(gender) ||
          moderation.get('suspended') === true) return 403;
      const available = Object.keys(tasks).filter(id => id !== 'broadcast' || gender === 'female');
      const start = day * dayMillis;
      const end = Math.min(start + dayMillis, serviceTime + 1);

      if (action === 'status') {
        const records = await tx.getAll(...available.map(id => claims(uid).doc(`${day}_${id}`)));
        const statuses = await Promise.all(available.map(async (id, index) => {
          const rule = tasks[id];
          const claimed = records[index].exists;
          const count = claimed ? rule.target : (await progress(tx, uid, id, start, end)).count;
          return { id, ...rule, count, claimed };
        }));
        return { status: 200, day, tasks: statuses };
      }

      if (!available.includes(task)) return 403;
      if (expectedDay !== day) return { status: 409, reason: 'day-changed' };
      const claim = claims(uid).doc(`${day}_${task}`);
      const wallet = db.doc(`chatmiuWallets/${uid}`);
      const [marker, balance] = await tx.getAll(claim, wallet);
      if (marker.exists) return { status: 200, amount: marker.get('amount'), alreadyClaimed: true };
      const rule = tasks[task];
      const earned = await progress(tx, uid, task, start, end);
      if (earned.count < rule.target) return { status: 412, reason: 'task-incomplete' };

      const purchased = balance.get('purchased') ?? 0;
      const bonus = balance.get('bonus') ?? 0;
      if (!Number.isSafeInteger(purchased) || purchased < 0 ||
          !Number.isSafeInteger(bonus) || bonus < 0 ||
          !Number.isSafeInteger(purchased + bonus + rule.amount)) return 409;

      tx.set(wallet, { purchased, bonus: bonus + rule.amount }, { merge: true });
      tx.create(claim, { amount: rule.amount, task, day, claimedAt: serverTimestamp() });
      if (earned.evidence) tx.create(earned.evidence, { day, claimedAt: serverTimestamp() });
      tx.create(wallet.collection('ledger').doc(), {
        kind: 'dailyTaskReward',
        task,
        amount: rule.amount,
        createdAt: serverTimestamp(),
      });
      return { status: 200, amount: rule.amount, alreadyClaimed: false };
    }, action === 'status' ? { readOnly: true } : undefined);
  };
}
