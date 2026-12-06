import {spawn} from 'node:child_process';
import {randomBytes} from 'node:crypto';
import {createServer} from 'node:net';
import {fileURLToPath} from 'node:url';
import {RoomServiceClient} from 'livekit-server-sdk';

const host = '127.0.0.1';
const children = [];
const key = randomBytes(16).toString('hex');
const secret = randomBytes(32).toString('hex');

async function available(port) {
  const socket = createServer();
  await new Promise((resolve,reject) => {
    socket.once('error', reject);
    socket.listen(port, host, resolve);
  });
  await new Promise(resolve => socket.close(resolve));
}

function launch(program, args, extra, stdio = 'inherit') {
  const child = spawn(program, args, {env:{...process.env,...extra},stdio});
  children.push(child);
  child.once('error', () => process.exit(1));
  child.once('exit', () => process.exit(1));
}

process.on('exit', () => children.forEach(child => child.kill()));
for (const event of ['SIGINT','SIGTERM']) process.on(event, () => process.exit(0));

await available(8781);
await available(7894);
const executable = fileURLToPath(new URL('../../build/chatmiu-livekit-1.13.11/livekit-server.exe',import.meta.url));
launch(executable, ['--dev','--bind',host,'--node-ip',host], {
  LIVEKIT_KEYS: key + ': ' + secret,
  LIVEKIT_CONFIG: [
    'port: 7894', 'rtc:', '  tcp_port: 0', '  udp_port: 7896',
    '  use_external_ip: false', '  enable_loopback_candidate: true',
    '  ips:', '    includes: [127.0.0.1/32]',
    'room:', '  auto_create: false', 'turn:', '  enabled: false',
  ].join('\n'),
}, 'ignore');
const rtc = new RoomServiceClient('http://127.0.0.1:7894',key,secret);
let ready = false;
for (let elapsed = 0; elapsed < 25 && !ready; elapsed++) {
  try {
    await rtc.listRooms();
    ready = true;
  } catch {
    await new Promise(resolve => setTimeout(resolve, 250));
  }
}
if (!ready) throw Error('Yerel özel oda sunucusu başlatılamadı.');
launch(process.execPath, [fileURLToPath(new URL('./match_server.mjs',import.meta.url))],
  {CHATMIU_VIDEO_KEY:key,CHATMIU_VIDEO_SECRET:secret});
