import assert from 'node:assert/strict';
import test from 'node:test';
import { match } from './match.mjs';
import { matchHttpHandler } from './match_http.mjs';
import { matchDeployment } from './deployment.mjs';

const pair = ['maleUser', 'femaleUser'];

test('production video debits 5 at pairing and 20 at the first minute, then expires after ten seconds', async () => {
  const start = 100_000;
  const documents = new Map([
    ['chatmiuMatchPlayers/femaleUser', {waiting:true, waitingAt:start, mode:'video'}],
    ['chatmiuWallets/maleUser', {bonus:25, purchased:0, tickets:1}],
    ['users/maleUser', {declaredAdult:true, declaredGender:'male'}],
    ['users/femaleUser', {declaredAdult:true, declaredGender:'female'}],
    ...pair.map(uid => [`demoChatAccess/${uid}`, {allowed:true}]),
  ]);
  const ref = path => ({
    path,
    collection: name => ({doc: id => ref(`${path}/${name}/${id}`)}),
  });
  const snapshot = reference => ({
    ref: reference,
    id: reference.path.split('/').at(-1),
    exists: documents.has(reference.path),
    data: () => structuredClone(documents.get(reference.path)),
    get: field => documents.get(reference.path)?.[field],
  });
  const tx = {
    get: async reference => reference.list
      ? {docs: [...documents.keys()].filter(path => path.startsWith(reference.list + '/'))
        .map(path => snapshot(ref(path)))}
      : snapshot(reference),
    getAll: (...refs) => Promise.all(refs.map(item => tx.get(item))),
    create: (reference, value) => {
      assert.equal(documents.has(reference.path), false);
      documents.set(reference.path, value);
    },
    set: (reference, value) => documents.set(reference.path, value),
    update: (reference, value) =>
      documents.set(reference.path, {...documents.get(reference.path), ...value}),
    delete: reference => documents.delete(reference.path),
  };
  const db = {
    doc: ref,
    collection: list => ({list, where: () => ({list})}),
    runTransaction: callback => callback(tx),
  };
  const call = (uid, action, now) =>
    match(db, uid, action, null, now, 'TR', {production:true, requested:true});
  const wallet = () => documents.get('chatmiuWallets/maleUser');
  assert.equal((await call(pair[0], 'join', start)).state, 'active');
  assert.equal(wallet().bonus, 20);
  assert.equal(wallet().tickets, 1);
  for (const offset of [15000, 30000, 45000, 59999]) {
    for (const uid of pair) assert.equal((await call(uid, 'poll', start + offset)).state, 'active');
  }
  assert.equal(wallet().bonus, 20);
  const pause = await call(pair[0], 'poll', start + 60000);
  assert.equal(wallet().bonus, 0);
  assert.equal(pause.state, 'paused');
  assert.equal(pause.needsCoins, true);
  assert.equal(pause.pauseUntil, start + 70000);
  assert.equal((await call(pair[1], 'poll', start + 60000)).needsCoins, false);
  assert.equal((await call(pair[0], 'poll', start + 69999)).state, 'paused');
  assert.equal((await call(pair[0], 'poll', start + 70000)).state, 'closed');
  const debits = [...documents.entries()].filter(([path]) => path.includes('/ledger/'));
  assert.deepEqual(debits.map(([, entry]) => entry.amount), [-5, -20]);
});

test('isolated pilot requires two distinct UIDs and explicit managed opt-in', () => {
  const env = {
    CHATMIU_ENV:'cloud', CHATMIU_FIREBASE_PROJECT_ID:'chatmiu',
    CHATMIU_CLOUD_MATCH:'pilot', CHATMIU_MATCH_TEST_PAIR:pair.join(','),
    CHATMIU_LIVEKIT_API_URL:'https://rtc.example.invalid',
    CHATMIU_LIVEKIT_URL:'wss://rtc.example.invalid',
    CHATMIU_VIDEO_KEY:'fixture', CHATMIU_VIDEO_SECRET:'fixture',
  };
  assert.deepEqual(matchDeployment(env).testPair, pair);
  assert.throws(() => matchDeployment({...env,CHATMIU_MATCH_TEST_PAIR:'a,a'}));
  const managed = {...env, CHATMIU_HTTP_BIND:'managed', PORT:'10000'};
  assert.throws(() => matchDeployment(managed));
  assert.throws(() => matchDeployment({...managed, CHATMIU_MATCH_TEST_PAIR:undefined}));
  const managedTest = {...managed, CHATMIU_MANAGED_MATCH_TEST:'true'};
  assert.deepEqual(matchDeployment(managedTest).testPair, pair);
  assert.throws(() => matchDeployment({...managedTest, CHATMIU_MATCH_TEST_PAIR:undefined}));
  assert.throws(() => matchDeployment({...managedTest, CHATMIU_MATCH_TEST_PAIR:'a,a'}));
  assert.throws(() => matchDeployment({...managedTest, CHATMIU_CLOUD_MATCH:'off'}));
});

test('isolated HTTP denies outsiders before Firestore reads', async () => {
  const handler = matchHttpHandler({
    deployment:{cloud:true,pilot:true,testPair:pair},
    auth:{verifyIdToken:async () => ({uid:'outsider',email_verified:true})},
    db:{getAll:async () => assert.fail('Unexpected Firestore access')},
  });
  let status;
  await handler({url:'/match',method:'POST',headers:{authorization:'Bearer fixture'}}, {
    writeHead: code => { status = code; }, end() {},
  });
  assert.equal(status,403);
});

test('isolated connected match reads age/access and writes only isolated session state', async () => {
  const now = 1000;
  const id = 'room-id';
  const ref = `chatmiuTestMatches/${id}`;
  const documents = new Map([
    [`chatmiuTestMatchPlayers/${pair[0]}`, {room:id}],
    [ref, {members:pair, mode:'video',mediaRoom:id,state:'connecting', createdAt:now,
      declaredGenderPricing:true,entryFees:[0,0],seen:{[pair[1]]:now},sequence:0,messages:[]}],
    ...pair.flatMap(uid => [
      [`users/${uid}`,{declaredAdult:true}], [`demoChatAccess/${uid}`,{}],
      [`chatmiuCreatorEligibility/${uid}`,{adultVerified:true, adultVerificationExpiresAt:{toMillis: () => Date.now() + 3600000}}],
    ]),
  ]);
  const writes = [];
  const tx = {
    get: async path => ({
      exists:documents.has(path),
      data:() => documents.get(path),
      get:field => documents.get(path)?.[field],
    }),
    getAll:async (...paths) => Promise.all(paths.map(path => tx.get(path))),
    set:(path,value) => { writes.push(path); documents.set(path,value); },
  };
  const db = {
    doc:path => path,
    collection:() => ({
      doc:() => ({ collection:() => assert.fail('Charged wallet') }),
      where:() => ({}),
    }),
    runTransaction: callback => callback(tx),
  };
  const result = await match(db,pair[0],'poll',null,now,'TR',{
    production:true,testPair:pair,room:id,observedAt:now,connected:true,
  });
  assert.equal(result.state,'active');
  assert.deepEqual(writes,[ref]);
});
