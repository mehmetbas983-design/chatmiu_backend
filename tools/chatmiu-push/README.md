# Chatmiu mesaj bildirim servisi

Bu servis ayrı bir Node.js web servisi olarak çalışır. Keşfet, sohbet ücreti ve eşleşme işlemlerine bağlı değildir.

- Servisin çalışma dizini `tools/chatmiu-push`, başlatma komutu `npm start`, sağlık yolu `/healthz`.
- Sunucuda `CHATMIU_FIREBASE_PROJECT_ID=chatmiu` ayarlanır. Sunucuya Firebase Auth doğrulama, Firestore erişimi ve FCM gönderimi yapabilen bir servis kimliği sağlanır. Kimlik bilgisi yalnızca barındırma ortamında saklanır.
- Canlıya alınan servis için alan adı doğrulanıp uygulamada yalnızca o adres yetkilendirildikten sonra Android bağlantısı eklenir. Cihaz kaydı ve mesaj bildirimi istekleri bu doğrulanmış adrese gider.
- Canlı doğrulamada cihazlar güncel APK ile oturum açar. Alıcı uygulamayı arka plana alır, gönderen mesaj gönderir. Bildirim alıcıya ulaşıp açıldığında Sohbet sekmesine götürür.
