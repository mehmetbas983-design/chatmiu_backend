# Chatmiu mesaj bildirim servisi

Bu servis ayrı bir Node.js web servisi olarak çalışır. Keşfet, sohbet ücreti ve eşleşme işlemlerine bağlı değildir.

- Servisin çalışma dizini `tools/chatmiu-push`, başlatma komutu `npm start`, sağlık yolu `/healthz`.
- Sunucuda `CHATMIU_FIREBASE_PROJECT_ID=chatmiu` ayarlanır. Sunucuya Firebase Auth doğrulama, Firestore erişimi ve FCM gönderimi yapabilen bir servis kimliği sağlanır. Kimlik bilgisi yalnızca barındırma ortamında saklanır.
- Canlıya alınan servis için alan adı doğrulanıp uygulamada yalnızca o adres yetkilendirildikten sonra Android bağlantısı eklenir. Cihaz kaydı ve mesaj bildirimi istekleri bu doğrulanmış adrese gider.
- Canlı doğrulamada cihazlar güncel APK ile oturum açar. Alıcı uygulamayı arka plana alır, gönderen mesaj gönderir. Bildirim alıcıya ulaşıp açıldığında Sohbet sekmesine götürür.

## Sohbet aramaları

- Yalnızca `chatmiu-push` hizmetinde `CHATMIU_CHAT_LIVEKIT_URL`, `CHATMIU_CHAT_LIVEKIT_API_KEY` ve `CHATMIU_CHAT_LIVEKIT_API_SECRET` tanımlanır. Sohbet aramaları için ayrı LiveKit projesi kullanılır.
- `POST /chat-calls` kimlik doğrulaması gerektirir. Sunucu sohbet üyeliğini, engelleri, askıya alma durumunu ve davet başlatırken 10 mesaj sınırını denetler. Arama durumunu ve kullanıcı başına etkin arama kaydını yalnızca sunucu yazar.
- Alıcı arka planda bir Android bildirimi alır ve bildirime dokunarak kabul veya ret ekranına geçer. Bildirim izni kapalıysa Android bildirimi göstermez.
- Render'da bağımlılık kurulumu `npm install`, başlatma `npm start`. Sunucu dağıtımından sonra güncellenmiş Android sürümü dağıtılır.
