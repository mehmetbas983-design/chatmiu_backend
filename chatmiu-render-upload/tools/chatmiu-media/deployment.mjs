export function secureOrigin(value, scheme) {
  try {
    const url = new URL(value);
    if (url.protocol !== scheme + ':' || !url.hostname || url.username || url.password ||
        url.pathname !== '/' || url.search || url.hash ||
        ['localhost','127.0.0.1','[::1]','0.0.0.0','10.0.2.2'].includes(url.hostname)) return null;
    return url.origin;
  } catch {
    return null;
  }
}

export function matchDeployment(env, isolated = false) {
  const mode = env.CHATMIU_ENV || 'local';
  if (mode === 'local') return {
    cloud:false, projectId:isolated ? 'demo-sohbet-admin-test' : 'demo-sohbet-app',
  };
  if (mode !== 'cloud' || isolated) throw Error('Geçersiz Chatmiu ortamı.');
  const projectId = env.CHATMIU_FIREBASE_PROJECT_ID;
  if (!/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId ?? '') || projectId.startsWith('demo-') ||
      env.FIREBASE_AUTH_EMULATOR_HOST || env.FIRESTORE_EMULATOR_HOST) {
    throw Error('Bulut yapılandırması geçersiz veya emülatör değişkeni etkin.');
  }
  const webOrigin = secureOrigin(env.CHATMIU_WEB_ORIGIN,'https');
  if (env.CHATMIU_WEB_ORIGIN != null && !webOrigin) {
    throw Error('CHATMIU_WEB_ORIGIN güvenli bir HTTPS kaynağı olmalı.');
  }
  const bind = env.CHATMIU_HTTP_BIND ?? 'loopback';
  if (bind !== 'loopback' && bind !== 'managed') throw Error('Geçersiz HTTP dinleme modu.');
  const port = bind === 'managed' ? Number(env.PORT) : 8781;
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw Error('Yönetilen HTTP dinleme modu geçerli bir PORT gerektirir.');
  }
  const host = bind === 'managed' ? '0.0.0.0' : '127.0.0.1';
  const readinessOnly = env.CHATMIU_READINESS_ONLY === 'true';
  const pilot = env.CHATMIU_CLOUD_MATCH === 'pilot';
  if (readinessOnly && (pilot || bind !== 'managed')) {
    throw Error('Kapalı hazırlık modu, pilot kapalıyken yönetilen dinleme gerektirir.');
  }
  const testPair = env.CHATMIU_MATCH_TEST_PAIR?.split(',').map(uid => uid.trim());
  const managedTest = env.CHATMIU_MANAGED_MATCH_TEST === 'true';
  if (pilot && bind !== 'loopback' && !managedTest) {
    throw Error('Pilot modu yalnızca loopback veya yönetilen test modunda çalışabilir.');
  }
  if (managedTest && (bind !== 'managed' || !pilot || !testPair)) {
    throw Error('Yönetilen kapalı test için pilot ve iki test hesabı gerekir.');
  }
  if (testPair && (!pilot || (bind !== 'loopback' && !managedTest) ||
      testPair.length !== 2 || new Set(testPair).size !== 2 ||
      testPair.some(uid => !/^[A-Za-z0-9]{1,128}$/.test(uid)))) {
    throw Error('İzole görüşme pilotu iki farklı UID ve izinli bir dinleme modu gerektirir.');
  }
  const address = secureOrigin(env.CHATMIU_LIVEKIT_API_URL,'https');
  const signal = secureOrigin(env.CHATMIU_LIVEKIT_URL,'wss');
  if (pilot && (!address || !signal || new URL(address).host !== new URL(signal).host ||
      !env.CHATMIU_VIDEO_KEY || !env.CHATMIU_VIDEO_SECRET)) {
    throw Error('Bulut pilotu için aynı LiveKit sunucusunun HTTPS ve WSS adresleri ile sunucu anahtarları gerekir.');
  }
  return {cloud:true,projectId,webOrigin,pilot,address,signal,host,port,testPair,readinessOnly};
}
