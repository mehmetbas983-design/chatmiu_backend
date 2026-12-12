import {AccessToken, RoomServiceClient, TrackSource} from 'livekit-server-sdk';
import {FieldValue} from 'firebase-admin/firestore';
import {entryFee, minuteFee} from './match.mjs';

export function videoService(db, key, secret, {
  cloud = false, sweepRooms = true, testPair, address = 'https://chatmiu-backend.onrender.com', signal = 'wss://chatmiu-backend.onrender.com',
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
    return true;
  }

  function open(state) {
    return state && ['connecting','active','reconnecting'].includes(state.state) &&
      state.members.every(uid => Date.now() - (state.seen[uid] ?? state.createdAt) <= 20000);
  }

  async function token(uid) {
    const current = await session(uid);
    if (!current || !open(current.state)) return null;
    const room = current.state.mediaRoom;
    try {
      await rtc.createRoom({ name:room, maxParticipants:2, emptyTimeout:15,
        departureTimeout:5, metadata:metadataPrefix + current.ref.id });
    } catch (e) {
      console.warn('LiveKit createRoom note:', e.message);
    }
    const access = new AccessToken(activeKey, activeSecret, {identity:uid, ttl:'1h'});
    access.addGrant({roomJoin:true,room,canPublish:true,canSubscribe:true,canPublishData:true,
      canPublishSources:[TrackSource.CAMERA,TrackSource.MICROPHONE]});
    return {room,url:signal,token:await access.toJwt()};
  }

  const voiceRoomId = /^[A-Za-z0-9]{20}$/;
  const voiceMemberId = /^[A-Za-z0-9_-]{1,128}$/;
  const voiceBlock = (id, uid) => db.doc(`chatmiuVoiceRoomBlocks/${id}/members/${uid}`);

  async function moderateVoiceRoom(uid, id, action, target) {
    if (testPair || typeof id !== 'string' || !voiceRoomId.test(id) ||
        !['list', 'kick', 'block'].includes(action)) return null;
    const reference = db.doc(`chatmiuVoiceRooms/${id}`);
    const [listing, moderation] = await db.getAll(reference, db.doc(`accountModeration/${uid}`));
    if (listing.get('hostUid') !== uid || moderation.get('suspended') === true) return null;
    const mediaRoom = `chatmiu-voice-${id}`;

    if (action === 'list') {
      const participants = (await rtc.listParticipants(mediaRoom))
        .filter(peer => peer.identity !== uid && voiceMemberId.test(peer.identity));
      if (!participants.length) return {participants: []};
      const profiles = await db.getAll(...participants.map(peer => db.doc(`users/${peer.identity}`)));
      return {participants: participants.map((peer, index) => {
        const profile = profiles[index];
        const name = [profile.get('username'), profile.get('name'), profile.get('displayName')]
          .find(value => typeof value === 'string' && value.trim());
        return {uid: peer.identity, name: name?.trim().slice(0, 80) || 'Katılımcı'};
      })};
    }

    if (typeof target !== 'string' || !voiceMemberId.test(target) || target === uid) return null;
    const ok = await db.runTransaction(async transaction => {
      const current = await transaction.get(reference);
      if (current.get('hostUid') !== uid) return false;
      if (action === 'block') {
        transaction.set(voiceBlock(id, target), {blockedAt: FieldValue.serverTimestamp()});
      }
      const seats = current.get('seats');
      if (Array.isArray(seats) && seats.some(seat => seat?.uid === target)) {
        transaction.update(reference, {seats: seats.map(seat => seat?.uid === target ? {} : seat)});
      }
      return true;
    });
    if (!ok) return null;
    try {
      await rtc.removeParticipant(mediaRoom, target);
    } catch (error) {
      if (error?.status !== 404 && error?.code !== 'not_found') throw error;
    }
    return {removed: true};
  }

  async function voiceRoomToken(uid, id) {
    if (testPair || typeof id !== 'string' || !/^[A-Za-z0-9]{20}$/.test(id)) return null;
    const listing = await db.doc(`chatmiuVoiceRooms/${id}`).get();
    const host = listing.get('hostUid');
    if (typeof host !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(host)) return null;

    const checks = [db.doc(`accountModeration/${uid}`), voiceBlock(id, uid)];
    if (host !== uid) {
      checks.push(
        db.doc(`accountModeration/${host}`),
        db.doc(`demoChatBlocks/${host}/peers/${uid}`),
        db.doc(`demoChatBlocks/${uid}/peers/${host}`),
      );
    }
    const [memberModeration, roomBlock, hostModeration, ...blocks] = await db.getAll(...checks);
    if (roomBlock.exists || memberModeration.get('suspended') === true ||
        hostModeration?.get('suspended') === true || blocks.some(doc => doc.exists)) return null;

    const seats = listing.get('seats');
    const canSpeak = Array.isArray(seats) && seats.slice(0, 8).some(seat => seat?.uid === uid);
    const room = `chatmiu-voice-${id}`;
    const access = new AccessToken(activeKey, activeSecret, {identity: uid, ttl: '5m'});
    access.addGrant({
      roomJoin: true, room, canPublish: canSpeak, canSubscribe: true, canPublishData: false,
      canPublishSources: canSpeak ? [TrackSource.MICROPHONE] : [],
    });
    return {room, url: signal, token: await access.toJwt(), canSpeak};
  }

  async function evidence(uid) {
    const current = await session(uid);
    if (!current || !current.state || !open(current.state)) return {};
    const room = current.state.mediaRoom;
    const members = Array.isArray(current.state.members) ? current.state.members : [];
    if (!room) return {};
    const observedAt = Date.now();
    try {
      const participants = await rtc.listParticipants(room);
      return {room, observedAt, connected: members.every(member =>
        Array.isArray(participants) && participants.some(peer => peer?.identity === member && peer?.state === 2))};
    } catch {
      return {room, observedAt, connected:false};
    }
  }

  async function report(uid, reason, description) {
    if (!['spam','harassment','inappropriateContent','fakeProfile','other'].includes(reason) ||
        typeof description !== 'string' || [...description].length > 500) return null;
    const current = await session(uid);
    if (!current || !current.state || !Array.isArray(current.state.members) || !current.state.members.some(member => member !== uid)) return null;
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
    if (!current || !current.state || !Array.isArray(current.state.members)) return false;
    const peer = current.state.members.find(member => member !== uid);
    if (!peer) return false;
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

  return {token,voiceRoomToken,moderateVoiceRoom,evidence,report,block,sweep};
}
