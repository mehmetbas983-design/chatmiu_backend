import assert from 'node:assert/strict';
import test from 'node:test';
import {match} from './match.mjs';

test('18+ beyanı yokken demo kullanıcısı görüntülü sıraya giremez', async () => {
  await rejectVideo(false);
});

test('Bulut görüntülü görüşmesinde beyan tek başına yetki vermez', async () => {
  await rejectVideo(true);
});

async function rejectVideo(production) {
  const docs = new Map([
    ['demoChatAccess/demo',{}],
    ['chatmiuCreatorEligibility/demo',{countryCode:'TR'}],
    ['chatmiuWallets/demo',{bonus:100}],
    ['users/demo',production ? {declaredAdult:true} : {}],
  ]);
  const snap = path => ({
    exists: docs.has(path), data: () => docs.get(path), get: field => docs.get(path)?.[field],
  });
  const db = {
    doc: path => path,
    collection: name => ({
      doc: uid => name + '/' + uid,
      where: () => ({}),
    }),
    runTransaction: callback => callback({
      get: async path => snap(path),
      getAll: async (...paths) => paths.map(snap),
    }),
  };
  const result = await match(db,'demo','join',null,Date.now(),'TR',{
    enabled:true,requested:true,connected:true,observedAt:Date.now(),production,
  });
  assert.deepEqual(result,{state:'closed',error:'video-not-authorized'});
}
