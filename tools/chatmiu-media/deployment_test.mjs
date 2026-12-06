import assert from 'node:assert/strict';
import test from 'node:test';
import {matchDeployment,secureOrigin} from './deployment.mjs';

const base = {
  CHATMIU_ENV:'cloud',
  CHATMIU_FIREBASE_PROJECT_ID:'chatmiu-example',
  CHATMIU_WEB_ORIGIN:'https://app.example.invalid',
};

test('emülatör varsayılanı ve kapalı bulut pilotu birbirinden ayrılır', () => {
  assert.equal(matchDeployment({},true).projectId,'demo-sohbet-admin-test');
  assert.equal(matchDeployment(base).pilot,false);
  assert.throws(() => matchDeployment({...base,FIRESTORE_EMULATOR_HOST:'127.0.0.1:8081'}));
  assert.throws(() => matchDeployment({...base,CHATMIU_FIREBASE_PROJECT_ID:'demo-sohbet-app'}));
  assert.throws(() => matchDeployment(base,true));
});

test('Android bulut sunucusu yönetilen TLS girişinde yalnızca geçerli bir portla açılır', () => {
  const android = { ...base, CHATMIU_WEB_ORIGIN: undefined };
  assert.equal(matchDeployment(android).webOrigin, null);
  assert.equal(matchDeployment(android).host, '127.0.0.1');
  assert.throws(() => matchDeployment({ ...android, CHATMIU_HTTP_BIND: 'managed' }));
  assert.throws(() => matchDeployment({ ...android, CHATMIU_HTTP_BIND: 'managed', PORT: '65536' }));
  assert.throws(() => matchDeployment({ ...android, CHATMIU_WEB_ORIGIN: 'http://app.example.invalid' }));
  const managed = matchDeployment({ ...android, CHATMIU_HTTP_BIND: 'managed', PORT: '8080' });
  assert.equal(managed.host, '0.0.0.0');
  assert.equal(managed.port, 8080);
});

test('pilot aynı sunucunun güvenli LiveKit uçlarını ve sunucu sırlarını ister', () => {
  const pilot = {...base,CHATMIU_CLOUD_MATCH:'pilot',
    CHATMIU_LIVEKIT_API_URL:'https://rtc.example.invalid',
    CHATMIU_LIVEKIT_URL:'wss://rtc.example.invalid'};
  assert.throws(() => matchDeployment(pilot));
  const configured = {...pilot,CHATMIU_VIDEO_KEY:'fixture-key',CHATMIU_VIDEO_SECRET:'fixture-secret'};
  assert.equal(matchDeployment(configured).signal,'wss://rtc.example.invalid');
  assert.throws(() => matchDeployment({...configured,CHATMIU_LIVEKIT_URL:'wss://elsewhere.example.invalid'}));
  assert.equal(secureOrigin('https://example.invalid/path','https'),null);
  assert.equal(secureOrigin('https://user@example.invalid','https'),null);
});
