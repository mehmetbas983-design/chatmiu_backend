import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_coin_icon.dart';
import 'chatmiu_theme.dart';
import 'chatmiu_environment.dart';
import 'chatmiu_match_service.dart';
import 'chatmiu_billing_service.dart';

const _packages = [
  (coins: 75, price: '₺42,00', icon: null, productId: 'coin_pack_75'),
  (coins: 150, price: '₺80,00', icon: Icons.star_border, productId: 'coin_pack_150'),
  (coins: 225, price: '₺110,00', icon: Icons.stars_outlined, productId: 'coin_pack_225'),
  (coins: 450, price: '₺230,00', icon: Icons.auto_awesome, productId: 'coin_pack_450'),
  (coins: 800, price: '₺385,00', icon: Icons.local_fire_department_outlined, productId: 'coin_pack_800'),
  (coins: 1600, price: '₺650,00', icon: Icons.diamond_outlined, productId: 'coin_pack_1600'),
  (coins: 4200, price: '₺1.799,00', icon: Icons.workspace_premium_outlined, productId: 'coin_pack_4200'),
  (coins: 7500, price: '₺3.900,00', icon: Icons.military_tech_outlined, productId: 'coin_pack_7500'),
];

class CoinPurchasePage extends StatefulWidget {
  const CoinPurchasePage({super.key, this.matchDeadline});

  final int? matchDeadline;

  @override
  State<CoinPurchasePage> createState() => _CoinPurchasePageState();
}

class _CoinPurchasePageState extends State<CoinPurchasePage> {
  final _pending = <int, String>{};
  late final _countdown = Stream<int>.periodic(
    const Duration(milliseconds: 250),
    (_) => _remainingMatchSeconds,
  ).distinct();

  int get _remainingMatchSeconds =>
      (((widget.matchDeadline ?? 0) - DateTime.now().millisecondsSinceEpoch) / 1000)
          .ceil().clamp(0, 10);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (ChatmiuEnvironment.cloud) {
      ChatmiuBillingService.instance.initialize();
    }
  }

  Future<void> _buy(int coins, String price, String productId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (ChatmiuEnvironment.cloud && ChatmiuBillingService.instance.isAvailable) {
        final products = ChatmiuBillingService.instance.products;
        final product = products.where((p) => p.id == productId).firstOrNull;
        if (product != null) {
          final started = await ChatmiuBillingService.instance.buyProduct(product);
          if (!started && mounted) {
            _notify('Google Play satın alma işlemi başlatılamadı.');
          }
          return;
        }
      }

      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: ChatmiuTheme.elevatedPanel,
          title: const Text('Test ödemesini onayla'),
          content: Text('$coins coin · $price\nPara tahsil edilmez.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Test Ödemesini Yap')),
          ],
        ),
      );
      if (!mounted || accepted != true) return;

      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) {
        if (mounted) _notify('Oturum açılmadı.');
        return;
      }

      try {
        final walletRef = FirebaseFirestore.instance.collection('chatmiuWallets').doc(uid);
        final operation = _pending.putIfAbsent(coins, () => walletRef.collection('ledger').doc().id);
        final receiptRef = walletRef.collection('ledger').doc('test_purchase_$operation');

        await FirebaseFirestore.instance.runTransaction((tx) async {
          final saved = await tx.get(receiptRef);
          if (saved.exists) return;
          final current = await tx.get(walletRef);
          final data = current.data() ?? {};
          final purchased = (data['purchased'] as int? ?? 0) + coins;
          final bonus = data['bonus'] as int? ?? 0;

          tx.set(walletRef, {'purchased': purchased, 'bonus': bonus}, SetOptions(merge: true));
          tx.set(receiptRef, {
            'kind': 'testPurchase',
            'packageId': '$coins',
            'amount': coins,
            'createdAt': FieldValue.serverTimestamp(),
          });
        });
        _pending.remove(coins);
        if (mounted) _notify('$coins coin cüzdanınıza eklendi.');
      } catch (_) {
        final result = await MatchService.request('/test-purchase', {
          'packageId': '$coins',
          'operation': _pending.putIfAbsent(coins, () =>
            FirebaseFirestore.instance.collection('chatmiuWallets').doc().id),
        });
        _pending.remove(coins);
        if (mounted) _notify('${result['coins']} coin cüzdanınıza eklendi.');
      }
    } on MatchServiceError catch (error) {
      if (mounted) _notify(error.message);
    } catch (_) {
      if (mounted) _notify('Test ödeme servisine ulaşılamadı. Aynı paketi tekrar deneyebilirsiniz.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notify(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ChatmiuTheme.background,
    appBar: AppBar(
      title: const Text('Coin Satın Al'),
      backgroundColor: ChatmiuTheme.panel,
      foregroundColor: Colors.white,
    ),
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ChatmiuTheme.background, Color(0xFF342037), ChatmiuTheme.background],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
            children: [
              if (widget.matchDeadline != null)
                StreamBuilder<int>(
                  stream: _countdown,
                  initialData: _remainingMatchSeconds,
                  builder: (context, snapshot) {
                    final seconds = snapshot.data ?? 0;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        seconds > 0
                            ? 'Görüşmeye devam etmek için $seconds saniye içinde jeton yükleyin.'
                            : 'Görüşmeye devam etmek için verilen süre doldu.',
                        textAlign: TextAlign.center,
                      ),
                    );
                  },
                ),
              const ChatmiuCoinIcon(size: 52),
              const SizedBox(height: 16),
              const Text('Coin paketleri', textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
              const Text('Coin yükleyerek sohbet ve görüntülü görüşme başlatabilirsiniz.', textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFF1DFFF))),
              const SizedBox(height: 28),
              for (final package in _packages)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    color: ChatmiuTheme.panel,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: const BorderSide(color: Color(0x61E7C7FF)),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                      leading: package.icon == null
                          ? const ChatmiuCoinIcon()
                          : Icon(package.icon, color: const Color(0xFFFFDE9F)),
                      title: Text('${package.coins} coin',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      trailing: Text(package.price, style: const TextStyle(color: Color(0xFFFFE1AD))),
                      enabled: !_busy,
                      onTap: () => _buy(package.coins, package.price, package.productId),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
