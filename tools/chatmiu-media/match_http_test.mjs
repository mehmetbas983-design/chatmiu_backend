import assert from 'node:assert/strict';
import test from 'node:test';
import { matchHttpHandler } from './match_http.mjs';

test('cloud video tokens require revocation-checked identity and Firestore access', async () => {
  let issued = 0;
  const handler = matchHttpHandler({
    deployment: { cloud: true, pilot: true },
    auth: { async verifyIdToken(token, checkRevoked) {
      assert.equal(checkRevoked, true);
      if (token === 'invalid') throw new Error('invalid');
      return { uid: 'account1', email_verified: true };
    } },
    db: {
      doc: path => ({ path, get: async () => ({ exists: false }) }),
      getAll: async () => [{ exists: true, get: () => true }, { get: () => false }],
    },
    video: { token: async () => { issued++; } },
  });
  for (const [authorization, expected] of [
    [undefined, 401], ['Bearer invalid', 401], ['Bearer verified', 403],
  ]) {
    let status;
    let body;
    await handler({
      method: 'POST', url: '/video-token', headers: { authorization }, rawBody: Buffer.from('{}'),
    }, { writeHead: code => { status = code; }, end: value => { body = JSON.parse(value); } });
    assert.equal(status, expected);
    if (expected === 403) assert.equal(body.error, 'match-access-required');
  }
  assert.equal(issued, 0);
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
