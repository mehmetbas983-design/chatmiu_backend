# sohbet_app

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Yerel yönetici paneli

Uygulamanın mevcut `demo-sohbet-app` Auth ve Firestore emülatörlerini güncel
`firestore.rules` dosyasıyla başlatın. Çalışan eski bir emülatör oturumu varsa
güncel kuralların yüklendiğini kontrol edin. Normal Flutter giriş ekranındaki
**Yönetici Girişi** bağlantısı ayrı bir oturum açar.

### Windows PowerShell ile demo yönetici hesabı oluşturma

Yerel Auth emülatörü `127.0.0.1:9099` üzerinde çalışırken proje kökünde
aşağıdaki bloğu çalıştırın. Daha önce kullanılmamış bir `@example.invalid`
adresini ve kendi belirlediğiniz en az 12 karakterlik demo şifresini girin.
PowerShell şifreyi gizli olarak alır. Betiğe aktarılan geçici ortam
değişkeni işlem sonunda temizlenir.

```powershell
$demoAdminEmail = (Read-Host 'Yeni demo yönetici e-postası (örnek admin@example.invalid)').Trim()
$demoAdminPassword = Read-Host 'En az 12 karakterli demo yönetici şifreniz' -AsSecureString

try {
    $env:SOHBET_DEMO_ADMIN_PASSWORD = [System.Net.NetworkCredential]::new(
        '', $demoAdminPassword
    ).Password
    node .\tools\demo_admin_auth.mjs $demoAdminEmail
    if ($LASTEXITCODE -ne 0) {
        throw 'Yerel demo yönetici hesabı oluşturulamadı.'
    }
} finally {
    Remove-Item Env:\SOHBET_DEMO_ADMIN_PASSWORD -ErrorAction SilentlyContinue
    $demoAdminPassword.Dispose()
}
```

Hesap oluşturulduktan sonra uygulamadaki **Yönetici Girişi** ekranında aynı
e-posta adresini ve şifreyi kullanın.

Komut yalnızca yerel Auth emülatöründe yeni bir `@example.invalid` hesabı
oluşturur ve hesaba `admin` özel iddiası ekler. Yönetici hesabı uygulamanın
standart kayıt formuyla oluşturulmaz. Toplam kullanıcı sayısı `users`
koleksiyonundaki demo profillerini gösterir. Askıya alma uygulama erişimini
ve ilgili hesabın profil okumalarını ve yazmalarını kısıtlar.

Yetki ve denetim kaydı testleri, normal emülatör portlarından ayrı bir
emülatör oturumunda sentetik hesaplar kullanır.

```powershell
npx -y firebase-tools@latest emulators:exec --config firebase.admin-test.json --project demo-sohbet-admin-test --only auth,firestore "node tools/test_admin_rules.mjs"
flutter analyze
flutter test
```

## Canlı test sohbetleri

Yerel Auth ve Firestore emülatörleri çalışırken operatör yalnızca açıkça
seçtiği mevcut normal test hesaplarına erişim verir. Komut e-posta
adreslerini yerel Auth üzerinden mevcut UID’lere çözümler ve Firestore’a
erişim kaydı ekler. Hesap oluşturmaz veya şifre değiştirmez.

```powershell
node .\tools\grant_demo_chat_access.mjs test2@example.com test3@example.com test123@example.com
```

Yetkilendirilmiş her hesapta **Sohbetler → Canlı Test Sohbetleri → Test
Sohbetlerine Katıl** yolunu izleyin. Katılım, hesabın kullanıcı adını diğer
yetkili demo hesaplarına gösterir. E-posta uzantısı ve yeni hesap oluşturmak
tek başına erişim vermez.

Mesaj geçmişi ve okundu bilgisi Firestore emülatöründe saklanır. Okundu
bilgisinin gönderilmesi için alıcının **Gizlilik → Okundu Bilgisi**
tercihini açması gerekir. Demo hesabını engellemek için sohbet başlığındaki
**Engelle** düğmesini kullanın.
Engeller **Hesabım → Engellenen Kullanıcılar** ekranından kaldırılır.
Deniz, Ece ve Mert ile yapılan örnek sohbetler mevcut demo ekranlarında kalır.

Çevrim içi görünmek için **Hesabım → Gizlilik → Çevrimiçi Durumumu Göster**
seçeneğini açın. Canlı test sohbetlerinde yeşil nokta aktif oturumu, gri
nokta çevrim dışı durumu gösterir. Paylaşımı gizlenen veya aranızda engel
bulunan hesaplarda nokta gösterilmez. Chrome penceresi odak kaybetse de
açık sekme sunucu sinyali göndermeye devam eder. Mobil uygulama arka plana
alınırken kayıt temizlenir. Ani kapanma veya bağlantı kesilmesinde durum son
sunucu sinyalinden yaklaşık 75 saniye sonra çevrim dışına döner.

Yukarıdaki ayrı emülatör komutu, yönetici kurallarıyla birlikte sohbet
katılımcısı erişimini, açık hesap yetkisini, zaman damgalarını, okundu
bilgisini ve engelleme kurallarını da sınar.

## Chatmiu Keşfet ve canlı yayın

Keşfet ve Eşleşme aynı Firestore cüzdanını kullanır. Günlük ödül UTC takvim günü
başına 5 bonus coindir. Ödül işçisi ve medya servisi yalnızca yerel Firebase
emülatörlerine bağlanır.

### Yerel geliştirme

1. Mevcut `demo-sohbet-app` Auth (9099) ve Firestore (8081) emülatörlerini
   güncel kurallarla ve kendi mevcut veri yükleme yönteminizle açın.
2. Proje kökünde `node tools/chatmiu_rewards.mjs --watch` komutunu çalıştırın.
3. `npm.cmd --prefix tools/chatmiu-media ci` ile medya servisi bağımlılıklarını kurun.
   Güvenlik testleri de aynı dizindeki Firebase Admin bağımlılığını kullanır.
4. LiveKit sunucusunu kurun. PowerShell oturumunda şu değişkenleri gerçek
   sunucu yapılandırmanızdan ayarlayın.

   | Değişken | Değer |
   | --- | --- |
   | `LIVEKIT_API_URL` | Yerel servisten ulaşılabilen LiveKit HTTP(S) API adresi |
   | `LIVEKIT_CLIENT_URL` | Flutter istemcisinden ulaşılabilen LiveKit WS(S) adresi |
   | `LIVEKIT_API_KEY` | LiveKit sunucunuzda tanımlı API anahtarı |
   | `LIVEKIT_API_SECRET` | Aynı anahtarın sunucu sırrı |

5. `node tools/chatmiu-media/server.mjs` komutuyla medya servisini açın.
   Chrome için Flutter'a `--dart-define=CHATMIU_MEDIA_URL=http://127.0.0.1:8780`,
   Android emülatörü için `--dart-define=CHATMIU_MEDIA_URL=http://10.0.2.2:8780`
   verin. LiveKit adresinin de seçtiğiniz istemciden erişilebilir olması gerekir.
6. Yayın açma yetkisi güvenilir bir yayıncı doğrulama işlemi sonrasında
   `chatmiuCreatorEligibility/{uid}` kaydından okunur. Sunucu `adultVerified`,
   `broadcastAllowed`, `hostName` ve iki harfli `countryCode` alanlarını
   denetler. `photoUrl` isteğe bağlı onaylı HTTPS görselidir. İstemcilerin
   uygunluk kayıtlarına yazma yetkisi yoktur.

İzleyici sayısı, LiveKit'e medya bağlantısı kurulmuş izleyicilerden üretilir.
Oturum bilgileri ve LiveKit sırları sunucuda tutulur. Yerel Firebase emülatör
kimlik doğrulaması üretim ortamı için kullanılmamalıdır.

### Ödeme ve kazanç

Coin satın alma ve nakit çekme kapalıdır. Yönetici gelir dağılımı ayarı bir
politika kaydıdır. Hediye harcaması coin defterine işlenir. Bonus ve satın
alınmış coin ayrı sütunlarda tutulur ve bonuslar para kazancı doğurmaz.

Ödeme açılmadan önce mağaza ürünleri, sağlayıcı doğrulaması, imzalı bildirimler,
iade ve ters ibraz işlemleri, para birimi ve maliyet defteri, yetişkin yayıncı
uygunluk doğrulaması ve ödeme sağlayıcısı entegrasyonu tamamlanmalıdır.

### Yerel eşleşme ve test ödemesi

Mevcut Auth ve Firestore emülatörleri çalışırken proje kökünde
`node tools/chatmiu-media/match_server.mjs` komutunu çalıştırın. Gerekirse önce
`npm.cmd --prefix tools/chatmiu-media ci` ile bağımlılıkları kurun. Bu servis
yalnızca loopback adresinde (8781) dinler ve LiveKit yapılandırması gerektirmez.
Konsolda `Yerel eşleşme ve test ödeme servisi: 8781` göründükten sonra test
ödemesini deneyin. Firebase emülatörlerinin açık olması bu servisi başlatmaz.

İki ayrı yerel test hesabı eşleştiğinde yazılı görüşme başlar. Ülke araması,
karşı tarafın sunucuya kayıtlı ülkesini hedefler. Yerel demo hesaplarında ülke
atanmamışsa Türkiye kullanılır. Ülke kodu `chatmiuCreatorEligibility/{uid}`
kaydındaki `countryCode` alanından okunur. Türkiye hedefi 5 coin, diğer
ülke hedefleri 15 coindir. Örneğin Türkiye hesabı Almanya’yı, Almanya hesabı
Türkiye’yi seçtiğinde birbirleriyle eşleşebilirler. Paket fiyatları
simülasyon içindir. Test ödemesi onaylandığında yerel ortak cüzdana coin eklenir.

### Yerel bire bir görüntülü görüşme

`node tools/chatmiu-media/start_match_video_local.mjs` komutu ayrı bir yerel
LiveKit örneği (7894 TCP, 7896 UDP) ve eşleşme servisini (8781 TCP) başlatır.
Standart eşleşme servisi 8781'i kullanıyorsa önce onun oturumunu kapatın.
Araç, daha önce indirilen LiveKit 1.13.11 Windows ikilisini `build` altında
bekler. Görüntülü görüşme için yalnızca bu yerel başlatıcıyı kullanın. Oda
otomatik oluşturma kapalıdır ve sunucu her çalıştırmada geçici anahtar üretir.

İki yerel Chrome oturumunda `--allow-loopback-in-peer-connection` seçeneğiyle
test başlatın. Her iki hesabın `demoChatAccess` izni ve kullanıcı profilinde
18+ beyanı (`declaredAdult`) gerekir. Beyan bir kimlik doğrulaması değildir.
Canlı yayın açma yetkisinin doğrulama koşulları ayrı kalır. Eşleşme ekranında iki hesap
da **Yerel görüntülü görüşme seç** seçeneğini etkinleştirir. Kamera ve
mikrofon katılımcı açana kadar kapalıdır.

## Bulut hazırlığı ve kapalı pilot

Yerel emülatör varsayılandır. Bulut uygulaması için ayrı bir Firebase
projesi ve ayrı bir LiveKit sunucusu gerekir. Buradaki ayarlar kaynak kodu
hazırlar, servisleri oluşturmaz veya dağıtmaz.

1. Firebase Console'da mevcut proje kimliğini seçin veya ayrı bir deneme
   projesi oluşturun. Email/Password girişini ve Standard Firestore veritabanını
   etkinleştirin. Web ve Android uygulamalarını ekleyip platforma ait Firebase
   istemci ayarlarını alın. Android'in mevcut paket adı `com.example.sohbet_app`.
2. Flutter'ı `--dart-define-from-file` ile platforma uygun yapılandırmayla
   derleyin. Dosyada `CHATMIU_ENV=cloud`, `CHATMIU_FIREBASE_PROJECT_ID`,
   `CHATMIU_FIREBASE_API_KEY`, `CHATMIU_FIREBASE_APP_ID`,
   `CHATMIU_FIREBASE_MESSAGING_SENDER_ID` ve Web için
   `CHATMIU_FIREBASE_AUTH_DOMAIN` değerleri gerekir. Pilot medya için
   `CHATMIU_MATCH_URL` HTTPS kaynağı ve `CHATMIU_LIVEKIT_URL` WSS kaynağı eklenir.
   Bunlar istemci ayarlarıdır. Servis hesabı ve LiveKit sırları burada yer almaz.
3. Mevcut Firestore kurallarını önce seçilen deneme projesinde denetleyin.
   Hesap kaydı ve profil gerçek Firebase'e yapılır. Kalıcı sohbet erişimi
   sunucu tarafından verilen mevcut `demoChatAccess` iznine bağlıdır. Bulut
   istemcisi hazır demo sohbetlerini göstermez. Yerel yönetici ekranı bulut
   yönetici istemcisi olarak açılmaz.
4. Eşleşme sunucusunu uygun Firebase izinlerine sahip barındırma kimliği
   (Application Default Credentials) ile başlatın. Sunucuda `CHATMIU_ENV=cloud`,
   seçilen `CHATMIU_FIREBASE_PROJECT_ID` ve izinli HTTPS uygulama kaynağı
   `CHATMIU_WEB_ORIGIN` ayarlanır. Servis yerel adreste dinler. Erişim, TLS
   sonlandıran ve istek sınırları uygulayan bir ters vekilden verilmelidir.
5. Özel LiveKit örneğinde oda otomatik oluşturmayı kapatın. Sunucuya
   `CHATMIU_LIVEKIT_API_URL`, `CHATMIU_LIVEKIT_URL`, `CHATMIU_VIDEO_KEY` ve
   `CHATMIU_VIDEO_SECRET` verin. Güvenlik incelemesi sonrası
   `CHATMIU_CLOUD_MATCH=pilot` ile yalnızca izinli hesaplar için eşleşme açılır.
   Test satın alma ucu bulutta kapalıdır. Görüntülü görüşme için sunucuda kayıtlı,
   doğrulanmış yaş uygunluğu, 18+ beyanı, e-posta doğrulaması ve açık hesap
   izni gerekir. Beyan tek başına bu uygunluğu sağlamaz. Yaş uygunluğu
   sağlayıcısı, bulut dağıtımı ve bulutta uçtan uca medya testi ayrıca kalır.

### LiveKit Cloud ve HTTPS eşleşme servisi

- `tools/chatmiu-media` dizini Docker derleme bağlamıdır. Dockerfile bulut
  modunu açıkça seçer. HTTPS girişini barındırma sağlayıcısı sonlandırmalı.
  Servisin HTTP portunu doğrudan internete açmayın. `/healthz` süreç kontrolü,
  LiveKit veya Firebase bağlantı testi değildir.
- Barındırma kimliğine `chatmiu` projesinde gerekli Auth okuma ve Firestore
  işlem yetkilerini verin. Uygulama varsayılan kimlik bilgilerini (ADC)
  kullanır. Oda denetimi arka planda çalıştığından sürekli CPU sağlayın.
- LiveKit Project URL'sini `CHATMIU_LIVEKIT_URL` olarak (WSS), aynı
  kaynağın HTTPS adresini `CHATMIU_LIVEKIT_API_URL` olarak sunucuya verin.
  `CHATMIU_VIDEO_KEY` ve `CHATMIU_VIDEO_SECRET` değerlerini barındırma
  ortamının gizli bilgi yönetiminden aktarın. `CHATMIU_CLOUD_MATCH=pilot`
  ile yalnızca mevcut uygunluk denetimlerini geçen hesapları etkinleştirin.
  Android için `CHATMIU_WEB_ORIGIN` gerekmez. Web kullanılırsa tek bir HTTPS
  kaynağı belirtin.
- Android Studio'da **Chatmiu Android Cloud** ek argümanlarına
  `--dart-define=CHATMIU_MATCH_URL=<eşleşme-HTTPS-adresi>` ve
  `--dart-define=CHATMIU_LIVEKIT_URL=<LiveKit-WSS-adresi>` ekleyin.
  Ardından uygulamayı tam olarak yeniden derleyin. Bu adresler herkese açık
  istemci yapılandırmasıdır. Bu ayarlara gizli anahtar koymayın.

#### Firebase Spark ile ücretsiz cihaz pilotu

Mevcut Node sunucusunu çalışır kalacak bir bilgisayarda kullanın. Firebase
Authentication ve Firestore için ayrı bir emülatör başlatılmaz. LiveKit oda
denetimi de aynı süreçte çalışır. Windows'ta yetkili işletim ortamına Firebase
Application Default Credentials ve LiveKit `CHATMIU_VIDEO_KEY` /
`CHATMIU_VIDEO_SECRET` değerlerini güvenli biçimde sağlayın. Değerleri
depoya ve istemciye koymayın.

```powershell
node tools/chatmiu-media/start_spark_match.mjs
```

Başlatıcı gerçek `chatmiu` Firestore ve Auth erişimini ve LiveKit oda yönetimi
erişimini doğrular. Eşleşme sunucusu yalnızca `127.0.0.1:8781` üzerinde dinler.
Başarıdan sonra ikinci terminalde Cloudflare Quick Tunnel başlatılabilir:

```powershell
npx -y wrangler tunnel quick-start http://127.0.0.1:8781
```

Dönen HTTPS adresini `CHATMIU_MATCH_URL` olarak Android Cloud yapılandırmasına
ekleyin. Adres tünel yeniden başlatıldığında değişebilir. Cihaz pilotu için
uygundur. Kalıcı dağıtım için sürekli çalışan bir sunucu ve sabit bir HTTPS
adresi gerekir. Firebase Spark ve LiveKit kotaları hâlâ geçerlidir.

#### Firebase Cloud Functions v2 hedefi

`chatmiuMatch` işlevi Frankfurt (`europe-west3`) ve Node.js 22 için hazırlanmıştır.
`chatmiu` projesinde Blaze, Cloud Functions dağıtım yetkisi ve Secret Manager'da
`CHATMIU_VIDEO_KEY` ile `CHATMIU_VIDEO_SECRET` gereklidir. Gizli değerleri
konsolun Secret Manager ekranına girin. İşlevin çalışma kimliği bu iki
gizli bilgiye, Firebase Auth okumaya ve gerekli Firestore işlemlerine erişmelidir.

```powershell
npx -y firebase-tools@latest deploy --only functions:chatmiu-match:chatmiuMatch --project chatmiu --non-interactive
```

Dağıtımın ürettiği HTTPS adresini, varsa sonundaki `/chatmiuMatch` yolu dahil,
`CHATMIU_MATCH_URL` olarak **Chatmiu Android Cloud** ayarına ekleyin.
İşlevin HTTP sağlığı, kullanıcı yetkilendirmesi ve medya aktarımı ayrı ayrı test edilir.

İstek tabanlı işlevde sürekli oda denetimi çalıştırılmaz. Önce aynı Firebase ve
LiveKit projesine bağlı sürekli oda denetleyicisini güvenli sunucu ortamında
başlatın. Mevcut Docker sunucusu bu görevi yapabilir. Denetleyicinin HTTP
portuna dış erişim vermeyin. Denetleyici çalışırken doğrulandıktan sonra
işlevin `CHATMIU_ROOM_SWEEPER_READY=true` ayarı etkinleştirilebilir.
Bu değer yoksa işlev görüşme ve token isteklerini reddeder.

### Android bulut özelliklerini etkinleştirme

- Yanlış cinsiyet beyanı için mevcut Yardım ve Destek kanalı kullanılabilir.
  Destek görevlisi, yetkili araçtan `POST /gender-correction` çağrısına
  doğrulanmış yönetici oturumu ve `uid`, `gender` (`male` veya `female`),
  `reason` alanlarını sağlar. Açık eşleşme sırasında düzeltme reddedilir.
  Önceki ve yeni değer, yetkili hesap ve gerekçe sunucu denetim kaydına yazılır.
  Sohbet ücreti atlanmadan geçiş için HTTPS sunucusu ve sohbet açmayı
  istemciye kapatan Firestore kuralları birlikte yayımlanmalıdır.

- Sohbet erişimi, mevcut bir hesabın UID'siyle sunucu tarafında verilir.
  Yetkili işletim ortamında Application Default Credentials ile
  `CHATMIU_ENV=cloud` ve `CHATMIU_FIREBASE_PROJECT_ID=chatmiu` ayarlayın.
  `node tools/chatmiu-media/grant_cloud_chat_access.mjs <UID1> <UID2>` komutu,
  yalnızca e-postası ve yetişkin uygunluğu doğrulanmış, askıda olmayan normal
  hesaplara eksik sohbet iznini ekler. Yaş uygunluğu kaydı oluşturmaz.
- Firebase Storage bucket ve Blaze erişimi doğrulandıktan sonra
  `storage.rules` içindeki avatar yolunu mevcut Storage kurallarıyla birleştirin.
  Android Cloud yapılandırmasına
  `--dart-define=CHATMIU_STORAGE_PROFILE_PHOTOS=true` ekleyin.
  Eski Firestore fotoğrafları okunmaya devam eder.
- Play Billing yayımlanmadan önce Play Console'da abonelik ve ürünleri tanımlayın
  ve Android Publisher API için sunucu kimliğine erişim verin.
  `play_subscription.mjs` hesap bağlı ve onaylanmış VIP aboneliğini doğrulayan
  sunucu yardımcısıdır. Satın alma arayüzü, abonelik onayı, bildirimler ve
  Jeton/üyelik kaydı henüz bağlanmadığı için tahsilat kapalıdır.

Test12 ve Test13 kayıtları `emulator-backup-24-11-v3` ve
`emulator-backup-24-11-v4` Auth dışa aktarımlarında bulunuyor. v4 ile birlikte
Firestore dışa aktarımı da var. Buluta aktarmadan önce ayrı yerel emülatörde
geri yükleme doğrulanmalı. Emülatör parola özetinin bulut Auth ile uyumlu
olduğu varsayılmamalı.




