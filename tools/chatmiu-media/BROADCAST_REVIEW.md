# Canlı yayın güvenlik incelemesi

Yerel yayın servisi Firebase emülatörleriyle ve loopback LiveKit adresleriyle sınırlandırılmıştır. CHATMIU_ISOLATED_BROADCASTS hem sunucuda hem de geliştirme derlemesinde açıkça etkinleştirilmelidir. Yayıncı uygunluğu mevcut yetişkin doğrulaması ve yayın iznine bağlıdır.

Sohbet erişimi güncel yayın kaydına ve sunucunun etkin LiveKit katılımcıları için yenilediği 15 saniyelik üyeliğe bağlıdır. Kapanışta yayın kaydı silinir. İstemci tarafındaki sohbet yazımı, göndericiye ait hız sınırı belgesiyle aynı atomik işlemde gerçekleşir. Susturma yazmayı, oda engeli ise okuma ve yazmayı keser. Mesaj şikâyeti hedef kullanıcıyı ve içeriği sunucudaki mesaj kaydından alır. Yayın içi moderasyon olayları ayrı sunucu denetim koleksiyonuna yazılır.

## Canlıya geçişten önce

- Yetkili yetişkin yönetici yayıncı ve izleyici uygunluğunu, veri saklama süresini ve moderatör işleyişini incelemeli.
- İki gerçek istemci yerine önce izole medya katılımcılarıyla kamera, mikrofon, yeniden bağlanma, bağlantı kesintisinde yetki süresi ve performans doğrulanmalı.
- İzole kurallar, sunucu ve APK birlikte sürümlenmeli. Canlı hesap erişimi ve herkese açık Keşfet listesi yetkili onayına kadar kapalı kalmalı.
- Ücretli hediyeler ve yayıncı kazançları ayrı güvenlik ve yasal incelemeye tabidir.
