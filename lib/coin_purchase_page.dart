import 'package:material_ui/material_ui.dart';

import 'chatmiu_coin_icon.dart';
import 'chatmiu_theme.dart';
import 'chatmiu_billing_service.dart';

const _packages = [
  (coins: 75, icon: null, productId: 'coin_pack_75'),
  (coins: 150, icon: Icons.star_border, productId: 'coin_pack_150'),
  (coins: 225, icon: Icons.stars_outlined, productId: 'coin_pack_225'),
  (coins: 450, icon: Icons.auto_awesome, productId: 'coin_pack_450'),
  (coins: 800, icon: Icons.local_fire_department_outlined, productId: 'coin_pack_800'),
  (coins: 1600, icon: Icons.diamond_outlined, productId: 'coin_pack_1600'),
  (coins: 4200, icon: Icons.workspace_premium_outlined, productId: 'coin_pack_4200'),
  (coins: 7500, icon: Icons.military_tech_outlined, productId: 'coin_pack_7500'),
];

class CoinPurchasePage extends StatefulWidget {
  const CoinPurchasePage({super.key, this.matchDeadline});

  final int? matchDeadline;

  @override
  State<CoinPurchasePage> createState() => _CoinPurchasePageState();
}

class _CoinPurchasePageState extends State<CoinPurchasePage> {
  final _billing = ChatmiuBillingService.instance;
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
    _refreshProducts();
  }

  Future<void> _refreshProducts() async {
    await _billing.initialize();
    if (mounted) setState(() {});
  }

  Future<void> _buy(String productId) async {
    if (_busy) return;
    final product = _billing.products.where((item) => item.id == productId).firstOrNull;
    if (product == null) {
      _notify('Bu paket şu anda Google Play üzerinden alınamıyor.');
      return;
    }

    setState(() => _busy = true);
    try {
      final started = await _billing.buyProduct(product);
      if (!started && mounted) {
        _notify('Google Play satın alma işlemi başlatılamadı.');
      }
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
      actions: [
        IconButton(
          tooltip: 'Paketleri yenile',
          onPressed: _busy ? null : _refreshProducts,
          icon: const Icon(Icons.refresh),
        ),
      ],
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
                      trailing: Text(
                        _billing.products.where((item) => item.id == package.productId).firstOrNull?.price ?? '–',
                        style: const TextStyle(color: Color(0xFFFFE1AD)),
                      ),
                      enabled: !_busy,
                      onTap: () => _buy(package.productId),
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
