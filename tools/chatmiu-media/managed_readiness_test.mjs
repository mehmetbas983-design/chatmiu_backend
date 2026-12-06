import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createServer} from 'node:net';
import {once} from 'node:events';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {matchDeployment} from './deployment.mjs';

test('managed readiness exposes health without enabling any user operation', async () => {
  const probe = createServer();
  probe.listen(0, '127.0.0.1');
  await once(probe, 'listening');
  const port = probe.address().port;
  await new Promise(resolve => probe.close(resolve));
  const env = {
    CHATMIU_ENV:'cloud', CHATMIU_FIREBASE_PROJECT_ID:'chatmiu-fixture',
    CHATMIU_HTTP_BIND:'managed', CHATMIU_READINESS_ONLY:'true', PORT:String(port),
  };
  assert.throws(() => matchDeployment({...env, CHATMIU_CLOUD_MATCH:'pilot'}));
  const child = spawn(process.execPath, [
    fileURLToPath(new URL('./match_server.mjs', import.meta.url)), '--cloud-only',
  ], {env:{...process.env, ...env}, stdio:['ignore','pipe','inherit']});
  try {
    await once(child.stdout, 'data', {signal:AbortSignal.timeout(10000)});
    const base = 'http://127.0.0.1:' + port;
    assert.equal((await fetch(base + '/healthz')).status, 200);
    for (const path of ['/match','/chat-open','/video-token','/video-block','/video-report',
      '/test-purchase','/account-deletion-request']) {
      const response = await fetch(base + path, {method:'POST'});
      assert.equal(response.status, 503, path);
      assert.equal((await response.json()).error, 'match-service-disabled');
    }
  } finally {
    if (child.exitCode === null) {
      const exited = once(child, 'exit');
      child.kill();
      await exited;
    }
  }
});
