import assert from 'node:assert/strict';
import { test } from 'node:test';
import { activeViewers, broadcastDetails, isolatedMedia } from './broadcast_policy.mjs';

test('broadcast metadata accepts only bounded titles and known categories', () => {
  assert.deepEqual(broadcastDetails({ title: '  Müzik yayını  ', category: 'music' }),
    { title: 'Müzik yayını', category: 'music' });
  for (const title of ['', '   ', 'x'.repeat(81), 'x\u0000y', '<text>\u202E']) {
    assert.equal(broadcastDetails({ title, category: 'music' }), null);
  }
  assert.equal(broadcastDetails({ title: 'Test', category: 'unknown' }), null);
});

test('viewer count uses unique active and authorized participants', async () => {
  const participants = [
    ['host', 2], ['viewer', 2], ['viewer', 2], ['waiting', 1], ['blocked', 2], ['bad/id', 2],
  ].map(([identity, state]) => ({ identity, state }));
  assert.equal(await activeViewers(participants, 'host', async uid => uid !== 'blocked'), 1);
  assert.equal(await activeViewers([], 'host', async () => true), 0);
});

test('isolated server accepts only loopback media endpoints', () => {
  const api = new URL('http://127.0.0.1:7880');
  assert.equal(isolatedMedia(api, new URL('ws://localhost:7880')), true);
  assert.equal(isolatedMedia(api, new URL('wss://example.com')), false);
  assert.equal(isolatedMedia(new URL('https://example.com'), new URL('ws://localhost')), false);
  assert.equal(isolatedMedia(api, new URL('ws://secret@localhost')), false);
});
