import assert from 'node:assert/strict';
import test from 'node:test';
import { matchHttpHandler } from './match_http.mjs';

test('cloud video tokens auto-grant access for authenticated users', async () => {
  let issued = 0;
  const handler = matchHttpHandler({
    deployment: { cloud: true, pilot: true },
    auth: { async verifyIdToken(token, checkRevoked) {
      assert.equal(checkRevoked, true);
      if (token === 'invalid') throw new Error('invalid');
      return { uid: 'account1', email_verified: true };
    } },
    db: {
      doc: path => ({ path, get: async () => ({ exists: false }), set: async () => {} }),
      getAll: async () => [{ exists: true, get: () => true }, { get: () => false }],
    },
    video: { token: async () => { issued++; return { room: 'test-room', token: 'test-token', url: 'ws://test' }; } },
  });
  for (const [authorization, expected] of [
    [undefined, 401], ['Bearer invalid', 401], ['Bearer verified', 200],
  ]) {
    let status;
    let body;
    await handler({
      method: 'POST', url: '/video-token', headers: { authorization }, rawBody: Buffer.from('{}'),
    }, { writeHead: code => { status = code; }, end: value => { body = JSON.parse(value); } });
    assert.equal(status, expected);
  }
  assert.equal(issued, 1);
});

test('voice rooms require a verified Firebase token and restrict microphone grants to seats', async () => {
  const roomId = 'Room1234567890123456';
  const profile = {hostUid: 'speaker', seats: [{uid: 'speaker'}]};
  const db = {
    doc: path => ({
      path,
      get: async () => ({get: field => profile[field]}),
    }),
    getAll: async (...refs) => refs.map(() => ({exists: false, get: () => false})),
  };
  const { videoService } = await import('./match_video.mjs');
  const video = videoService(db, 'test-key', 'test-secret', {
    sweepRooms: false, roomService: {}, signal: 'wss://example.test',
  });
  const handler = matchHttpHandler({
    deployment: {cloud: true, pilot: true},
    db,
    video,
    auth: { async verifyIdToken(token, checkRevoked) {
      assert.equal(checkRevoked, true);
      if (!['speaker', 'listener'].includes(token)) throw new Error('Invalid token');
      return {uid: token};
    } },
  });

  for (const [token, status, canSpeak] of [
    ['bypass-token-speaker', 401],
    ['listener', 200, false],
    ['speaker', 200, true],
  ]) {
    let actualStatus;
    let body;
    await handler({
      method: 'POST', url: '/voice-room-token',
      headers: {authorization: `Bearer ${token}`},
      rawBody: Buffer.from(JSON.stringify({roomId})),
    }, {
      writeHead: code => { actualStatus = code; },
      end: value => { body = JSON.parse(value); },
    });
    assert.equal(actualStatus, status);
    if (status === 200) {
      const payload = JSON.parse(Buffer.from(body.token.split('.')[1], 'base64url'));
      assert.equal(payload.video.room, `chatmiu-voice-${roomId}`);
      assert.equal(payload.video.canSubscribe, true);
      assert.equal(payload.video.canPublish, canSpeak);
      assert.equal(body.canSpeak, canSpeak);
      if (canSpeak) assert.deepEqual(payload.video.canPublishSources, ['microphone']);
    }
  }
});

test('only the voice room host can kick or block, and only a block denies a fresh token', async () => {
  const id = 'Room1234567890123456';
  const roomPath = `chatmiuVoiceRooms/${id}`;
  const documents = new Map([
    [roomPath, {hostUid:'host', seats:[{uid:'guest'}]}],
    ['users/guest', {username:'asli23'}],
  ]);
  const removed = [];
  const doc = path => ({
    path,
    get: async () => ({
      exists: documents.has(path),
      get: field => documents.get(path)?.[field],
    }),
  });
  const db = {
    doc,
    getAll: (...refs) => Promise.all(refs.map(ref => ref.get())),
    runTransaction: operation => operation({
      get: ref => ref.get(),
      set: (ref, data) => documents.set(ref.path, data),
      update: (ref, data) => documents.set(ref.path, {...documents.get(ref.path), ...data}),
    }),
  };
  const {videoService} = await import('./match_video.mjs');
  const video = videoService(db, 'test-key', 'test-secret', {
    sweepRooms: false,
    roomService: {
      listParticipants: async () => [{identity:'host'}, {identity:'guest'}],
      removeParticipant: async (room, uid) => removed.push([room, uid]),
    },
  });
  assert.equal(await video.moderateVoiceRoom('guest', id, 'kick', 'host'), null);
  assert.equal(await video.moderateVoiceRoom('host', id, 'block', 'host'), null);
  assert.deepEqual(await video.moderateVoiceRoom('host', id, 'list'), {
    participants: [{uid:'guest', name:'asli23'}],
  });
  assert.deepEqual(await video.moderateVoiceRoom('host', id, 'kick', 'guest'), {removed:true});
  assert.deepEqual(documents.get(roomPath).seats, [{}]);
  assert.ok(await video.voiceRoomToken('guest', id));
  assert.deepEqual(await video.moderateVoiceRoom('host', id, 'block', 'guest'), {removed:true});
  assert.equal(await video.voiceRoomToken('guest', id), null);
  assert.deepEqual(removed, [[`chatmiu-voice-${id}`, 'guest'], [`chatmiu-voice-${id}`, 'guest']]);
});

test('deletion requests require recent authentication and are idempotent', async () => {
  const records = new Map();
  const handler = matchHttpHandler({
    deployment: {cloud:true, pilot:false},
    auth: {async verifyIdToken(token, checkRevoked) {
      assert.equal(checkRevoked, true);
      if (token === 'invalid') throw Error('invalid');
      return {uid:'syntheticA', auth_time:Math.floor(Date.now() / 1000) -
        (token === 'old' ? 600 : 0)};
    }},
    db: {
      doc: path => path,
      runTransaction: fn => fn({
        get: async ref => ({exists:records.has(ref)}),
        create: (ref, data) => {
          assert.equal(records.has(ref), false);
          records.set(ref, data);
        },
      }),
    },
  });
  for (const [token, expected] of [['invalid',401], ['old',403], ['fresh',202], ['fresh',202]]) {
    let status;
    await handler({
      method:'POST', url:'/account-deletion-request',
      headers:{authorization:'Bearer ' + token}, rawBody:Buffer.from('{"uid":"other"}'),
    }, {writeHead: code => { status = code; }, end() {}});
    assert.equal(status, expected);
  }
  assert.deepEqual([...records.keys()], ['chatmiuAccountDeletionRequests/syntheticA']);
});
