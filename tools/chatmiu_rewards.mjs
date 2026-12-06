import { setTimeout as delay } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const dayMillis = 86400000;
const baseDailyBonus = 20;
function getRewardAmount(dayStr) {
  const dayNum = Number(dayStr);
  const mod = dayNum % 7;
  if (mod === 2 || mod === 4 || mod === 6) {
    return 40; // 20 base + 20 bonus on 2nd, 4th, 6th days
  }
  return baseDailyBonus;
}
const integer = (value) => ({ integerValue: String(value) });
const timestamp = (value) => ({ timestampValue: value });

function emulator(test) {
  const project = test ? 'demo-sohbet-admin-test' : 'demo-sohbet-app';
  const port = test ? 18081 : 8081;
  const root = `projects/${project}/databases/(default)/documents`;
  const base = `http://127.0.0.1:${port}/v1/${root}`;
  async function request(path, body) {
    const response = await fetch(base + path, {
      method: body ? 'POST' : 'GET',
      headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
      redirect: 'error',
      signal: AbortSignal.timeout(8000),
    });
    const result = await response.json();
    if (response.status === 404 && !body) return null;
    if (!response.ok) {
      const error = new Error(result.error?.status ?? `HTTP ${response.status}`);
      error.status = result.error?.status;
      throw error;
    }
    return result;
  }
  return { root, request };
}

export async function processDailyRewards({ test = false } = {}) {
  const { root, request } = emulator(test);
  const queue = await request(':runQuery', { structuredQuery: {
    from: [{ collectionId: 'days', allDescendants: true }],
    where: { unaryFilter: {
      field: { fieldPath: 'processedAt' }, op: 'IS_NULL',
    } },
    limit: 100,
  } });
  let count = 0;
  for (const { document } of queue) {
    if (!document?.name.startsWith(root + '/')) continue;
    const path = document.name.slice(root.length);
    const match = /^\/chatmiuDailyRequests\/([A-Za-z0-9]{1,128})\/days\/([0-9]{1,10})$/.exec(path);
    if (!match) continue;
    const [, uid, day] = match;
    const requestedAt = Date.parse(document.fields.requestedAt?.timestampValue);
    if (String(Math.floor(requestedAt / dayMillis)) !== day) continue;
    const walletPath = `/chatmiuWallets/${uid}`;
    const wallet = await request(walletPath);
    const rewardAmount = getRewardAmount(day);
    const balance = Number(wallet?.fields.bonus?.integerValue ?? 0);
    const currentTickets = Number(wallet?.fields.tickets?.integerValue ?? 0);
    const newTickets = currentTickets + 3;
    if (!Number.isSafeInteger(balance) || balance < 0 ||
        !Number.isSafeInteger(balance + rewardAmount)) continue;
    const time = timestamp(new Date().toISOString());
    try {
      await request(':commit', { writes: [
        {
          update: { name: document.name, fields: { processedAt: time } },
          updateMask: { fieldPaths: ['processedAt'] },
          currentDocument: { updateTime: document.updateTime },
        },
        {
          update: { name: root + walletPath, fields: wallet
            ? { bonus: integer(balance + rewardAmount), tickets: integer(newTickets) }
            : { bonus: integer(rewardAmount), purchased: integer(0), tickets: integer(newTickets) } },
          ...(wallet ? { updateMask: { fieldPaths: ['bonus', 'tickets'] } } : {}),
          currentDocument: wallet ? { updateTime: wallet.updateTime } : { exists: false },
        },
        {
          update: { name: `${root}${walletPath}/ledger/reward_${day}`, fields: {
            kind: { stringValue: 'dailyReward' }, amount: integer(rewardAmount), createdAt: time,
          } },
          currentDocument: { exists: false },
        },
      ] });
      count++;
    } catch (error) {
      if (!['ABORTED', 'FAILED_PRECONDITION', 'ALREADY_EXISTS', 'NOT_FOUND'].includes(error.status)) {
        throw error;
      }
    }
  }
  return count;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const watch = process.argv.includes('--watch');
  do {
    try {
      const count = await processDailyRewards();
      if (count || !watch) console.log(`İşlenen günlük ödül: ${count}`);
    } catch (error) {
      console.error('Yerel ödül işleyicisi:', error.message);
      if (!watch) process.exitCode = 1;
    }
    if (watch) await delay(2000);
  } while (watch);
}
