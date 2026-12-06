# Kalıcı HTTPS dağıtımı

Firebase Functions v2 giriş noktası functions.mjs içindeki chatmiuMatch işlevidir. Node 22 ve europe-west3 kullanır. Android'in Firebase ID token'ı mevcut HTTPS işleyicisinde doğrulanır. LiveKit anahtarları Secret Manager'da kalır. Uygulama yalnızca dağıtım çıktısındaki doğrulanmış HTTPS adresini CHATMIU_MATCH_URL olarak alır. Spark üzerinde üretim Functions dağıtımı yapılamaz.

Yetkili yetişkin proje yöneticisi faturalandırma ve güvenlik incelemesinden sonra Cloud Console'da işlevin çalışma kimliğini, gerekli IAM izinlerini ve Secret Manager bağlarını doğrular. Dağıtımdan sonra Functions ekranındaki gerçek adresi Android Studio'da Chatmiu Android Cloud çalıştırma yapılandırmasına ekler. Emülatör ayarları ayrı kalır. Eski Quick Tunnel adresi kullanılmaz.

Yaş ve hesap uygunluğu kontrolleri korunur. Oda temizleme mekanizması ve erişim iptali izole olarak doğrulanana kadar görüntülü pilot kapalı kalır. CHATMIU_ROOM_SWEEPER_READY işareti kendi başına çalışan bir oda temizleyicisi oluşturmaz.

Google Play tarafında mevcut kod abonelik durumunu okur. Yayından önce Play Console ürünleri ve sunucu OAuth yetkileri, Android satın alma akışı, tekil jeton kredisi, tüketim/onay ve iade bildirimleri ayrıca tamamlanmalıdır. Test satın alması üretim bakiyesine yazılmamalıdır.

## Firebase Spark ile Render hazırlığı

Depo kökündeki `render.yaml`, mevcut Node.js Docker imajını Frankfurt bölgesinde ve sadece sağlık kontrolü modunda çalıştırmak için hazırlanmıştır. Bu yol Cloud Functions dağıtımı gerektirmez. Render hizmetine ait gerçek HTTPS adresi oluştuğunda ilk kontrol `GET /healthz` isteğidir. HTTP 200 yalnızca sunucu sürecinin hazır olduğunu gösterir. Kapalı hazırlık modunda eşleşme, sohbet açma ve token uçları HTTP 503 döndürür.

Yönetici onayından sonra Firebase sunucu kimliği ve LiveKit ayarları yalnızca çalışma ortamına tanımlanır. Firebase Admin SDK için `GOOGLE_APPLICATION_CREDENTIALS`, çalışma anında erişilebilen gizli dosyanın yolunu gösterir. LiveKit adresleri `CHATMIU_LIVEKIT_API_URL` ve `CHATMIU_LIVEKIT_URL`, sunucu anahtarları `CHATMIU_VIDEO_KEY` ve `CHATMIU_VIDEO_SECRET` değişkenlerinden okunur. Anahtarlar imaja veya Android yapılandırmasına eklenmez. Yetkili izole uç doğrulamasından sonra Android Cloud yapılandırmasına yalnızca doğrulanmış HTTPS adresi `CHATMIU_MATCH_URL` olarak yazılır. Render Free, boşta uyuduğu için kesintisiz görüşme hizmeti olarak kabul edilmemelidir.

### İlk Render dağıtımı ve Android yayın imzası

Render Dashboard'da **New > Blueprint** altında bu deponun `render.yaml` dosyasını içeren dalı bağlayın. Frankfurt ve Free ayarlarını doğrulayıp Blueprint'i dağıtın. Sağlık kontrolü tamamlanınca servis ekranındaki HTTPS adresini alın. Hazırlık servisini ortak kullanıcı trafiğine bağlamadan önce oda temizliğini ve erişim iptalini izole ortamda doğrulayın.

Android yayın imzası için mevcut uygulamaya ait yükleme anahtarını kullanın. `android/key.properties` içinde `storeFile`, `storePassword`, `keyAlias` ve `keyPassword` tanımlanır. `storeFile` mutlak yol veya `android/` dizinine göre göreli yoldur. Bu dosya ve anahtar depoya eklenmez. İmza dosyası yoksa yerel AAB derlenebilir ancak paket imzasız olarak çıkar. Google Play'e yüklemeden önce yayın imzasıyla yeniden derleyin.

- [Render Blueprint](https://render.com/docs/blueprint-spec)
- [Flutter Android yayın imzası](https://docs.flutter.dev/deployment/android#sign-the-app)
- [Render Docker sırları](https://render.com/docs/docker-secrets)
- [Firebase fiyatları](https://firebase.google.com/pricing)
- [Google Play Billing hazırlığı](https://developer.android.com/google/play/billing/getting-ready)
