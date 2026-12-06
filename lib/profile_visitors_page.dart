import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'chatmiu_theme.dart';
import 'chatmiu_vip_page.dart';
import 'coin_purchase_page.dart';
import 'chatmiu_coin_icon.dart';

class ProfileVisitorsPage extends StatefulWidget {
  const ProfileVisitorsPage({super.key, required this.uid});
  final String uid;

  @override
  State<ProfileVisitorsPage> createState() => _ProfileVisitorsPageState();
}

class _ProfileVisitorsPageState extends State<ProfileVisitorsPage> {
  bool _isVip = false;
  bool _unlockedWithCoins = false;
  DateTime? _unlockedUntil;
  bool _loading = true;
  bool _unlocking = false;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(widget.uid).get();
      final data = doc.data();
      final vip = data?['vip'] == true;

      final unlockedUntilTimestamp = data?['unlockedVisitorsUntil'] as Timestamp?;
      final unlockedUntil = unlockedUntilTimestamp?.toDate();
      final isUnlocked = unlockedUntil != null && unlockedUntil.isAfter(DateTime.now());

      if (mounted) {
        setState(() {
          _isVip = vip;
          _unlockedUntil = unlockedUntil;
          _unlockedWithCoins = isUnlocked;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _unlockWithCoins() async {
    if (_unlocking) return;
    setState(() => _unlocking = true);

    try {
      final walletDoc = await FirebaseFirestore.instance.collection('chatmiuWallets').doc(widget.uid).get();
      final walletData = walletDoc.data();
      final purchased = (walletData?['purchased'] as num?)?.toInt() ?? 0;
      final bonus = (walletData?['bonus'] as num?)?.toInt() ?? 0;
      final totalCoins = purchased + bonus;

      final userDoc = await FirebaseFirestore.instance.collection('users').doc(widget.uid).get();
      final userCoins = (userDoc.data()?['coins'] as num?)?.toInt() ?? totalCoins;
      final availableCoins = userCoins > totalCoins ? userCoins : totalCoins;

      if (availableCoins < 50) {
        if (!mounted) return;
        final buy = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: ChatmiuTheme.elevatedPanel,
            title: const Text('Yetersiz Coin', style: TextStyle(color: Colors.white)),
            content: Text(
              'Profil ziyaretçilerini 24 saatliğine açmak için 50 Coin gereklidir. Mevcut bakiyeniz: $availableCoins Coin.',
              style: const TextStyle(color: ChatmiuTheme.muted),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Vazgeç'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const ChatmiuCoinIcon(size: 18),
                label: const Text('Coin Satın Al'),
              ),
            ],
          ),
        );

        if (buy == true && mounted) {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const CoinPurchasePage()));
        }
        return;
      }

      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: ChatmiuTheme.elevatedPanel,
          title: const Text('50 Coin İle Aç', style: TextStyle(color: Colors.white)),
          content: const Text(
            '50 Coin harcayarak profilinizi ziyaret eden kişileri 24 saat boyunca görmek istiyor musunuz?',
            style: TextStyle(color: ChatmiuTheme.muted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074)),
              child: const Text('50 Coin Öde ve Aç'),
            ),
          ],
        ),
      );

      if (confirm != true) return;

      final newUnlockTime = DateTime.now().add(const Duration(hours: 24));
      final batch = FirebaseFirestore.instance.batch();

      // Update user doc
      final userRef = FirebaseFirestore.instance.collection('users').doc(widget.uid);
      batch.set(userRef, {
        'unlockedVisitorsUntil': Timestamp.fromDate(newUnlockTime),
        'coins': FieldValue.increment(-50),
      }, SetOptions(merge: true));

      // Update wallet doc
      final walletRef = FirebaseFirestore.instance.collection('chatmiuWallets').doc(widget.uid);
      batch.set(walletRef, {
        'purchased': FieldValue.increment(-50),
      }, SetOptions(merge: true));

      // Add ledger entry
      final ledgerRef = walletRef.collection('ledger').doc();
      batch.set(ledgerRef, {
        'kind': 'visitorUnlock',
        'amount': -50,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await batch.commit();

      if (mounted) {
        setState(() {
          _unlockedWithCoins = true;
          _unlockedUntil = newUnlockTime;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('🎉 Profil ziyaretçileri 24 saatliğine açıldı!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('İşlem gerçekleşmedi: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _unlocking = false);
    }
  }

  bool get _hasAccess => _isVip || _unlockedWithCoins;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Profilimi Kimler Gördü?'),
        backgroundColor: ChatmiuTheme.panel,
        foregroundColor: Colors.white,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_hasAccess
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: ChatmiuTheme.panel,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF942074).withValues(alpha: 0.4),
                                blurRadius: 20,
                                spreadRadius: 5,
                              ),
                            ],
                          ),
                          child: const Icon(Icons.remove_red_eye_rounded, color: Color(0xFFFFDE9F), size: 64),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Gizli Hayranlarını Keşfet! 🔥',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Profilini ziyaret eden kullanıcıları görmek için VIP üyelik satın alabilir veya 50 Coin ile 24 saatliğine erişim açabilirsin.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: ChatmiuTheme.muted, fontSize: 14, height: 1.4),
                        ),
                        const SizedBox(height: 32),

                        // VIP Purchase Option
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const ChatmiuVipPage()),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF942074),
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            icon: const Icon(Icons.workspace_premium),
                            label: const Text(
                              '👑 Sınırsız VIP Ol · ₺199,00 / ay',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 50 Coins Option
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _unlocking ? null : _unlockWithCoins,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFFFDE9F),
                              side: const BorderSide(color: Color(0xFFFFDE9F), width: 1.5),
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            icon: _unlocking
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFFFDE9F)),
                                  )
                                : const ChatmiuCoinIcon(size: 20),
                            label: const Text(
                              '🪙 50 Coin İle 24 Saat Aç',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    if (_unlockedWithCoins && _unlockedUntil != null && !_isVip)
                      Container(
                        width: double.infinity,
                        color: const Color(0xFF942074).withValues(alpha: 0.2),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                        child: Row(
                          children: [
                            const Icon(Icons.timer_outlined, color: Color(0xFFFFDE9F), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '24 saatlik erişim aktif. Kalan zaman: ${_unlockedUntil!.difference(DateTime.now()).inHours} saat',
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: FirebaseFirestore.instance
                            .collection('users')
                            .doc(widget.uid)
                            .collection('visitors')
                            .orderBy('visitedAt', descending: true)
                            .snapshots(),
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return const Center(child: Text('Ziyaretçiler yüklenemedi.'));
                          }
                          if (!snapshot.hasData) {
                            return const Center(child: CircularProgressIndicator());
                          }
                          final docs = snapshot.data!.docs;
                          if (docs.isEmpty) {
                            return const Center(
                              child: Text(
                                'Henüz profilinizi ziyaret eden kimse yok.',
                                style: TextStyle(color: ChatmiuTheme.muted),
                              ),
                            );
                          }
                          return ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: docs.length,
                            itemBuilder: (context, index) {
                              final data = docs[index].data();
                              final name = data['visitorName'] as String? ?? 'Ziyaretçi';
                              final timestamp = data['visitedAt'] as Timestamp?;
                              final timeStr = timestamp != null
                                  ? '${timestamp.toDate().day}.${timestamp.toDate().month}.${timestamp.toDate().year} ${timestamp.toDate().hour}:${timestamp.toDate().minute.toString().padLeft(2, '0')}'
                                  : 'Yeni';

                              return Card(
                                color: ChatmiuTheme.panel,
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: ChatmiuTheme.elevatedPanel,
                                    child: Text(name[0].toUpperCase(), style: const TextStyle(color: Colors.white)),
                                  ),
                                  title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                                  subtitle: Text('Ziyaret zamanı: $timeStr', style: const TextStyle(color: ChatmiuTheme.muted)),
                                  trailing: const Icon(Icons.chevron_right, color: ChatmiuTheme.accent),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}
