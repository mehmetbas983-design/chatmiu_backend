import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import test from 'node:test';
import {deleteApp, initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import {RoomServiceClient} from 'livekit-server-sdk';

const projectId = 'demo-sohbet-admin-test';
const authHost = '127.0.0.1:19099';
const firestoreHost = '127.0.0.1:18081';

test('isolated Firebase Auth and Firestore round trip', async () => {
  assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, authHost);
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, firestoreHost);
  assert.equal(process.env.GCLOUD_PROJECT, projectId);
  const id = randomUUID();
  const app = initializeApp({projectId}, id);
  const auth = getAuth(app);
  let uid;
  try {
    const signup = await fetch(
      `http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=synthetic-test`,
      {
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({
          email: `${id}@example.invalid`,
          password: randomUUID(),
          returnSecureToken: true,
        }),
        signal: AbortSignal.timeout(5000),
      },
    );
    assert.equal(signup.status, 200);
    const result = await signup.json();
    uid = result.localId;
    const token = await auth.verifyIdToken(result.idToken);
    assert.ok(token.uid === uid && token.aud === projectId, 'Unexpected synthetic identity');

    const fixture = getFirestore(app).doc(`isolatedConnectivityFixtures/${id}`);
    try {
      await fixture.create({uid});
      assert.ok((await fixture.get()).get('uid') === uid, 'Firestore fixture differs');
    } finally {
      await fixture.delete();
    }
  } finally {
    try {
      if (uid) await auth.deleteUser(uid);
    } finally {
      await deleteApp(app);
    }
  }
});

test('local LiveKit room API round trip without granting media access', async () => {
  const rtc = new RoomServiceClient('http://127.0.0.1:17880', 'devkey', 'secret', {
    requestTimeout: 10,
  });
  const name = `isolated-connectivity-${randomUUID()}`;
  try {
    await rtc.createRoom({name, maxParticipants: 2, emptyTimeout: 30});
    assert.deepEqual((await rtc.listRooms([name])).map(room => room.name), [name]);
    assert.deepEqual(await rtc.listParticipants(name), []);
  } finally {
    if ((await rtc.listRooms([name])).length) await rtc.deleteRoom(name);
  }
  assert.deepEqual(await rtc.listRooms([name]), []);
});
