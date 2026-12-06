import { pathToFileURL } from 'node:url';

import { localAuth } from './demo_admin_auth.mjs';

const ports = new Map([
  ['demo-sohbet-app', 8081],
  ['demo-sohbet-admin-test', 18081],
]);

export async function grantExistingDemoChatAccess(project, addresses) {
  const port = ports.get(project);
  if (!port) throw new Error('Yalnızca yerel demo projelerine izin verilir.');

  const emails = [...new Set(addresses.map((address) => address.trim().toLowerCase()))];
  if (emails.length === 0 || emails.some((email) => !/^[^@\s]+@[^@\s]+$/.test(email))) {
    throw new Error('Yetkilendirilecek mevcut test hesaplarının e-posta adreslerini girin.');
  }

  const result = await localAuth(project).lookupExisting(emails);
  const accounts = new Map((result.users ?? []).map((account) => [
    account.email?.toLowerCase(),
    account,
  ]));
  const root = `projects/${project}/databases/(default)/documents`;
  const writes = emails.map((email) => {
    const account = accounts.get(email);
    if (!account || !/^[a-zA-Z0-9]{1,128}$/.test(account.localId)) {
      throw new Error(`Yerel test hesabı bulunamadı: ${email}`);
    }
    const claims = JSON.parse(account.customAttributes ?? '{}');
    if (account.disabled || claims.admin === true) {
      throw new Error(`Etkin bir normal test hesabı seçin: ${email}`);
    }
    return {
      update: { name: `${root}/demoChatAccess/${account.localId}`, fields: {} },
    };
  });

  const response = await fetch(`http://127.0.0.1:${port}/v1/${root}:commit`, {
    method: 'POST',
    headers: {
      Authorization: 'Bearer owner',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ writes }),
  });
  if (!response.ok) {
    const data = await response.json();
    throw new Error(data.error?.message ?? `Firestore ${response.status}`);
  }
  return writes.length;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  grantExistingDemoChatAccess('demo-sohbet-app', process.argv.slice(2))
    .then((count) => console.log(`${count} mevcut yerel test hesabı yetkilendirildi.`))
    .catch((error) => {
      console.error(error.message);
      process.exitCode = 1;
    });
}
