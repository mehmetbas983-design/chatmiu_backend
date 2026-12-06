const categories = new Set(['chat', 'music', 'games', 'other']);

export function broadcastDetails({ title, category } = {}) {
  if (typeof title !== 'string' || !categories.has(category)) return null;
  const clean = title.trim();
  if (!clean || clean.length > 80 || /[\p{Cc}\p{Cf}]/u.test(clean)) return null;
  return { title: clean, category };
}

export async function activeViewers(participants, hostUid, permitted) {
  const viewers = new Set();
  for (const { identity, state } of participants) {
    if (state !== 2 || typeof identity !== 'string' || identity === hostUid ||
        !/^[A-Za-z0-9]{1,128}$/.test(identity) || viewers.has(identity)) continue;
    if (await permitted(identity)) viewers.add(identity);
  }
  return viewers.size;
}

export function isolatedMedia(api, client) {
  const loopback = ['localhost', '127.0.0.1', '[::1]'];
  return ['http:', 'https:'].includes(api.protocol) && loopback.includes(api.hostname) &&
    ['ws:', 'wss:'].includes(client.protocol) && loopback.includes(client.hostname) &&
    !api.username && !api.password && !client.username && !client.password;
}
