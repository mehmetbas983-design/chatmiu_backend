import assert from 'node:assert/strict';
import test from 'node:test';
import { broadcastService } from './server.mjs';

test('cloud broadcast prefix routes requests through Firebase authentication', async () => {
  const allowedUser = 'verifiedUser';
  const auth = {
    async verifyIdToken(token, checkRevoked) {
      assert.equal(checkRevoked, true);
      return { uid: token === 'fixture' ? allowedUser : null };
    },
  };
  const db = {
    collection() { return this; },
    doc() { return this; },
    async get() { return { get: () => false }; },
  };
  const service = broadcastService({
    db, auth, apiUrl: new URL('https://rtc.example.invalid'),
    clientUrl: new URL('wss://rtc.example.invalid'), key: 'fixture', secret: 'fixture',
    prefix: '/broadcast',
  });
  async function request(url, headers = {}) {
    let status;
    let body;
    await service.handler({ method: 'POST', url, headers }, {
      writeHead: code => { status = code; },
      end: value => { body = JSON.parse(value); },
    });
    return { status, body };
  }
  try {
    assert.equal((await request('/broadcast/unknown')).status, 404);
    assert.equal((await request('/broadcast/token')).status, 401);
    assert.deepEqual(await request('/broadcast/token', { authorization: 'Bearer fixture' }), {
      status: 403, body: { code: 'adult-verification-required' },
    });
  } finally {
    service.close();
  }
});
