import assert from 'node:assert/strict';
import test from 'node:test';
import { randomUUID } from 'node:crypto';
import { videoService } from './match_video.mjs';

test('isolated room lifecycle and access revocation', async () => {
  const pair = ['syntheticA', 'syntheticB'];
  const [first, second] = pair;
  const id = randomUUID();
  const room = randomUUID();
  const foreign = randomUUID();
  const stale = randomUUID();
  const state = {members: pair, mode:'video', state:'connecting',
    mediaRoom:room, createdAt:Date.now(), seen:{}, declaredGenderPricing:true};
  const documents = new Map([
    ['chatmiuTestMatches/' + id, state],
    ...pair.flatMap(uid => [
      ['chatmiuTestMatchPlayers/' + uid, {room:id}],
      ['users/' + uid, {declaredAdult:true}],
      ['demoChatAccess/' + uid, {}],
      ['chatmiuCreatorEligibility/' + uid, {adultVerified:true, adultVerificationExpiresAt:{toMillis: () => Date.now() + 3600000}}],
    ]),
  ]);
  const read = path => ({
    exists: documents.has(path), data: () => documents.get(path),
    get: key => documents.get(path)?.[key],
  });
  const db = {
    doc: path => ({path, id: path.split('/').at(-1), get: async () => read(path)}),
    getAll: async (...refs) => refs.map(ref => read(ref.path)),
  };
  const rooms = new Map([[foreign, {name:foreign}], [
    stale, {name:stale, metadata:'isolated:' + randomUUID()},
  ]]);
  let connected = [first, second];
  let failDelete = stale;
  const rtc = {
    async createRoom(spec) { rooms.set(spec.name, spec); },
    async listRooms() { return [...rooms.values()]; },
    async listParticipants() { return connected.map(identity => ({identity, state:2})); },
    async deleteRoom(name) {
      if (name === failDelete) throw Error('synthetic failure');
      rooms.delete(name);
    },
  };
  const service = videoService(db, 'local-test-key', 'local-test-secret', {
    cloud:true, testPair:pair, sweepRooms:false, roomService:rtc,
  });
  assert.equal(await service.token('outsider'), null);
  assert.equal((await service.token(first)).room, room);
  assert.equal(rooms.get(room).maxParticipants, 2);
  assert.equal((await service.evidence(first)).connected, true);
  connected = [first];
  assert.equal((await service.evidence(first)).connected, false);
  state.state = 'closed';
  assert.equal(await service.token(first), null);
  await assert.rejects(service.sweep(), /temizlenemedi/);
  assert.equal(rooms.has(room), false);
  failDelete = null;
  await service.sweep();
  assert.equal(rooms.has(stale), false);
  state.state = 'reconnecting';
  assert.ok(await service.token(first));
  state.createdAt = Date.now() - 21_000;
  await service.sweep();
  assert.equal(rooms.has(room), false);
  state.createdAt = Date.now();
  assert.ok(await service.token(first));
  const agePath = 'chatmiuCreatorEligibility/' + second;
  for (const data of [
    {adultVerified:true},
    {adultVerified:true, adultVerificationExpiresAt:{toMillis: () => Date.now() - 1}},
    {adultVerified:false, adultVerificationExpiresAt:{toMillis: () => Date.now() + 60_000}},
  ]) {
    documents.set(agePath, data);
    assert.equal(await service.token(first), null);
    assert.equal((await service.evidence(first)).connected, false);
  }
  documents.delete(agePath);
  assert.equal(await service.token(first), null);
  await service.sweep();
  assert.equal(rooms.has(room), false);
  assert.equal(rooms.has(foreign), true);
});

test('local LiveKit creates and removes a synthetic room', {
  skip: process.env.CHATMIU_LOCAL_ROOM_API !== '1',
}, async () => {
  const {RoomServiceClient} = await import('livekit-server-sdk');
  const rtc = new RoomServiceClient('http://127.0.0.1:17880', 'devkey', 'secret');
  const name = randomUUID();
  try {
    await rtc.createRoom({name, maxParticipants:2});
    assert.equal((await rtc.listRooms([name]))[0].name, name);
    assert.deepEqual(await rtc.listParticipants(name), []);
  } finally {
    await rtc.deleteRoom(name);
  }
  assert.deepEqual(await rtc.listRooms([name]), []);
});
