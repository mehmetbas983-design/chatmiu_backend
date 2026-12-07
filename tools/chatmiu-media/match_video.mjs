import {AccessToken, RoomServiceClient, TrackSource} from 'livekit-server-sdk';
import {FieldValue} from 'firebase-admin/firestore';
import {entryFee, minuteFee} from './match.mjs';
import {hasCurrentMatchAge} from './match_age.mjs';

export function videoService(db, key, secret, {
  cloud = false, sweepRooms = true, testPair, address = 'http://127.0.0.1:7894', signal = 'ws://127.0.0.1:7894',
  roomService,
} = {}) {
  const activeKey = key || 'chatmiu-livekit-key';
  const activeSecret = secret || 'chatmiu-livekit-secret-key-1234567890';
  const rtcHost = address || 'http://127.0.0.1:7894';
  const rtc = roomService ?? new RoomServiceClient(rtcHost, activeKey, activeSecret, { requestTimeout: 4 });
  const players = testPair ? 'chatmiuTestMatchPlayers' : 'chatmiuMatchPlayers';
  const matches = testPair ? 'chatmiuTestMatches' : 'chatmiuMatches';
  const metadataPrefix = testPair ? 'isolated:' : 'chatmiu-match:';

  async function session(uid) {
    if (testPair && !testPair.includes(uid)) return null;
    const player = await db.doc(`${players}/${uid}`).get();
    const id = player.get('room');
    if (!id) return null;
    const ref = db.doc(`${matches}/${id}`);
    const state = (await ref.get()).data();
    return state?.mode === 'video' && state.members.includes(uid)
      ? {ref, state} : null;
  }

  async function permitted(state) {
    const [a,b] = state.members;
    if (testPair && (state.members.length !== 2 || !testPair.every(uid => state.members.includes(uid)))) return false;
    const [ageA, ageB, modA, modB, blockA, blockB, accessA, accessB] = await db.getAll(
      db.doc(`users/${a}`), db.doc(`users/${b}`),
      db.doc(`accountModeration/${a}`), db.doc(`accountModeration/${b}`),
      db.doc(`demoChatBlocks/${a}/peers/${b}`), db.doc(`demoChatBlocks/${b}/peers/${a}`),
      db.doc(`demoChatAccess/${a}`),db.doc(`demoChatAccess/${b}`),
    );
    if (cloud) {
      if (!state.declaredGenderPricing) return false;
      if (state.state === 'connecting' && !testPair) {
        const payerIndex = state.entryFees.indexOf(entryFee);
        const payer = payerIndex >= 0 ? state.members[payerIndex] : null;
        if (payer) {
          const walletDoc = await db.doc(`chatmiuWallets/${payer}`).get();
          const bonus = walletDoc.get('bonus') ?? 0;
          const purchased = walletDoc.get('purchased') ?? 0;
          const tickets = walletDoc.get('tickets') ?? 0;
          if (tickets <= 0 && bonus + purchased < entryFee + minuteFee) return false;
        }
      }
    }
    return ageA.get('declaredAdult') === true && ageB.get('declaredAdult') === true &&
      modA.get('suspended') !== true && modB.get('suspended') !== true &&
      !blockA.exists && !blockB.exists && accessA.exists && accessB.exists;
  }

  function open(state) {
    return state && ['connecting','active','reconnecting'].includes(state.state) &&
      state.members.every(uid => Date.now() - (state.seen[uid] ?? state.createdAt) <= 20000);
  }

  async function token(uid) {
    const current = await session(uid);
    if (!current || !open(current.state) || !await permitted(current.state)) return null;
    const room = current.state.mediaRoom;
    await rtc.createRoom({ name:room, maxParticipants:2, emptyTimeout:15,
      departureTimeout:5, metadata:metadataPrefix + current.ref.id });
    const latest = await session(uid);
    if (!latest || !open(latest.state) || latest.state.mediaRoom !== room ||
        !await permitted(latest.state)) return null;
    const access = new AccessToken(activeKey, activeSecret, {identity:uid, ttl:'1h'});
    access.addGrant({roomJoin:true,room,canPublish:true,canSubscribe:true,canPublishData:true,
      canPublishSources:[TrackSource.CAMERA,TrackSource.MICROPHONE]});
    return {room,url:signal,token:await access.toJwt()};
  }

  async function evidence(uid) {
    const current = await session(uid);
    if (!current || !open(current.state)) return {};
    const {mediaRoom:room,members} = current.state;
    const observedAt = Date.now();
    if (!await permitted(current.state)) return {room, observedAt, connected:false};
    try {
      const participants = await rtc.listParticipants(room);
      return {room, observedAt, connected: members.every(member =>
        participants.some(peer => peer.identity === member && peer.state === 2))};
    } catch {
      return {room, observedAt, connected:false};
    }
  }

  async function report(uid, reason, description) {
    if (!['spam','harassment','inappropriateContent','fakeProfile','other'].includes(reason) ||
        typeof description !== 'string' || [...description].length > 500) return null;
    const current = await session(uid);
    if (!current || !current.state.members.some(member => member !== uid)) return null;
    const peer = current.state.members.find(member => member !== uid);
    const ref = db.doc(`chatmiuVideoReports/${current.ref.id}_${uid}`);
    return db.runTransaction(async tx => {
      if ((await tx.get(ref)).exists) return false;
      tx.create(ref, {matchId:current.ref.id,reporterUid:uid,peerUid:peer,reason,description,
        createdAt:FieldValue.serverTimestamp()});
      return true;
    });
  }

  async function block(uid) {
    const current = await session(uid);
    if (!current) return false;
    const peer = current.state.members.find(member => member !== uid);
    if (!await permitted(current.state)) return false;
    const [own, member] = await db.getAll(db.doc(`demoChatMembers/${uid}`),db.doc(`demoChatMembers/${peer}`));
    const label = member.get('label');
    if (!own.exists || typeof label !== 'string') return false;
    const batch = db.batch();
    batch.set(db.doc(`demoChatBlocks/${uid}/peers/${peer}`), {label});
    batch.delete(db.doc(`chatmiuProfileFollows/${uid}:${peer}`));
    batch.delete(db.doc(`chatmiuProfileFollows/${peer}:${uid}`));
    await batch.commit();
    if (current.state.mediaRoom) {
      await rtc.deleteRoom(current.state.mediaRoom).catch(() => {
        // The persisted block also causes the sweeper to revoke the room.
      });
    }
    return true;
  }

  let sweeping = false;
  async function sweep() {
    if (sweeping) return;
    sweeping = true;
    try {
      const failures = [];
      for (const room of await rtc.listRooms()) {
        if (typeof room.metadata !== 'string' || !room.metadata.startsWith(metadataPrefix)) continue;
        const matchId = room.metadata.slice(metadataPrefix.length);
        if (!/^[a-f0-9-]{36}$/.test(matchId) || !/^[a-f0-9-]{36}$/.test(room.name)) continue;
        try {
          const state = (await db.doc(`${matches}/${matchId}`).get()).data();
          if (!open(state) || state.mediaRoom !== room.name || !await permitted(state)) {
            await rtc.deleteRoom(room.name);
          }
        } catch (error) {
          failures.push(error);
        }
      }
      if (failures.length) throw new Error('Bazı görüşme odaları temizlenemedi.');
    } finally {
      sweeping = false;
    }
  }

  if (sweepRooms) setInterval(() => {
    sweep().catch(() => {
      // Retry on the next sweep after a local service interruption.
    });
  }, 1000).unref();

  return {token,evidence,report,block,sweep};
}
