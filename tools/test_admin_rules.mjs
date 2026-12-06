import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { localAuth } from './demo_admin_auth.mjs';
import { grantExistingDemoChatAccess } from './grant_demo_chat_access.mjs';

const project = 'demo-sohbet-admin-test';
const root = `projects/${project}/databases/(default)/documents`;
const base = `http://127.0.0.1:18081/v1/${root}`;
const auth = localAuth(project);
const password = randomUUID();

async function firestore(path, { token, method = 'GET', body, expected = 200 } = {}) {
  const response = await fetch(base + path, {
    method,
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(body ? { 'Content-Type': 'application/json' } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await response.json();
  assert.equal(response.status, expected, `${method} ${path}: ${JSON.stringify(data.error ?? {})}`);
  return data;
}

const string = (stringValue) => ({ stringValue });
const boolean = (booleanValue) => ({ booleanValue });
const timestamp = (timestampValue) => ({ timestampValue });
const map = (fields) => ({ mapValue: { fields } });
const randomId = () => randomBytes(10).toString('hex');

async function commit(token, writes, expected) {
  return firestore(':commit', { token, method: 'POST', body: { writes }, expected });
}

function auditWrite(id, kind, targetUid, actorUid, fields = {}) {
  return {
    update: {
      name: `${root}/adminAudit/${id}`,
      fields: { kind: string(kind), targetUid: string(targetUid), actorUid: string(actorUid), ...fields },
    },
    updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
  };
}

function moderationWrite(id, uid, kind, suspended) {
  return {
    update: {
      name: `${root}/accountModeration/${uid}`,
      fields: { auditId: string(id), lastAction: string(kind), suspended: boolean(suspended) },
    },
  };
}

const adminEmail = `admin-${randomUUID()}@example.invalid`;
const provisioned = await auth.signUp(adminEmail, password);
await auth.grantAdmin(provisioned.localId);
const admin = await auth.signIn(adminEmail, password);
const first = await auth.signUp(`first-${randomUUID()}@example.invalid`, password);
const second = await auth.signUp(`second-${randomUUID()}@example.com`, password);

for (const user of [first, second]) {
  const profile = `/users/${user.localId}`;
  const fields = { username: string('Örnek test hesabı'), bio: string('') };
  await firestore(profile, {
    token: user.idToken, method: 'PATCH',
    body: { fields: { ...fields, role: string('admin') } }, expected: 403,
  });
  await commit(user.idToken, [{
    update: {
      name: root + profile,
      fields: { ...fields, declaredAdult: boolean(true) },
    },
    updateTransforms: ['createdAt', 'adultDeclaredAt'].map((fieldPath) => ({
      fieldPath, setToServerValue: 'REQUEST_TIME',
    })),
  }]);
  for (const [field, value] of Object.entries({
    role: string('admin'),
    createdAt: timestamp('2020-01-01T00:00:00Z'),
    privacy_online: string('true'),
  })) {
    await firestore(`${profile}?updateMask.fieldPaths=${field}`, {
      token: user.idToken, method: 'PATCH',
      body: { fields: { [field]: value } }, expected: 403,
    });
  }
  await firestore(`${profile}?updateMask.fieldPaths=privacy_online`, {
    token: user.idToken, method: 'PATCH',
    body: { fields: { privacy_online: boolean(false) } },
  });
}

const declarationPath = `/users/${first.localId}?updateMask.fieldPaths=declaredGender`;
for (const [token, gender, expected] of [
  [first.idToken, 'invalid', 403],
  [second.idToken, 'female', 403],
  [first.idToken, 'male', 200],
  [first.idToken, 'female', 403],
]) {
  await firestore(declarationPath, {
    token, method: 'PATCH', body: { fields: { declaredGender: string(gender) } }, expected,
  });
}
await firestore(declarationPath, {
  token: first.idToken, method: 'PATCH', body: { fields: {} }, expected: 403,
});
await firestore(`/users/${second.localId}?updateMask.fieldPaths=declaredGender`, {
  token: second.idToken, method: 'PATCH', body: { fields: { declaredGender: string('female') } },
});
console.log('PASS cinsiyet beyanı sahibi, erkek ve kadın değerleri, değiştirme ve silme yasağı');

const reportWrite = (user, contact, reason, description) => [{
  update: {
    name: `${root}/users/${user.localId}`,
    fields: { demoReports: map({ [contact]: map({ reason: string(reason), description: string(description) }) }) },
  },
  updateMask: { fieldPaths: [`demoReports.${contact}`] },
  updateTransforms: [{ fieldPath: `demoReports.${contact}.createdAt`, setToServerValue: 'REQUEST_TIME' }],
}];
await commit(first.idToken, reportWrite(first, 'deniz', 'spam', 'Sentetik şikâyet'));
await commit(first.idToken, reportWrite(first, 'deniz', 'spam', 'Yineleme'), 403);
await commit(second.idToken, reportWrite(first, 'deniz', 'spam', 'Yetkisiz'), 403);
await commit(first.idToken, reportWrite(first, 'ece', 'invalid', ''), 403);
await commit(first.idToken, reportWrite(first, 'ece', 'other', 'a'.repeat(501)), 403);
await firestore(`/users/${first.localId}?updateMask.fieldPaths=demoReports.deniz`, {
  token: first.idToken, method: 'PATCH', body: { fields: {} }, expected: 403,
});

for (const token of [undefined, second.idToken]) {
  for (const path of ['/users', '/adminAudit', '/accountModeration', `/users/${first.localId}`]) {
    await firestore(path, { token, expected: 403 });
  }
}
await firestore(`/accountModeration/${first.localId}`, { token: second.idToken, expected: 403 });
await commit(second.idToken, [auditWrite(randomId(), 'reportStatus', first.localId, second.localId, {
  contact: string('deniz'), status: string('resolved'),
})], 403);
await commit(second.idToken, [
  moderationWrite(randomId(), first.localId, 'suspension', true),
], 403);
console.log('PASS anonim ve normal hesap erişimi, rol alanı ve yetkisiz yönetici yazımı');

const profiles = await firestore('/users', { token: admin.idToken });
assert.equal(profiles.documents.length, 2);
const report = await firestore(`/users/${first.localId}`, { token: admin.idToken });
assert.equal(report.fields.demoReports.mapValue.fields.deniz.mapValue.fields.reason.stringValue, 'spam');

const statusId = randomId();
const status = auditWrite(statusId, 'reportStatus', first.localId, admin.localId, {
  contact: string('deniz'), status: string('reviewed'),
});
await commit(admin.idToken, [status]);
await commit(admin.idToken, [status], 403);
await commit(admin.idToken, [auditWrite(randomId(), 'reportStatus', first.localId, second.localId, {
  contact: string('deniz'), status: string('resolved'),
})], 403);
await commit(admin.idToken, [auditWrite(randomId(), 'reportStatus', first.localId, admin.localId, {
  contact: string('mert'), status: string('resolved'),
})], 403);
await firestore(`/adminAudit/${statusId}`, {
  token: admin.idToken, method: 'DELETE', expected: 403,
});
console.log('PASS yönetici profil ve şikâyet okuma, durum kaydı, imza doğrulaması ve kayıt bütünlüğü');

async function moderate(kind, suspended) {
  const id = randomId();
  await commit(admin.idToken, [
    auditWrite(id, kind, first.localId, admin.localId),
    moderationWrite(id, first.localId, kind, suspended),
  ]);
}

await commit(admin.idToken, [
  moderationWrite(randomId(), first.localId, 'suspension', true),
], 403);
await moderate('warning', false);
const warned = await firestore(`/accountModeration/${first.localId}`, { token: first.idToken });
assert.equal(warned.fields.lastAction.stringValue, 'warning');
await moderate('suspension', true);
await firestore(`/users/${first.localId}`, { token: first.idToken, expected: 403 });
await firestore(`/users/${first.localId}`, {
  token: first.idToken, method: 'PATCH', body: { fields: { username: string('Denied') } }, expected: 403,
});
await moderate('warning', true);
const suspended = await firestore(`/accountModeration/${first.localId}`, { token: first.idToken });
assert.equal(suspended.fields.suspended.booleanValue, true);
await moderate('restore', false);
await firestore(`/users/${first.localId}`, { token: first.idToken });
const audit = await firestore('/adminAudit', { token: admin.idToken });
assert.equal(audit.documents.length, 5);
console.log('PASS kayıt zorunluluğu, uyarı, askıya alma, askıda profil engeli ve askıyı kaldırma');

const third = await auth.signUp(`third-${randomUUID()}@example.invalid`, password);
const outsider = await auth.signUp(`outsider-${randomUUID()}@example.invalid`, password);
const array = (values) => ({ arrayValue: { values: values.map(string) } });
const patch = (path, token, fields, expected = 200) =>
  firestore(path, { token, method: 'PATCH', body: { fields }, expected });
const membersPath = (user) => `/demoChatMembers/${user.localId}`;
const enroll = (user, expected = 200) =>
  patch(membersPath(user), user.idToken, { label: string('Sentetik demo') }, expected);

await patch(`/users/${third.localId}`, third.idToken, { username: string('Üçüncü') });
await patch(`/users/${outsider.localId}`, outsider.idToken, { username: string('Dış hesap') });
const accessPath = (user) => `/demoChatAccess/${user.localId}`;
await enroll(first, 403);
await patch(accessPath(first), first.idToken, {}, 403);
await patch(accessPath(first), admin.idToken, {}, 403);
await assert.rejects(grantExistingDemoChatAccess(project, [
  first.email, `missing-${randomUUID()}@example.invalid`,
]), /hesabı bulunamadı/i);
await firestore(accessPath(first), { token: first.idToken, expected: 404 });

assert.equal(await grantExistingDemoChatAccess(project, [first.email, second.email, third.email]), 3);
await firestore(accessPath(second), { token: second.idToken });
await firestore(accessPath(second), { token: first.idToken, expected: 403 });
await firestore('/demoChatAccess', { token: first.idToken, expected: 403 });
await enroll(first);
await enroll(second);
await enroll(third);
await enroll(outsider, 403);
await firestore('/demoChatMembers', { token: outsider.idToken, expected: 403 });
await patch(membersPath(first), second.idToken, { label: string('Başka profil') }, 403);
await patch(membersPath(first), first.idToken, { label: string('Demo'), email: string('private') }, 403);

const members = [first.localId, second.localId].sort();
const conversation = `/demoChats/${members.join('_')}`;
const messages = `${conversation}/messages`;
const membership = { members: array(members) };
await patch(conversation, third.idToken, membership, 403);
await patch(`/demoChats/${[...members].reverse().join('_')}`, first.idToken, {
  members: array([...members].reverse()),
}, 403);
await patch(conversation, first.idToken, membership, 403);
await patch(conversation, 'owner', membership);
await patch(conversation, second.idToken, membership);
await patch(conversation, first.idToken, { members: array([first.localId, third.localId]) }, 403);

function send(id, from, to, override = {}, expected = 200) {
  const { fields = {}, withTimestamp = true } = override;
  return commit(from.idToken, [{
    update: {
      name: `${root}${messages}/${id}`,
      fields: {
        senderUid: string(from.localId),
        recipientUid: string(to.localId),
        text: string('Sentetik test mesajı'),
        ...fields,
      },
    },
    ...(withTimestamp && {
      updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
    }),
  }], expected);
}

const messageId = randomId();
const messagePath = `${messages}/${messageId}`;
await send(messageId, first, second);
const sent = await firestore(messagePath, { token: second.idToken });
assert.ok(sent.fields.createdAt.timestampValue);
assert.equal(sent.fields.readAt, undefined);
await firestore(messages, { token: first.idToken });
await firestore(messages, { token: second.idToken });
for (const token of [undefined, third.idToken, outsider.idToken, admin.idToken]) {
  await firestore(conversation, { token, expected: 403 });
  await firestore(messages, { token, expected: 403 });
  await firestore(messagePath, { token, expected: 403 });
}
await send(randomId(), third, second, {}, 403);
await send(randomId(), first, second, { fields: { senderUid: string(second.localId) } }, 403);
await send(randomId(), first, first, {}, 403);
await send(randomId(), first, second, { fields: { text: string('x'.repeat(2001)) } }, 403);
await send(randomId(), first, second, {
  fields: { createdAt: timestamp('2000-01-01T00:00:00Z') }, withTimestamp: false,
}, 403);
console.log('PASS demo üyeliği, katılımcı erişimi, kalıcı geçmiş, zaman damgası ve gönderici doğrulaması');

const receipt = {
  transform: {
    document: `${root}${messagePath}`,
    fieldTransforms: [{ fieldPath: 'readAt', setToServerValue: 'REQUEST_TIME' }],
  },
};
await commit(first.idToken, [receipt], 403);
await commit(third.idToken, [receipt], 403);
await commit(second.idToken, [receipt], 403);
await patch(`/users/${second.localId}?updateMask.fieldPaths=privacy_read`,
  second.idToken, { privacy_read: boolean(true) });
await commit(second.idToken, [receipt]);
await commit(second.idToken, [receipt], 403);
const read = await firestore(messagePath, { token: first.idToken });
assert.ok(read.fields.readAt.timestampValue);
assert.equal(read.fields.text.stringValue, sent.fields.text.stringValue);
await patch(`${messagePath}?updateMask.fieldPaths=text`, second.idToken, {
  text: string('Değiştirildi'),
}, 403);
await firestore(messagePath, { token: first.idToken, method: 'DELETE', expected: 403 });
console.log('PASS yalnızca alıcının tek seferlik okundu kaydı ve değiştirilemeyen mesaj geçmişi');

const blockPath = `/demoChatBlocks/${first.localId}/peers/${second.localId}`;
await patch(blockPath, second.idToken, { label: string('Sentetik demo') }, 403);
await patch(blockPath, first.idToken, { label: string('Sahte etiket') }, 403);
await patch(blockPath, first.idToken, { label: string('Sentetik demo') });
await firestore(blockPath, { token: second.idToken, expected: 403 });
await send(randomId(), first, second, {}, 403);
await send(randomId(), second, first, {}, 403);
await firestore(blockPath, { token: first.idToken, method: 'DELETE' });
await send(randomId(), second, first);
await moderate('suspension', true);
await send(randomId(), first, second, {}, 403);
await send(randomId(), second, first, {}, 403);
await firestore(messages, { token: first.idToken, expected: 403 });
await moderate('restore', false);
await send(randomId(), first, second);
console.log('PASS karşılıklı engelleme, özel engel listesi, engeli kaldırma, askıya alma ve geri açma');

await firestore(accessPath(second), { token: 'owner', method: 'DELETE' });
await firestore(messages, { token: second.idToken, expected: 403 });
await send(randomId(), second, first, {}, 403);
await send(randomId(), first, second, {}, 403);
await firestore(messagePath, { token: first.idToken });
assert.equal(await grantExistingDemoChatAccess(project, [second.email]), 1);
await firestore(messagePath, { token: second.idToken });
console.log('PASS açık UID yetkisi, kendi kendine yetki yasağı ve kayıtları silmeden erişim iptali');

const firstPresence = `/demoPresence/${first.localId}/sessions`;
const secondPresence = `/demoPresence/${second.localId}/sessions`;
const firstSession = randomId();
const secondSession = randomId();
const presenceWrite = (path, id, fields = {}) => ({
  update: { name: `${root}${path}/${id}`, fields },
  updateTransforms: [{ fieldPath: 'seenAt', setToServerValue: 'REQUEST_TIME' }],
});
const setShared = (user, enabled) => patch(
  `/users/${user.localId}?updateMask.fieldPaths=privacy_online`,
  user.idToken, { privacy_online: boolean(enabled) },
);

await commit(first.idToken, [presenceWrite(firstPresence, firstSession)], 403);
await setShared(first, true);
await setShared(second, true);
await commit(first.idToken, [presenceWrite(firstPresence, firstSession)]);
await commit(second.idToken, [presenceWrite(secondPresence, secondSession)]);
await commit(first.idToken, [presenceWrite(firstPresence, firstSession)]);
const visiblePresence = await firestore(firstPresence, { token: second.idToken });
assert.ok(visiblePresence.documents[0].fields.seenAt.timestampValue);
for (const token of [undefined, outsider.idToken, admin.idToken]) {
  await firestore(firstPresence, { token, expected: 403 });
  await firestore(`${firstPresence}/${firstSession}`, { token, expected: 403 });
}
await commit(second.idToken, [presenceWrite(firstPresence, randomId())], 403);
await commit(first.idToken, [presenceWrite(firstPresence, randomId(), {
  label: string('Unexpected field'),
})], 403);
await patch(`${firstPresence}/${randomId()}`, first.idToken, {
  seenAt: timestamp('2099-01-01T00:00:00Z'),
}, 403);
await firestore(`${firstPresence}/${firstSession}`, {
  token: second.idToken, method: 'DELETE', expected: 403,
});
console.log('PASS yetkili demo durum okuması, sahiplik ve sunucu zaman damgası');

await patch(blockPath, first.idToken, { label: string('Sentetik demo') });
await firestore(firstPresence, { token: second.idToken, expected: 403 });
await firestore(secondPresence, { token: first.idToken, expected: 403 });
await firestore(blockPath, { token: first.idToken, method: 'DELETE' });
await setShared(first, false);
await firestore(firstPresence, { token: second.idToken, expected: 403 });
await commit(first.idToken, [presenceWrite(firstPresence, firstSession)], 403);
await firestore(`${firstPresence}/${firstSession}`, {
  token: first.idToken, method: 'DELETE',
});
await setShared(first, true);
await commit(first.idToken, [presenceWrite(firstPresence, firstSession)]);
await moderate('suspension', true);
await firestore(firstPresence, { token: second.idToken, expected: 403 });
await firestore(secondPresence, { token: first.idToken, expected: 403 });
await commit(first.idToken, [presenceWrite(firstPresence, firstSession)], 403);
await firestore(`${firstPresence}/${firstSession}`, {
  token: first.idToken, method: 'DELETE',
});
await moderate('restore', false);
console.log('PASS durum gizliliği, iki yönlü engel, askıya alma ve kapanışta silme');

const firstTyping = `${conversation}/typing/${first.localId}/sessions`;
const secondTyping = `${conversation}/typing/${second.localId}/sessions`;
const firstTypingId = randomId();
const secondTypingId = randomId();
const typingWrite = (path, id, fields = {}) => ({
  update: { name: `${root}${path}/${id}`, fields },
  updateTransforms: [{ fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME' }],
});

await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)]);
await commit(second.idToken, [typingWrite(secondTyping, secondTypingId)]);
await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)]);
const typing = await firestore(firstTyping, { token: second.idToken });
assert.ok(typing.documents[0].fields.updatedAt.timestampValue);
assert.deepEqual(Object.keys(typing.documents[0].fields), ['updatedAt']);
for (const token of [undefined, third.idToken, outsider.idToken, admin.idToken]) {
  await firestore(firstTyping, { token, expected: 403 });
  await firestore(`${firstTyping}/${firstTypingId}`, { token, expected: 403 });
}
await commit(second.idToken, [typingWrite(firstTyping, firstTypingId)], 403);
await commit(third.idToken, [typingWrite(`${conversation}/typing/${third.localId}/sessions`, randomId())], 403);
await commit(first.idToken, [typingWrite(firstTyping, randomId(), { text: string('Draft') })], 403);
await patch(`${firstTyping}/${randomId()}`, first.idToken, {
  updatedAt: timestamp('2099-01-01T00:00:00Z'),
}, 403);
await firestore(`${firstTyping}/${firstTypingId}`, {
  token: second.idToken, method: 'DELETE', expected: 403,
});
console.log('PASS yazıyor durumu yalnızca katılımcıya açık, metin taşımıyor ve sunucu saati kullanıyor');

await patch(blockPath, first.idToken, { label: string('Sentetik demo') });
await firestore(firstTyping, { token: second.idToken, expected: 403 });
await firestore(secondTyping, { token: first.idToken, expected: 403 });
await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)], 403);
await commit(second.idToken, [typingWrite(secondTyping, secondTypingId)], 403);
await firestore(`${firstTyping}/${firstTypingId}`, {
  token: first.idToken, method: 'DELETE',
});
await firestore(blockPath, { token: first.idToken, method: 'DELETE' });

await moderate('suspension', true);
await firestore(firstTyping, { token: second.idToken, expected: 403 });
await firestore(secondTyping, { token: first.idToken, expected: 403 });
await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)], 403);
await commit(second.idToken, [typingWrite(secondTyping, secondTypingId)], 403);
await moderate('restore', false);
await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)]);
await firestore(`${firstTyping}/${firstTypingId}`, {
  token: first.idToken, method: 'DELETE',
});
const cleared = await firestore(firstTyping, { token: second.idToken });
assert.equal((cleared.documents ?? []).length, 0);
console.log('PASS engel ve askıda iki yönlü yazıyor engeli, sahip tarafından temizleme');

const fieldFilter = (fieldPath, op, value) => ({
  fieldFilter: { field: { fieldPath }, op, value },
});
const threadsFor = (token, uid, expected = 200) => firestore(':runQuery', {
  token, method: 'POST', expected,
  body: {
    structuredQuery: {
      from: [{ collectionId: 'demoChats' }],
      ...(uid && { where: fieldFilter('members', 'ARRAY_CONTAINS', string(uid)) }),
    },
  },
});
const ownThreads = await threadsFor(first.idToken, first.localId);
assert.deepEqual(ownThreads.filter(row => row.document).map(row => row.document.name),
  [root + conversation]);
await threadsFor(first.idToken, second.localId, 403);
await threadsFor(first.idToken, undefined, 403);
await threadsFor(third.idToken, first.localId, 403);
await threadsFor(undefined, first.localId, 403);
console.log('PASS sohbet listesi sunucu tarafında katılımcı filtresi gerektiriyor');

const cursorPath = (user) => `/demoChatReads/${user.localId}/threads/${members.join('_')}`;
async function unreadCount(user, through, expected = 200, onlyRead = false) {
  const filters = [fieldFilter('recipientUid', 'EQUAL', string(user.localId))];
  if (through) filters.push(fieldFilter('createdAt', 'GREATER_THAN', timestamp(through)));
  if (onlyRead) filters.push(fieldFilter('readAt', 'GREATER_THAN', timestamp('1970-01-01T00:00:00Z')));
  const response = await firestore(`${conversation}:runAggregationQuery`, {
    method: 'POST', token: user.idToken, expected,
    body: {
      structuredAggregationQuery: {
        structuredQuery: {
          from: [{ collectionId: 'messages' }],
          where: filters.length === 1 ? filters[0] : { compositeFilter: { op: 'AND', filters } },
        },
        aggregations: [{ alias: 'unread', count: {} }],
      },
    },
  });
  return Number(response[0]?.result?.aggregateFields?.unread?.integerValue ?? 0);
}
assert.ok(await unreadCount(first, null) > 0);
await unreadCount(third, null, 403);
const legacyReadCount = await unreadCount(second, null, 200, true);
assert.ok(legacyReadCount > 0);
assert.ok(await unreadCount(second, null) >= legacyReadCount);
const legacy = await firestore(messages, { token: first.idToken });
const through = legacy.documents.map(doc => doc.fields.createdAt.timestampValue).sort().at(-1);
await patch(cursorPath(first), second.idToken, { through: timestamp(through) }, 403);
await patch(cursorPath(third), third.idToken, { through: timestamp(through) }, 403);
await patch(cursorPath(first), first.idToken, { through: timestamp('2099-01-01T00:00:00Z') }, 403);
await patch(cursorPath(first), first.idToken, { through: timestamp(through), extra: string('invalid') }, 403);
await patch(cursorPath(first), first.idToken, { through: timestamp(through) });
await firestore(cursorPath(first), { token: second.idToken, expected: 403 });
await firestore(`/demoChatReads/${first.localId}/threads`, { token: second.idToken, expected: 403 });
await patch(cursorPath(first), first.idToken, { through: timestamp('2000-01-01T00:00:00Z') }, 403);
assert.equal(await unreadCount(first, through), 0);
const nextMessageId = randomId();
await send(nextMessageId, second, first);
assert.equal(await unreadCount(first, through), 1);
const afterCursor = await firestore(`${messages}/${nextMessageId}`, { token: second.idToken });
assert.equal(afterCursor.fields.readAt, undefined);
await moderate('suspension', true);
await threadsFor(first.idToken, first.localId, 403);
await firestore(cursorPath(first), { token: first.idToken, expected: 403 });
await moderate('restore', false);
console.log('PASS özel okunmamış sayacı, okundu paylaşımından bağımsız işaret ve yetkisiz sayaç engeli');

const originalId = randomId();
await send(originalId, first, second);
const replyId = randomId();
await send(replyId, second, first, { fields: { replyTo: string(originalId) } });
await send(randomId(), first, second, { fields: { replyTo: string(randomId()) } }, 403);
const deletion = [
  { delete: `${root}${messages}/${originalId}` },
  {
    update: { name: `${root}${conversation}`, fields: { lastDeletion: map({ id: string(originalId) }) } },
    updateMask: { fieldPaths: ['lastDeletion'] },
    updateTransforms: [{ fieldPath: 'lastDeletion.time', setToServerValue: 'REQUEST_TIME' }],
  },
];
await commit(first.idToken, [deletion[0]], 403);
await commit(second.idToken, deletion, 403);
await commit(first.idToken, [deletion[1]], 403);
await commit(first.idToken, deletion);
await firestore(`${messages}/${originalId}`, { token: second.idToken, expected: 404 });
const reply = await firestore(`${messages}/${replyId}`, { token: second.idToken });
assert.equal(reply.fields.replyTo.stringValue, originalId);
console.log('PASS sohbet içi yanıt ve yalnızca gönderenin mesajı silebilmesi');

const firstPrivacy = `/users/${first.localId}?updateMask.fieldPaths=privacy_typing`;
await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)]);
await patch(firstPrivacy, first.idToken, { privacy_typing: boolean(false) });
await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)], 403);
await firestore(firstTyping, { token: second.idToken, expected: 403 });
await firestore(`${firstTyping}/${firstTypingId}`, { token: first.idToken, method: 'DELETE' });
await patch(firstPrivacy, first.idToken, { privacy_typing: boolean(true) });
await commit(first.idToken, [typingWrite(firstTyping, firstTypingId)]);
await firestore(firstTyping, { token: second.idToken });
console.log('PASS yazıyor durumunu gizleme, temizleme ve tekrar paylaşma');

const liveReportPath = `/liveDemoReports/${first.localId}_${second.localId}`;
const liveReport = {
  update: { name: `${root}${liveReportPath}`, fields: {
    chatId: string(members.join('_')), peerUid: string(second.localId),
    reason: string('harassment'), description: string('Canlı sohbet şikâyeti'),
  } },
  updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
};
await firestore(liveReportPath, { token: first.idToken, expected: 404 });
await commit(second.idToken, [liveReport], 403);
const unrelated = structuredClone(liveReport);
unrelated.update.name = `${root}/liveDemoReports/${first.localId}_${third.localId}`;
unrelated.update.fields.peerUid = string(third.localId);
await commit(first.idToken, [unrelated], 403);
await commit(first.idToken, [liveReport]);
await commit(first.idToken, [liveReport], 403);
await firestore(liveReportPath, { token: first.idToken });
await firestore(liveReportPath, { token: first.idToken, method: 'DELETE', expected: 403 });
await firestore(liveReportPath, { token: second.idToken, expected: 403 });
await firestore('/liveDemoReports', { token: first.idToken, expected: 403 });
const liveReports = await firestore('/liveDemoReports', { token: admin.idToken });
assert.equal(liveReports.documents[0].fields.reason.stringValue, 'harassment');
const liveStatus = auditWrite(randomId(), 'liveReportStatus', first.localId, admin.localId, {
  contact: string(second.localId), status: string('reviewed'),
});
await commit(first.idToken, [liveStatus], 403);
await commit(admin.idToken, [liveStatus]);
await commit(admin.idToken, [auditWrite(randomId(), 'liveReportStatus', first.localId, admin.localId, {
  contact: string(third.localId), status: string('resolved'),
})], 403);
console.log('PASS canlı sohbet şikâyeti, mükerrer kayıt engeli, gizlilik ve yönetici durum kaydı');

const { processDailyRewards } = await import('./chatmiu_rewards.mjs');
const walletPath = `/chatmiuWallets/${first.localId}`;
const day = String(Math.floor(Date.now() / 86400000));
const rewardPath = `/chatmiuDailyRequests/${first.localId}/days/${day}`;
const daily = {
  update: { name: root + rewardPath, fields: { processedAt: { nullValue: null } } },
  updateTransforms: [{ fieldPath: 'requestedAt', setToServerValue: 'REQUEST_TIME' }],
};
await firestore('/chatmiuLive', { expected: 403 });
await firestore('/chatmiuLive', { token: first.idToken, expected: 403 });
const viewerEligibility = `/chatmiuCreatorEligibility/${first.localId}`;
await patch(viewerEligibility, first.idToken, {adultVerified: boolean(true)}, 403);
await patch(viewerEligibility, 'owner', {adultVerified: boolean(true)});
await firestore('/chatmiuLive', { token: first.idToken });
await patch('/chatmiuLive/forged', first.idToken, { viewerCount: { integerValue: '25' } }, 403);
await patch(walletPath, first.idToken, { purchased: { integerValue: '999' } }, 403);
await commit(second.idToken, [daily], 403);
const wrongDay = structuredClone(daily);
wrongDay.update.name = root + rewardPath.replace(/\d+$/, '0');
await commit(first.idToken, [wrongDay], 403);
await commit(first.idToken, [daily]);
await commit(first.idToken, [daily], 403);
const processed = await Promise.all([processDailyRewards({ test: true }), processDailyRewards({ test: true })]);
assert.equal(processed[0] + processed[1], 1);
assert.equal(await processDailyRewards({ test: true }), 0);
const wallet = await firestore(walletPath, { token: first.idToken });
assert.equal(wallet.fields.bonus.integerValue, '5');
assert.equal(wallet.fields.purchased.integerValue, '0');
await firestore(walletPath, { token: second.idToken, expected: 403 });
await firestore(walletPath, { token: admin.idToken });
const walletLedger = await firestore(`${walletPath}/ledger`, { token: first.idToken });
assert.equal(walletLedger.documents.length, 1);
assert.ok((await firestore(rewardPath, { token: first.idToken })).fields.processedAt.timestampValue);
console.log('PASS Chatmiu yayın yazma engeli, cüzdan gizliliği ve eşzamanlı günlük ödül idempotansı');

const { verifyGifts } = await import('./chatmiu-media/test_gifts.mjs');
await verifyGifts(first.localId, second.localId);
const liveRoom = '/chatmiuLive/gift-test';
const hostEligibility = `/chatmiuCreatorEligibility/${second.localId}`;
await patch(hostEligibility, 'owner', {adultVerified: boolean(true)});
const broadcastMember = `/chatmiuBroadcastMembers/gift-test/users/${first.localId}`;
const roomComment = (actor, sender = actor) => {
  const id = randomId();
  return [
    {
      update: {name: `${root}${liveRoom}/comments/${id}`, fields: {
        authorUid: string(sender.localId), text: string('Test yorumu'),
      }},
      updateTransforms: [{fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME'}],
    }, {
      update: {name: `${root}${liveRoom}/posting/${actor.localId}`, fields: {commentId: string(id)}},
      updateTransforms: [{fieldPath: 'at', setToServerValue: 'REQUEST_TIME'}],
    },
  ];
};
const sessionTime = timestamp(new Date(Date.now() + 120_000).toISOString());
await firestore(`${liveRoom}/comments`, {token: first.idToken, expected: 403});
await patch(broadcastMember, first.idToken, {expiresAt: sessionTime}, 403);
await patch(broadcastMember, 'owner', {expiresAt: sessionTime});
await patch(viewerEligibility, 'owner', {adultVerified: boolean(false)});
await firestore(`${liveRoom}/comments`, {token: first.idToken, expected: 403});
await commit(first.idToken, roomComment(first), 403);
await patch(viewerEligibility, 'owner', {adultVerified: boolean(true)});
await commit(first.idToken, roomComment(first, second), 403);
await commit(first.idToken, [roomComment(first)[0]], 403);
await commit(first.idToken, roomComment(first));
await commit(first.idToken, roomComment(first), 403);
await firestore(`${liveRoom}/comments`, {expected: 403});
await firestore(`${liveRoom}/comments`, {token: first.idToken});
await patch(broadcastMember, 'owner', {expiresAt: sessionTime, muted: boolean(true)});
await commit(first.idToken, roomComment(first), 403);
await firestore(`${liveRoom}/comments`, {token: first.idToken});
await patch(broadcastMember, 'owner', {expiresAt: sessionTime, blocked: boolean(true)});
await firestore(`${liveRoom}/comments`, {token: first.idToken, expected: 403});
await patch(broadcastMember, 'owner', {expiresAt: timestamp('2000-01-01T00:00:00Z')});
await firestore(`${liveRoom}/comments`, {token: first.idToken, expected: 403});
await patch(broadcastMember, 'owner', {expiresAt: sessionTime});
await patch(blockPath, first.idToken, {label: string('Sentetik demo')});
await commit(first.idToken, roomComment(first), 403);
await firestore(`${liveRoom}/comments`, {token: first.idToken, expected: 403});
await firestore(blockPath, {token: first.idToken, method: 'DELETE'});
await firestore(liveRoom, {token: 'owner', method: 'DELETE'});
await firestore(`${liveRoom}/comments`, {token: first.idToken, expected: 403});
console.log('PASS yayın sohbeti üyelik, sahte gönderici, hız sınırı, susturma, engel ve kapanış');
const eligibility = `/chatmiuCreatorEligibility/${second.localId}`;
await patch(eligibility, second.idToken, { broadcastAllowed: boolean(true) }, 403);
await patch(eligibility, 'owner', { broadcastAllowed: boolean(true), adultVerified: boolean(true) });
const followPath = `/chatmiuFollows/${second.localId}/followers/${first.localId}`;
const followWrite = {
  update: { name: root + followPath, fields: {} },
  updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
};
await commit(second.idToken, [followWrite], 403);
await commit(first.idToken, [followWrite]);
await firestore(followPath, { token: second.idToken, expected: 403 });
await firestore(followPath, { token: first.idToken });
const price = {
  update: { name: `${root}/chatmiuGiftPrices/gift_1`, fields: { price: { integerValue: '2' } } },
  updateTransforms: [{ fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME' }],
};
await commit(first.idToken, [price], 403);
await commit(admin.idToken, [price]);
console.log('PASS canlı sohbet ve takip yetkisi, yönetici fiyatları ve atomik hediye harcaması');

const broadcastReport = '/chatmiuBroadcastReports/test-report';
await patch(broadcastReport, first.idToken, { status: string('pending') }, 403);
await patch(broadcastReport, 'owner', { status: string('pending'), description: string('Test') });
await firestore('/chatmiuBroadcastReports', { token: first.idToken, expected: 403 });
await firestore('/chatmiuBroadcastReports', { token: admin.idToken });
const reviewBroadcast = {
  update: { name: root + broadcastReport, fields: {
    status: string('reviewed'), reviewedBy: string(admin.localId),
  } },
  updateMask: { fieldPaths: ['status', 'reviewedBy'] },
  updateTransforms: [{ fieldPath: 'reviewedAt', setToServerValue: 'REQUEST_TIME' }],
};
await commit(first.idToken, [reviewBroadcast], 403);
await commit(admin.idToken, [reviewBroadcast]);
await patch(broadcastReport, admin.idToken, { description: string('Değiştirme') }, 403);
console.log('PASS yayın şikâyeti gizliliği, yönetici incelemesi ve kayıt bütünlüğü');

const { verifyMatch } = await import('./chatmiu-media/test_match.mjs');
for (const path of [
  `/chatmiuMatchPlayers/${first.localId}`,
  `/chatmiuMatches/${randomUUID()}`,
  `/chatmiuCreatorEligibility/${first.localId}`,
]) {
  await firestore(path, { token: first.idToken, expected: 403 });
  await patch(path, first.idToken, { uid: string(first.localId) }, 403);
}
// The match suite starts with accounts that have only self-declared their age.
await firestore(viewerEligibility, {token: 'owner', method: 'DELETE'});
await firestore(hostEligibility, {token: 'owner', method: 'DELETE'});
await verifyMatch(first.localId, second.localId, first.idToken);
console.log('PASS ücretli eşleşme bağlantısı, dakika tahsilatı, 15 saniye duraklama ve tekil test ödemesi');

const adultProfile = `/users/${third.localId}`;
const adultMask = adultProfile + '?updateMask.fieldPaths=declaredAdult&updateMask.fieldPaths=adultDeclaredAt';
await patch(adultMask, third.idToken, {declaredAdult:boolean(false)}, 403);
await patch(adultMask, third.idToken, {declaredAdult:boolean(true)}, 403);
const declaration = {
  update: {name: root + adultProfile, fields:{declaredAdult:boolean(true)}},
  updateMask: {fieldPaths:['declaredAdult']},
  updateTransforms: [{fieldPath:'adultDeclaredAt',setToServerValue:'REQUEST_TIME'}],
};
await commit(second.idToken, [declaration], 403);
await commit(third.idToken, [declaration]);
await patch(adultMask, third.idToken, {}, 403);
await patch(adultProfile + '?updateMask.fieldPaths=bio', third.idToken, {bio:string('Demo')});
assert.equal((await firestore(adultProfile,{token:third.idToken})).fields.declaredAdult.booleanValue,true);
console.log('PASS yaş beyanı sunucu zamanı, hesap sahipliği ve kayıt bütünlüğü');

const decoration = `/chatmiuDecorations/${first.localId}`;
const dailyWrite = (count) => ({
  update: {name: root + decoration, fields: {dailyCount: {integerValue: String(count)}}},
  updateTransforms: [{fieldPath: 'claimedAt', setToServerValue: 'REQUEST_TIME'}],
});
await commit(second.idToken, [dailyWrite(1)], 403);
await commit(first.idToken, [dailyWrite(2)], 403);
await patch(decoration, first.idToken, {
  dailyCount: {integerValue: '1'}, claimedAt: timestamp('2000-01-01T00:00:00Z'),
}, 403);
await commit(first.idToken, [dailyWrite(1)]);
await commit(first.idToken, [dailyWrite(2)], 403);
await firestore(decoration, {token: second.idToken, expected: 403});
const task = {
  update: {name: root + decoration + '/tasks/privacy', fields: {}},
  updateTransforms: [{fieldPath: 'claimedAt', setToServerValue: 'REQUEST_TIME'}],
};
await commit(first.idToken, [task]);
await commit(first.idToken, [task], 403);
await commit(first.idToken, [{
  ...task, update: {...task.update, name: root + decoration + '/tasks/unknown'},
}], 403);
// A new Auth session must see the acknowledged server writes.
const fresh = await auth.signIn(first.email, password);
const persisted = await firestore(decoration, {token: fresh.idToken});
assert.equal(persisted.fields.dailyCount.integerValue, '1');
assert.ok(Number.isFinite(Date.parse(persisted.fields.claimedAt.timestampValue)));
await firestore(decoration + '/tasks/privacy', {token: fresh.idToken});
await firestore(decoration, {expected: 403});
await firestore('/chatmiuDecorations', {token: fresh.idToken, expected: 403});
await firestore(decoration + '/tasks', {token: second.idToken, expected: 403});
await firestore(decoration + '/tasks/privacy', {token: second.idToken, expected: 403});
await firestore(decoration, {token: fresh.idToken, method: 'DELETE', expected: 403});
await firestore(decoration + '/tasks/privacy', {token: fresh.idToken, method: 'DELETE', expected: 403});
await moderate('suspension', true);
await firestore(decoration, {token: fresh.idToken, expected: 403});
await commit(fresh.idToken, [{
  ...task, update: {...task.update, name: root + decoration + '/tasks/profile'},
}], 403);
await moderate('restore', false);

// Seed only the isolated emulator so a missed day need not elapse in real time.
await patch(decoration, 'owner', {
  dailyCount: {integerValue: '1'}, claimedAt: timestamp('2000-01-01T00:00:00Z'),
});
const headers = {
  Authorization: `Bearer ${fresh.idToken}`,
  'Content-Type': 'application/json',
};
const concurrent = await Promise.all([0, 1].map(async () => {
  const response = await fetch(base + ':commit', {
    method: 'POST', headers, body: JSON.stringify({writes: [dailyWrite(2)]}),
  });
  await response.text();
  return response.status;
}));
assert.deepEqual(concurrent.sort(), [200, 403]);
assert.equal((await firestore(decoration, {token: fresh.idToken})).fields.dailyCount.integerValue, '2');
await patch(decoration, 'owner', {
  dailyCount: {integerValue: '6'}, claimedAt: timestamp('2000-01-01T00:00:00Z'),
});
const display = decoration + '/display/profile';
await patch(display, fresh.idToken, {gift: string('aurora')}, 403);
await patch(display, fresh.idToken, {gift: string('day6')});
await patch(display, fresh.idToken, {gift: string('guidelines')}, 403);
await patch(display, fresh.idToken, {gift: string('privacy')});
await firestore(display, {token: second.idToken, expected: 403});
const profileTask = {...task, update: {...task.update, name: root + decoration + '/tasks/profile'}};
await patch(`/users/${first.localId}?updateMask.fieldPaths=bio`, fresh.idToken, {bio: string('   ')});
await commit(fresh.idToken, [profileTask], 403);
await patch(`/users/${first.localId}?updateMask.fieldPaths=bio`, fresh.idToken, {bio: string('Profil testi')});
await commit(fresh.idToken, [profileTask]);
await commit(fresh.idToken, [profileTask], 403);
await commit(fresh.idToken, [dailyWrite(7)]);
await patch(display, fresh.idToken, {gift: string('aurora')});
assert.equal((await firestore(display, {token: (await auth.signIn(first.email, password)).idToken})).fields.gift.stringValue, 'aurora');
await patch(decoration, 'owner', {
  dailyCount: {integerValue: '7'}, claimedAt: timestamp('2000-01-01T00:00:00Z'),
});
await commit(fresh.idToken, [dailyWrite(8)], 403);
console.log('PASS dekoratif ödül kalıcılığı, sahiplik, askı, UTC ve eşzamanlı tekrar engeli');

{
const followPath = '/chatmiuProfileFollows/' + first.localId + ':' + second.localId;
const followWrite = (status) => ({
  update: {name: root + followPath, fields: {
    from: string(first.localId), to: string(second.localId), status: string(status),
  }},
  updateTransforms: [{fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME'}],
});
const statusPath = followPath + '?updateMask.fieldPaths=status';
await patch(`/users/${second.localId}?updateMask.fieldPaths=privacy_private`, second.idToken, {privacy_private: boolean(true)});
await commit(first.idToken, [followWrite('accepted')], 403);
await commit(second.idToken, [followWrite('pending')], 403);
await commit(first.idToken, [followWrite('pending')]);
await commit(first.idToken, [followWrite('pending')], 403);
await firestore('/chatmiuProfileFollows', {token: first.idToken, expected: 403});
await firestore(followPath, {token: third.idToken, expected: 403});
await patch(statusPath, first.idToken, {status: string('accepted')}, 403);
const ownList = await firestore(':runQuery', {token: second.idToken, method: 'POST', body: {
  structuredQuery: {
    from: [{collectionId: 'chatmiuProfileFollows'}],
    where: {fieldFilter: {field: {fieldPath: 'to'}, op: 'EQUAL', value: string(second.localId)}},
  },
}});
assert.equal(ownList[0].document.fields.status.stringValue, 'pending');
await patch(statusPath, second.idToken, {status: string('accepted')});
await firestore(followPath, {token: second.idToken, method: 'DELETE'});
await patch(`/users/${second.localId}?updateMask.fieldPaths=privacy_private`, second.idToken, {privacy_private: boolean(false)});
await commit(first.idToken, [followWrite('accepted')]);
await firestore(followPath, {token: first.idToken, method: 'DELETE'});
const reverseBlock = `/demoChatBlocks/${second.localId}/peers/${first.localId}`;
await patch(reverseBlock, 'owner', {label: string('İzole test')});
await commit(first.idToken, [followWrite('accepted')], 403);
await firestore(reverseBlock, {token: 'owner', method: 'DELETE'});
await moderate('suspension', true);
await commit(first.idToken, [followWrite('accepted')], 403);
await moderate('restore', false);
await commit(first.idToken, [followWrite('accepted')]);
const reverseEdge = '/chatmiuProfileFollows/' + second.localId + ':' + first.localId;
await patch(`/users/${first.localId}?updateMask.fieldPaths=privacy_private`, first.idToken, {privacy_private: boolean(true)});
await commit(second.idToken, [{
  update: {name: root + reverseEdge, fields: {
    from: string(second.localId), to: string(first.localId), status: string('pending'),
  }},
  updateTransforms: [{fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME'}],
}]);
const blockWrite = {update: {name: root + blockPath, fields: {label: string('Sentetik demo')}}};
await commit(first.idToken, [blockWrite], 403);
const cleanup = [
  blockWrite, {delete: root + followPath}, {delete: root + reverseEdge},
];
await commit(second.idToken, cleanup, 403);
await commit(first.idToken, cleanup);
await commit(first.idToken, cleanup);
await firestore(followPath, {token: 'owner', expected: 404});
await firestore(reverseEdge, {token: 'owner', expected: 404});
const remaining = await firestore(':runQuery', {token: second.idToken, method: 'POST', body: {
  structuredQuery: {
    from: [{collectionId: 'chatmiuProfileFollows'}],
    where: {fieldFilter: {field: {fieldPath: 'to'}, op: 'EQUAL', value: string(second.localId)}},
  },
}});
assert.equal(remaining.some(row => row.document), false);
await commit(first.idToken, [followWrite('accepted')], 403);
await firestore(blockPath, {token: first.idToken, method: 'DELETE'});
await firestore(followPath, {token: 'owner', expected: 404});
console.log('PASS profil takibi ve engelde iki yönlü atomik takip ve istek temizliği');

const supportEmail = `support-${randomUUID()}@example.invalid`;
const supportAccount = await auth.signUp(supportEmail, password);
await auth.grantAdmin(supportAccount.localId, { supportAgent: true });
const agent = await auth.signIn(supportEmail, password);
const id = randomId();
const ticket = '/chatmiuSupportTickets/' + id;
const writeEvent = (eventId, actor, kind, body) => ({
  update: {name: root + ticket + '/events/' + eventId, fields: {
    kind: string(kind), body: string(body), actor: string(actor),
  }},
  updateTransforms: [{fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME'}],
});
const firstEvent = randomId();
const header = {
  update: {name: root + ticket, fields: {
    owner: string(first.localId), category: string('technical'), status: string('waiting'),
    lastEvent: string(firstEvent), lastUserEvent: string(firstEvent), staffReadEvent: string(''),
  }},
  updateTransforms: [{fieldPath: 'updatedAt', setToServerValue: 'REQUEST_TIME'}],
};
const firstMessage = writeEvent(firstEvent, first.localId, 'message', 'İzole destek testi');
const config = '/chatmiuSupportConfig/live';
await commit(first.idToken, [header, firstMessage], 403);
await patch(config, admin.idToken, {enabled: boolean(true)}, 403);
await patch(config, 'owner', {enabled: boolean(true)});
await commit(first.idToken, [header], 403);
await commit(first.idToken, [header, firstMessage]);
await firestore(ticket, {token: second.idToken, expected: 403});
await firestore(ticket, {token: admin.idToken, expected: 403});
await firestore(ticket, {token: agent.idToken});
await firestore(ticket + '/events?pageSize=100', {token: second.idToken, expected: 403});
await commit(first.idToken, [writeEvent(randomId(), first.localId, 'message', 'Tek başına mesaj')], 403);
await patch(ticket+'?updateMask.fieldPaths=status', first.idToken, {status: string('resolved')}, 403);
const replyId = randomId();
const reply = writeEvent(replyId, agent.localId, 'message', 'Görevli yanıtı');
const replyHeader = {
  ...header,
  update: {...header.update, fields: {
    ...header.update.fields, lastEvent: string(replyId), status: string('answered'),
    staffReadEvent: string(firstEvent),
  }},
};
await commit(agent.idToken, [replyHeader, reply]);
assert.equal((await firestore(ticket, {token: first.idToken})).fields.status.stringValue, 'answered');
await firestore(ticket + '/events/' + replyId, {method: 'DELETE', token: agent.idToken, expected: 403});
const statusId = randomId();
const close = writeEvent(statusId, agent.localId, 'status', 'resolved');
await commit(agent.idToken, [{
  ...replyHeader, update: {...replyHeader.update, fields: {
    ...replyHeader.update.fields, lastEvent: string(statusId), status: string('resolved'),
  }},
}, close]);
await patch(config, 'owner', {enabled: boolean(false)});
await firestore(ticket, {token: first.idToken, expected: 403});
console.log('PASS destek kapatma anahtarı, rol ayrımı, özel görüşme ve değiştirilemez denetim olayları');
}




