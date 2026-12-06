import { pathToFileURL } from 'node:url';

const demoProject = 'demo-sohbet-app';
const testProject = 'demo-sohbet-admin-test';

export function localAuth(project) {
  const port = { [demoProject]: 9099, [testProject]: 19099 }[project];
  if (!port) throw new Error('Yalnızca yerel demo projeleri kullanılabilir.');

  async function account(method, fields, { privileged = false } = {}) {
    const host = `http://127.0.0.1:${port}`;
    const path = privileged
      ? `/identitytoolkit.googleapis.com/v1/projects/${project}/accounts:${method}`
      : `/identitytoolkit.googleapis.com/v1/accounts:${method}?key=demo-api-key`;
    const response = await fetch(host + path, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(privileged ? { Authorization: 'Bearer owner' } : {}),
      },
      body: JSON.stringify(fields),
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error?.message ?? `Auth ${response.status}`);
    return data;
  }

  return {
    signUp: (email, password) => account('signUp', { email, password, returnSecureToken: true }),
    signIn: (email, password) =>
      account('signInWithPassword', { email, password, returnSecureToken: true }),
    lookupExisting: (emails) => account('lookup', { email: emails }, { privileged: true }),
    grantAdmin: (uid, { supportAgent = false } = {}) => account('update', {
      localId: uid,
      customAttributes: JSON.stringify(supportAgent ? { admin: true, supportAgent: true } : { admin: true }),
    }, { privileged: true }),
  };
}

async function createDemoAdmin() {
  const email = process.argv[2];
  const password = process.env.SOHBET_DEMO_ADMIN_PASSWORD;
  if (!email?.endsWith('@example.invalid') || !password || password.length < 12) {
    throw new Error('Yeni bir @example.invalid adresi ve en az 12 karakterli demo şifresi girin.');
  }
  const auth = localAuth(demoProject);
  const account = await auth.signUp(email, password);
  await auth.grantAdmin(account.localId);
  console.log('Yerel demo yönetici hesabı oluşturuldu.');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  createDemoAdmin().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
