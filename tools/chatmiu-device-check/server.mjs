import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../chatmiu-media/package.json', import.meta.url));
const { AccessToken, RoomServiceClient, TrackSource } = require('livekit-server-sdk');
const host = 'chatmiu-of30v8bj.livekit.cloud';
const local = process.argv.includes('--local');
const api = local ? 'http://127.0.0.1:17880' : `https://${host}`;
const signal = local ? 'ws://127.0.0.1:17880' : `wss://${host}`;
const key = local ? 'devkey' : process.env.CHATMIU_VIDEO_KEY;
const secret = local ? 'secret' : process.env.CHATMIU_VIDEO_SECRET;
const connectSources = local ? signal : `${api} ${signal} https://*.livekit.cloud wss://*.livekit.cloud`;
const port = 8790;
const lifetime = 10 * 60_000;
const hash = value => createHash('sha256').update(value).digest('hex');

async function start() {
  if (!key || !secret) throw new Error('Bu terminalde mevcut LiveKit sunucu anahtarları gerekli.');
  const page = await readFile(new URL('./index.html', import.meta.url));
  const rtc = new RoomServiceClient(api, key, secret, { requestTimeout: 8 });
  const room = `device-check-${randomUUID()}`;
  const codes = new Map();
  const invites = (local ? ['Emülatör', 'Fiziksel telefon'] : ['OPPO', 'Redmi']).map((label, index) => {
    const code = randomBytes(16).toString('hex');
    codes.set(hash(code), `device-${index + 1}`);
    return { label, code };
  });
  const nonce = randomBytes(18).toString('base64');
  const servedPage = page.toString().replaceAll('__SCRIPT_NONCE__', nonce);
  let expires = 0;
  let shutdown;
  const server = createServer(async (req, res) => {
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('Referrer-Policy', 'no-referrer');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Permissions-Policy', 'camera=(self), microphone=(self)');
    res.setHeader('Content-Security-Policy',
      `default-src 'none'; script-src 'nonce-${nonce}' https://cdn.jsdelivr.net; style-src 'unsafe-inline'; connect-src ${connectSources} 'self'; media-src blob: 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'`);
    const json = (status, value) => {
      res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify(value));
    };
    if (req.method === 'GET' && req.url === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end(servedPage);
    }
    if (req.method !== 'POST' || req.url !== '/join') return json(404, {});
    if (Date.now() >= expires) return json(410, {});
    if (req.headers['sec-fetch-site'] === 'cross-site' ||
        req.headers['content-type'] !== 'application/json') return json(403, {});
    try {
      let bytes = 0;
      const chunks = [];
      for await (const chunk of req) {
        bytes += chunk.length;
        if (bytes > 256) return json(413, {});
        chunks.push(chunk);
      }
      const { code } = JSON.parse(Buffer.concat(chunks).toString('utf8'));
      if (typeof code !== 'string' || !/^[0-9a-f]{32}$/.test(code)) return json(403, {});
      const digest = hash(code);
      const identity = codes.get(digest);
      const remaining = Math.floor((expires - Date.now()) / 1000);
      if (!identity || remaining < 1) return json(403, {});
      codes.delete(digest);
      const token = new AccessToken(key, secret, { identity, ttl: Math.min(90, remaining) });
      token.addGrant({
        roomJoin: true, room, canPublish: true, canSubscribe: true, canPublishData: false,
        canPublishSources: [TrackSource.CAMERA, TrackSource.MICROPHONE],
      });
      return json(200, { url: signal, token: await token.toJwt() });
    } catch {
      if (!res.headersSent) json(400, {});
    }
  });
  server.requestTimeout = 5000;
  server.headersTimeout = 5000;

  await rtc.createRoom({ name: room, maxParticipants: 2, emptyTimeout: 600, departureTimeout: 15 })
    .catch(() => { throw new Error('LiveKit test odası oluşturulamadı. Anahtarları ve ağı kontrol edin.'); });
  expires = Date.now() + lifetime;

  const close = async () => {
    if (!expires) return;
    expires = 0;
    codes.clear();
    clearTimeout(shutdown);
    server.close();
    try {
      await rtc.deleteRoom(room);
    } catch {
      console.error('LiveKit test odasının kapandığı doğrulanamadı.');
    }
  };
  process.once('SIGINT', () => { void close(); });
  process.once('SIGTERM', () => { void close(); });
  server.once('error', () => {
    console.error('8790 portunda cihaz testi başlatılamadı.');
    process.exitCode = 1;
    void close();
  });
  server.listen(port, '127.0.0.1', () => {
    console.log('Cihaz testi 127.0.0.1:8790 üzerinde hazır. Kodlar tek kullanımlık ve oda 10 dakika açık.');
    for (const { label, code } of invites) console.log(`${label}: ${code}`);
    shutdown = setTimeout(close, lifetime);
  });
}

start().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
