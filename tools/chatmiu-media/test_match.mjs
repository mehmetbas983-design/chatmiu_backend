import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { fileURLToPath } from 'node:url';
import { deleteApp, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { correctDeclaredGender, match, openChat, testPurchase } from './match.mjs';
import { matchHttpHandler } from './match_http.mjs';
import { videoService } from './match_video.mjs';

async function verifyPaymentHttp(token) {
  const server = spawn(process.execPath, [
    fileURLToPath(new URL('./match_server.mjs', import.meta.url)), '--isolated-test',
  ], { stdio: ['ignore', 'pipe', 'inherit'] });
  try {
    const [line] = await once(server.stdout, 'data', { signal: AbortSignal.timeout(10_000) });
    const port = /: (\d+)/.exec(line.toString())?.[1];
    assert.ok(port);
    const pay = (authorization) => fetch(`http://127.0.0.1:${port}/test-purchase`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(authorization ? { Authorization: `Bearer ${authorization}` } : {}),
      },
      body: JSON.stringify({ packageId: '100', operation: 'h'.repeat(20) }),
      signal: AbortSignal.timeout(10000),
    });
    assert.equal((await pay()).status, 401);
    const response = await pay(token);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { coins: 100 });
  } finally {
    if (server.exitCode == null && server.signalCode == null) {
      const exited = once(server, 'exit');
      server.kill();
      await exited;
    }
  }
}

export async function verifyMatch(first, second, firstToken) {
  process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:18081';
  const app = initializeApp({ projectId: 'demo-sohbet-admin-test' }, 'match-test');
  try {
    const db = getFirestore(app);
    const wallet = (uid) => db.doc(`chatmiuWallets/${uid}`);
    const total = async (uid) => {
      const data = (await wallet(uid).get()).data();
      return data.bonus + data.purchased;
    };
    await wallet(first).set({ bonus: 25, purchased: 0 });
    await wallet(second).set({ bonus: 65, purchased: 0 });
    let now = Date.now();
    const action = (uid, kind, text) => match(db, uid, kind, text, now);
    assert.equal((await action(first, 'join')).state, 'waiting');
    assert.equal(await total(first), 25);
    assert.equal((await action(second, 'join')).state, 'connecting');
    assert.equal((await action(first, 'poll')).state, 'connecting');
    assert.equal(await total(first), 25);
    assert.equal((await action(second, 'poll')).state, 'active');
    assert.equal(await total(first), 20);
    assert.equal(await total(second), 60);
    assert.equal((await action(first, 'message', 'Test')).messages[0].mine, true);
    assert.equal((await action(second, 'poll')).messages[0].mine, false);
    for (let elapsed = 4000; elapsed <= 60000; elapsed += 4000) {
      now += 4000;
      await action(first, 'poll');
      await action(second, 'poll');
      if (elapsed < 60000) assert.equal(await total(first), 20);
    }
    const pause = await action(first, 'message', 'Duraklamada gönderilemez');
    assert.equal(pause.state, 'paused');
    assert.equal(pause.pauseUntil - now, 15_000);
    assert.equal(pause.messages.length, 1);
    assert.equal(await total(first), 0);
    assert.equal(await total(second), 40);

    const operation = 'x'.repeat(20);
    const two = await Promise.all([
      testPurchase(db, first, '100', operation),
      testPurchase(db, first, '100', operation),
    ]);
    assert.deepEqual(two, [{ coins: 100 }, { coins: 100 }]);
    assert.equal(await total(first), 100);
    assert.deepEqual(await testPurchase(db, first, '300', operation), { error: 'invalid-purchase' });
    now += 1000;
    assert.equal((await action(first, 'poll')).state, 'active');
    assert.equal(await total(first), 100);
    assert.equal((await action(first, 'leave')).state, 'closed');
    assert.equal((await action(second, 'poll')).state, 'closed');

    await wallet(first).set({ bonus: 5, purchased: 0 });
    await action(first, 'join');
    await action(second, 'join');
    await action(first, 'poll');
    assert.equal((await action(second, 'poll')).state, 'paused');
    for (let elapsed = 3000; elapsed <= 15000; elapsed += 3000) {
      now += 3000;
      await action(first, 'poll');
      const peer = await action(second, 'poll');
      assert.equal(peer.state, elapsed === 15000 ? 'closed' : 'paused');
    }
    assert.equal(await total(first), 0);
    assert.equal(await total(second), 35);
    await verifyPaymentHttp(firstToken);
    assert.equal(await total(first), 100);

    await db.doc(`chatmiuCreatorEligibility/${second}`).set({ countryCode: 'DE' }, { merge: true });
    assert.equal((await match(db, first, 'join', null, now, 'ZZ')).error, 'invalid-country');
    assert.equal((await match(db, first, 'join', null, now, 'DE')).state, 'waiting');
    assert.equal((await action(second, 'join')).state, 'connecting');
    assert.equal(await total(first), 100);
    assert.equal(await total(second), 35);
    assert.equal((await action(first, 'poll')).state, 'connecting');
    assert.equal((await action(second, 'poll')).state, 'active');
    assert.equal(await total(first), 85);
    assert.equal(await total(second), 30);
    await action(first, 'leave');
    await action(second, 'poll');

    const video = {enabled:true,requested:true};
    const requestVideo = (uid, kind, extra = {}) =>
      match(db, uid, kind, null, now, uid === first ? 'DE' : 'TR', {...video,...extra});
    // A self-declaration and demo access still cannot authorize cloud video.
    assert.equal((await requestVideo(first, 'join', {production:true})).error, 'video-not-authorized');
    for (const uid of [first,second]) {
      await db.doc(`users/${uid}`).set({declaredAdult:true,adultDeclaredAt:new Date()}, {merge:true});
      await db.doc(`demoChatAccess/${uid}`).set({});
    }
    assert.equal((await requestVideo(first, 'join')).state, 'waiting');
    const pending = await requestVideo(second, 'join');
    assert.equal(pending.state, 'connecting');
    await requestVideo(first, 'poll');
    assert.equal((await requestVideo(second, 'poll')).state, 'connecting');
    assert.equal(await total(first), 85);
    assert.equal(await total(second), 30);
    const evidence = {room:pending.mediaRoom, connected:true, observedAt:now};
    assert.equal((await requestVideo(first, 'poll', {...evidence,room:'wrong'})).state, 'connecting');
    assert.equal((await requestVideo(first, 'poll', evidence)).state, 'active');
    assert.equal(await total(first), 70);
    assert.equal(await total(second), 25);
    now += 2000;
    assert.equal((await requestVideo(first, 'poll')).state, 'reconnecting');
    assert.equal((await requestVideo(first, 'poll', {...evidence,observedAt:now})).state, 'active');
    assert.equal(await total(first), 70);
    let tick;
    for (let elapsed = 4000; elapsed <= 120000; elapsed += 4000) {
      now += 4000;
      const sample = {...evidence,observedAt:now};
      await requestVideo(first, 'poll', sample);
      tick = await requestVideo(second, 'poll', sample);
      if (elapsed === 56000) assert.equal(await total(first), 70);
      if (elapsed === 60000) assert.equal(await total(first), 50);
    }
    assert.equal(tick.state, 'paused');
    assert.equal(tick.pauseUntil - now, 15000);
    assert.equal(await total(second), 5);
    await testPurchase(db,second,'100','v'.repeat(20));
    const resumed = await requestVideo(second, 'poll');
    assert.equal(resumed.state, 'reconnecting');
    assert.notEqual(resumed.mediaRoom,pending.mediaRoom);
    assert.equal((await requestVideo(first, 'poll', {...evidence,observedAt:now})).state, 'reconnecting');
    assert.equal(await total(first), 50);
    const fresh = {...evidence,room:resumed.mediaRoom,observedAt:now};
    assert.equal((await requestVideo(first, 'poll', fresh)).state, 'active');
    assert.equal(await total(first), 30);
    assert.equal(await total(second), 85);

    const edges = [
      db.doc(`chatmiuProfileFollows/${first}:${second}`),
      db.doc(`chatmiuProfileFollows/${second}:${first}`),
    ];
    await Promise.all([
      edges[0].set({status: 'accepted'}),
      edges[1].set({status: 'pending'}),
      db.doc(`demoChatMembers/${first}`).set({label: 'Sentetik demo'}),
      db.doc(`demoChatMembers/${second}`).set({label: 'Sentetik demo'}),
    ]);
    const videoBlock = videoService(db, 'local-test-key', 'local-test-secret', {sweepRooms: false});
    assert.equal(await videoBlock.block(first), true);
    assert.ok((await db.doc(`demoChatBlocks/${first}/peers/${second}`).get()).exists);
    assert.ok((await db.getAll(...edges)).every(edge => !edge.exists));
    assert.equal((await requestVideo(first, 'poll', {...evidence,observedAt:now})).state, 'closed');
    await db.doc(`demoChatBlocks/${first}/peers/${second}`).delete();
    await requestVideo(second, 'poll');

    await db.doc(`users/${first}`).set({declaredGender:'male', phoneVerified: true}, {merge:true});
    await db.doc(`users/${second}`).set({declaredGender:'male', phoneVerified: true}, {merge:true});
    for (const uid of [first, second]) {
      await db.doc(`chatmiuCreatorEligibility/${uid}`).set({adultVerified:true, adultVerificationExpiresAt:new Date(Date.now() + 3600000)}, {merge:true});
    }
    await wallet(first).set({bonus:45,purchased:0});
    await wallet(second).set({bonus:45,purchased:0});
    const cloud = (uid, kind, extra = {}) => requestVideo(uid, kind, {...extra,production:true});
    assert.equal((await cloud(first, 'join')).state, 'waiting');
    assert.equal((await cloud(second, 'join')).state, 'waiting');
    await cloud(first, 'leave');
    await cloud(second, 'leave');
    await db.doc(`users/${first}`).set({declaredGender:'female'}, {merge:true});
    await db.doc(`users/${second}`).set({declaredGender:'female'}, {merge:true});
    assert.equal((await cloud(first, 'join')).state, 'waiting');
    assert.equal((await cloud(second, 'join')).state, 'waiting');
    await cloud(first, 'leave');
    await cloud(second, 'leave');
    await db.doc(`users/${first}`).set({declaredGender:'male'}, {merge:true});
    await wallet(second).set({bonus:0,purchased:0});
    await wallet(first).set({bonus:24,purchased:0});
    assert.equal((await cloud(first, 'join')).requiredCoins, 25);
    await wallet(first).set({bonus:45,purchased:0});
    assert.equal((await cloud(first, 'join')).state, 'waiting');
    const cloudRoom = await cloud(second, 'join');
    const observed = () => ({room:cloudRoom.mediaRoom,connected:true,observedAt:now});
    assert.equal((await cloud(first, 'poll', observed())).state, 'active');
    assert.equal(await total(first), 40);
    assert.equal(await total(second), 0);
    for (const step of [...Array(14).fill(4000), 3000]) {
      now += step;
      await cloud(first, 'poll', observed());
      await cloud(second, 'poll', observed());
    }
    assert.equal(await total(first), 40);
    now += 1000;
    await Promise.all([cloud(first, 'poll', observed()), cloud(second, 'poll', observed())]);
    assert.equal(await total(first), 20);
    assert.equal((await correctDeclaredGender(db, 'support', first, 'female', 'Düzeltme isteği')).error,
      'match-in-progress');
    for (let elapsed = 4000; elapsed < 60000; elapsed += 4000) {
      now += 4000;
      await cloud(first, 'poll', observed());
      await cloud(second, 'poll', observed());
    }
    await wallet(first).set({ bonus: 19 }, { merge: true });
    now += 4000;
    tick = await cloud(first, 'poll', observed());
    assert.deepEqual(tick, {state:'closed',reason:'insufficient-coins'});
    assert.equal(await total(first), 19);
    assert.equal(await total(second), 0);
    await cloud(first, 'leave');
    await cloud(second, 'poll');

    const contact = 'cloudChatFixture';
    await db.doc(`users/${contact}`).set({declaredGender:'female'});
    await db.doc(`demoChatAccess/${contact}`).set({});
    await db.doc(`demoChatMembers/${contact}`).set({label:'Profil'});
    await wallet(first).set({bonus:0,purchased:0});
    assert.equal((await openChat(db, first, contact, true)).requiredCoins, 10);
    const handler = matchHttpHandler({
      deployment: { cloud:true, pilot:true }, db, video:null,
      auth: { verifyIdToken: async () => ({ uid:first, email_verified:true }) },
    });
    let status;
    let response;
    await handler({
      url:'/chat-open', method:'POST', headers:{authorization:'Bearer fixture'},
      rawBody:Buffer.from(JSON.stringify({ peerUid:contact, gender:'female', bonus:999 })),
    }, { writeHead:code => {status=code;}, end:body => {response=JSON.parse(body);} });
    assert.equal(status,409);
    assert.equal(response.requiredCoins,10);
    await handler({
      url:'/gender-correction', method:'POST', headers:{authorization:'Bearer fixture'},
      rawBody:Buffer.from(JSON.stringify({ uid:first, gender:'female', reason:'Sahte yönetici', admin:true })),
    }, { writeHead:code => {status=code;}, end:body => {response=JSON.parse(body);} });
    assert.equal(status,403);
    await wallet(first).set({bonus:15,purchased:0});
    const openings = await Promise.all([
      openChat(db, first, contact, true), openChat(db, first, contact, true),
    ]);
    assert.ok(openings[0].chatId);
    assert.equal(openings[0].chatId, openings[1].chatId);
    assert.equal(await total(first), 5);
    assert.ok((await wallet(first).collection('ledger').doc(`chat_open_${openings[0].chatId}`).get()).exists);
    assert.ok((await openChat(db, second, contact, true)).chatId);
    assert.equal(await total(second), 0);
    assert.equal((await openChat(db, first, contact, true)).chatId, openings[0].chatId);
    assert.equal(await total(first), 5);
    assert.deepEqual(await correctDeclaredGender(db, 'support', first, 'female', 'Düzeltme isteği'), {changed:true});
    assert.equal((await db.doc(`users/${first}`).get()).get('declaredGender'), 'female');
    const audit = await db.collection('chatmiuGenderAudit').where('uid','==',first).get();
    assert.equal(audit.size,1);
    assert.equal(audit.docs[0].get('actor'),'support');
    console.log('PASS bulut fiyatları, karşı cins filtresi, tekil sohbet ücreti, API sahteciliği ve denetimli düzeltme');
  } finally {
    await deleteApp(app);
  }
}
