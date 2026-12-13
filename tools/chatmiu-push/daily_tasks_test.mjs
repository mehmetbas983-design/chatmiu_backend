import assert from 'node:assert/strict';
import test from 'node:test';
import { dailyTasks } from './daily_tasks.mjs';

const dayMillis = 86_400_000;

function fixture(gender = 'female') {
  const uid = 'member';
  let now = Date.UTC(2026, 11, 13, 12);
  let sequence = 0;
  let pending = Promise.resolve();
  const timestamp = (value = now) => ({ toMillis: () => value });
  const data = new Map([
    ['users/member', { declaredGender: gender, declaredAdult: true }],
    ['chatmiuWallets/member', { purchased: 3, bonus: 7, tickets: 2 }],
  ]);
  const doc = path => ({ path, collection: id => collection(`${path}/${id}`) });
  const snapshot = ref => ({
    ref,
    exists: data.has(ref.path),
    updateTime: data.get(ref.path)?.updateTime,
    get: field => data.get(ref.path)?.[field],
  });
  const collection = path => ({
    doc: (id = `generated-${++sequence}`) => doc(`${path}/${id}`),
    where: (field, op, value) => ({
      select: () => ({
        docs: [...data.entries()].filter(([key, row]) => {
          if (key.slice(0, key.lastIndexOf('/')) !== path) return false;
          const actual = field.split('.').reduce((current, piece) => current?.[piece], row);
          return op === '==' ? actual === value : actual >= value;
        }).map(([key]) => snapshot(doc(key))),
      }),
    }),
  });
  const db = {
    doc,
    collection,
    runTransaction(action) {
      const result = pending.then(() => action({
        get: async query => query,
        getAll: async (...refs) => refs.map(snapshot),
        set: (ref, value) => data.set(ref.path, { ...data.get(ref.path), ...value }),
        create: (ref, value) => {
          assert.equal(data.has(ref.path), false);
          data.set(ref.path, value);
        },
      }));
      pending = result.catch(() => {});
      return result;
    },
  };
  const handler = dailyTasks(db, timestamp, id => `seen.${id}`, () => now);
  return {
    data, timestamp,
    today: () => Math.floor(now / dayMillis),
    nextDay: () => { now += dayMillis; },
    status: () => handler(uid, { action: 'status' }),
    claim: (task, expectedDay = Math.floor(now / dayMillis)) =>
      handler(uid, { action: 'claim', task, expectedDay }),
  };
}

test('only current evidence qualifies and each claim credits the exact amount once', async () => {
  const f = fixture();
  f.data.set('chatmiuProfileFollows/pending', {
    from: 'member', to: 'other', status: 'pending', createdAt: f.timestamp(),
  });
  f.data.set('chatmiuBroadcastSessions/pending', { hostUid: 'member', createdAt: f.timestamp() });
  for (const task of ['follow', 'post', 'matches', 'broadcast']) {
    assert.equal((await f.claim(task)).status, 412);
  }

  f.data.set('chatmiuProfileFollows/accepted', {
    from: 'member', to: 'person', status: 'accepted', updateTime: f.timestamp(),
  });
  f.data.set('chatmiuPosts/published', { uid: 'member', createdAt: f.timestamp() });
  f.data.set('chatmiuBroadcastSessions/published', { hostUid: 'member', startedAt: f.timestamp() });
  for (let i = 0; i < 6; i++) {
    const time = f.timestamp().toMillis();
    f.data.set(`chatmiuMatches/${i}`, {
      members: ['peer', 'member'], createdAt: time, seen: { member: time },
      sequence: i === 0 ? 0 : 1,
    });
  }
  const expected = { follow: 10, post: 10, matches: 15, broadcast: 20 };
  for (const [task, amount] of Object.entries(expected)) {
    const replies = await Promise.all([f.claim(task), f.claim(task)]);
    assert.deepEqual(replies.map(({amount, alreadyClaimed}) => [amount, alreadyClaimed]),
      [[amount, false], [amount, true]]);
  }
  assert.deepEqual(f.data.get('chatmiuWallets/member'), { purchased: 3, bonus: 62, tickets: 2 });
  assert.equal([...f.data.keys()].filter(path => path.startsWith('chatmiuWallets/member/ledger/')).length, 4);
  assert.equal((await f.status()).tasks.every(task => task.claimed), true);

  const previousDay = f.today();
  f.nextDay();
  assert.equal((await f.claim('post', previousDay)).status, 409);
  assert.equal((await f.claim('post')).status, 412);
  f.data.get('chatmiuProfileFollows/accepted').updateTime = f.timestamp();
  assert.equal((await f.claim('follow')).status, 412);
  f.data.set('chatmiuPosts/next', { uid: 'member', createdAt: f.timestamp() });
  assert.equal((await f.claim('post')).amount, 10);
  assert.equal(f.data.get('chatmiuWallets/member').bonus, 72);
});

test('male accounts cannot see or claim the broadcast task', async () => {
  const f = fixture('male');
  f.data.set('chatmiuBroadcastSessions/published', { hostUid: 'member', startedAt: f.timestamp() });
  assert.deepEqual((await f.status()).tasks.map(task => task.id), ['follow', 'post', 'matches']);
  assert.equal(await f.claim('broadcast'), 403);
  assert.equal(f.data.get('chatmiuWallets/member').bonus, 7);
});
