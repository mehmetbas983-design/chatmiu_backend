# Chatmiu güvenlik ve yayın incelemesi

## Çocuk güvenliği standardı taslağı

Chatmiu 18 yaş ve üzeri kullanıcılar içindir. Çocukların cinsel istismarı ve sömürüsü, bu amaca yönelik iletişim, cinsel içerik talebi, tehdit ve istismar materyali paylaşımı yasaktır. Şüpheli hesap veya içerik, uygulamadaki Şikâyet Et seçeneğiyle bildirilir. Kullanıcılar materyali indirmeye, kopyalamaya veya tekrar paylaşmaya yönlendirilmez.

Yetkili çocuk güvenliği sorumlusu bildirimi öncelikli ele alır, erişimi gerektiğinde durdurur, incelemeyi sınırlı erişimli kayda işler ve yürürlükteki yükümlülüklere göre ilgili yetkili kuruma iletir. Güvenlik temas kişisi, iletişim adresi ve yetki alanına göre bildirim süreci yayın öncesinde işletme tarafından doldurulmalıdır. Acil tehditte yerel acil yardım kanalı kullanılmalıdır.

## Kullanım şartları taslağı

Yaş beyanı kayıt sırasında alınır. Yaş güvencesi gereken alanlarda yalnızca güvenilir doğrulama sonucuyla erişim tanınır. Taciz, tehdit, nefret, kimliğe bürünme, dolandırıcılık, şantaj, yasadışı içerik ve izinsiz kayıt yasaktır. İhlaller içerik kaldırma, geçici askı veya hesap kapatma ile sonuçlanabilir. İtirazlar yetkili destek kanalı üzerinden değerlendirilir.

## Gizlilik taslağı

- Firebase Authentication, e-posta ve hesap kimliğini işler. Firestore profil adı, biyografi, yaş ve cinsiyet beyanı, tercihler, mesajlar, engellemeler, şikâyetler, destek ve moderasyon kayıtlarını tutar.
- Profil görseli mevcut yapılandırmaya göre Firestore veya Firebase Storage kullanır. Kapak ve bazı profil tercihleri cihazda hesapla ilişkilendirilmiş olarak tutulur.
- Kamera ve mikrofon, izin verildiğinde medya özelliklerinde LiveKit üzerinden aktarım için kullanılır. Bu taslak görüşmelerin kaydedildiği iddiasında bulunmaz.
- ML Kit çeviri girdisini cihazda işler. Model indirme ve SDK kullanım ölçümleri Google hizmetleriyle iletişim kurabilir. Cloudflare, yapılandırılan pilot eşleşme API trafiğini taşıyabilir.
- Jeton hareketleri ve ödül kayıtları hesapla ilişkilidir. Şifre, kart bilgisi veya kimlik belgesi destek mesajlarında istenmez.
- Veri sorumlusu, iletişim, saklama süreleri, işleme dayanakları, aktarım ülkeleri ve kullanıcı hakları işletme tarafından gerçek uygulamaya göre tamamlanmalıdır.

## Yaş güvencesi gereksinimi

Güvenilir sağlayıcı sunucuya doğrulanabilir 18+ sonucu vermeli. Sonuç oturum ve hesapla bağlanmalı, tek kullanımlık işlem kimliği, doğrulanmış imza, süre ve iptal desteği içermeli. İstemcinin gönderdiği yaş veya sonuç yetki kaynağı sayılmaz. Yalnızca 18+ sonucu, zaman ve sağlayıcı işlem referansı saklanmalı. Kimlik belgeleri ve biyometrik veriler uygulama kayıtlarına alınmamalı. Sağlayıcı ve gerçek doğrulama bu denetimde kurulmadı.

## Hesap silme

İncelenen uygulamada tamamlanmış bir hesap silme akışı bulunmadı. Yalnızca Auth hesabını silmek Firestore alt koleksiyonlarını, Storage görsellerini ve cihazdaki verileri temizlemez. Yayın öncesinde yakın tarihli kimlik doğrulaması, tekrarlanabilir sunucu silme işi ve uygulama içi ile dışından erişilebilen talep yolu gerekir. İş, sahip olunan kişisel verileri envantere göre temizlemeli ve zorunlu finans veya güvenlik kayıtları için saklama gerekçesini açıklamalıdır. Üretim verilerine silme uygulanmadı.

## Dağıtım kararı

Bu belge yayıma hazır hukuk metni değildir. Yayın sohbeti ve izleyici erişimindeki yaş kapısı için yalnızca izole doğrulama yapılır. Genel uygulama erişimi, gerçek yaş sağlayıcısı, hesap silme, yayımlanmış çocuk güvenliği politikası ve sorumlu kişinin atanması tamamlanmadan üretime açılmamalıdır.

- [Google Play çocuk güvenliği standartları](https://support.google.com/googleplay/android-developer/answer/14747720)
- [Google Play hesap silme gereksinimleri](https://support.google.com/googleplay/android-developer/answer/13327111)
- [Firebase sunucu SDK ve IAM sınırı](https://firebase.google.com/docs/firestore/security/rules-conditions)
