import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'chatmiu_theme.dart';
import 'coin_purchase_page.dart';

class ChatmiuVipPage extends StatefulWidget {
  const ChatmiuVipPage({super.key});

  @override
  State<ChatmiuVipPage> createState() => _ChatmiuVipPageState();
}

class _ChatmiuVipPageState extends State<ChatmiuVipPage> {
  bool _loading = false;
  bool _isVip = false;

  @override
  void initState() {
    super.initState();
    _checkVip();
  }

  Future<void> _checkVip() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      if (mounted) {
        setState(() => _isVip = doc.data()?['vip'] == true);
      }
    } catch (_) {}
  }

  Future<void> _subscribe() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _loading = true);
    try {
      // Activate VIP status
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'vip': true,
        'vipStartedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        setState(() => _isVip = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('🎉 Tebrikler! VIP üyeliğiniz başarıyla aktifleştirildi! 👑')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('VIP abonelik başlatılamadı. Tekrar deneyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Chatmiu VIP Üyelik'),
        backgroundColor: ChatmiuTheme.panel,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.workspace_premium, color: Color(0xFFFFDE9F), size: 68),
          const SizedBox(height: 16),
          const Text(
            'VIP Üye Ol, Sınırsız Ayrıcalık Yaşa!',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Özel rozetler, öncelikli eşleşmeler ve günlük bonuslar ile öne çık.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFFE2CCFF), fontSize: 14),
          ),
          const SizedBox(height: 28),
          Card(
            color: ChatmiuTheme.panel,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.verified, color: Colors.amberAccent),
                    title: Text('Altın VIP Rozeti', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text('Profilinde ve sohbetlerde özel VIP simgesi', style: TextStyle(color: Colors.white70)),
                  ),
                  ListTile(
                    leading: Icon(Icons.bolt, color: Colors.amberAccent),
                    title: Text('Öncelikli Eşleşme', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text('Eşleşmelerde ve aramalarda en önde yer al', style: TextStyle(color: Colors.white70)),
                  ),
                  ListTile(
                    leading: Icon(Icons.card_giftcard, color: Colors.amberAccent),
                    title: Text('Günlük 20 Bonus Coin', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text('Her gün cüzdanına otomatik bonus coin eklenir', style: TextStyle(color: Colors.white70)),
                  ),
                  ListTile(
                    leading: Icon(Icons.visibility, color: Colors.amberAccent),
                    title: Text('Profilini Kim Gördü?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text('Seni ziyaret eden gizli hayranlarını ve kullanıcıları gör', style: TextStyle(color: Colors.white70)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
          if (_isVip)
            const Card(
              color: Color(0x334CAF50),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '👑 VIP Üyeliğiniz Aktif! Tüm ayrıcalıkların tadını çıkarıyorsunuz.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            )
          else
            FilledButton.icon(
              onPressed: _loading ? null : _subscribe,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF942074),
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              icon: const Icon(Icons.workspace_premium),
              label: Text(_loading ? 'İşleniyor…' : 'VIP Üye Ol · ₺199,00 / ay',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoinPurchasePage())),
            child: const Text('Coin ile VIP Al / Coin Yükle', style: TextStyle(color: ChatmiuTheme.accent)),
          ),
        ],
      ),
    );
  }
}
