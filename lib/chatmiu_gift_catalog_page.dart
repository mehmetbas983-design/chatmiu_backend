import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_gifts.dart';
import 'coin_purchase_page.dart';

typedef ChatmiuGiftSender = Future<String?> Function(ChatmiuGift gift, String operation);

class ChatmiuGiftCatalogPage extends StatefulWidget {
  const ChatmiuGiftCatalogPage({super.key, required this.firestore, this.send});
  final FirebaseFirestore firestore;
  final ChatmiuGiftSender? send;

  @override
  State<ChatmiuGiftCatalogPage> createState() => _ChatmiuGiftCatalogPageState();
}

class _ChatmiuGiftCatalogPageState extends State<ChatmiuGiftCatalogPage> {
  late final _prices = widget.firestore.collection('chatmiuGiftPrices').snapshots();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hediye Kataloğu')),
    body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _prices,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Hediye fiyatları alınamadı.'));
        final entries = snapshot.data?.docs;
        if (entries == null) return const Center(child: CircularProgressIndicator());
        final prices = {for (final entry in entries) entry.id: entry.data()['price'] as int};
        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 150,
            mainAxisExtent: 115,
          ),
          itemCount: chatmiuGifts.length,
          itemBuilder: (context, index) {
            final base = chatmiuGifts[index];
            final gift = (id: base.id, name: base.name, emoji: base.emoji, price: prices[base.id] ?? base.price);
            return Card(
              color: const Color(0xFF241C40),
              child: InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => _GiftDialog(
                    gift: gift,
                    operation: widget.firestore.collection('chatmiuGiftPrices').doc().id,
                    send: widget.send,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(gift.emoji, style: const TextStyle(fontSize: 30)),
                    Text(gift.name, textAlign: TextAlign.center, maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                    Text('${gift.price} coin'),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _GiftDialog extends StatefulWidget {
  const _GiftDialog({required this.gift, required this.operation, required this.send});
  final ChatmiuGift gift;
  final String operation;
  final ChatmiuGiftSender? send;

  @override
  State<_GiftDialog> createState() => _GiftDialogState();
}

class _GiftDialogState extends State<_GiftDialog> {
  bool _busy = false;
  bool _sent = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.send!(widget.gift, widget.operation);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = error == null;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.gift.name),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          key: ValueKey(_sent),
          tween: Tween(begin: .4, end: 1),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutBack,
          builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
          child: Text(widget.gift.emoji, style: const TextStyle(fontSize: 72)),
        ),
        if (_sent) ...[
          const SizedBox(height: 8),
          const Text('🎉 Muazzam Hediye Gönderildi! ✨', 
            style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 16),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          const Text('Karşı tarafa başarıyla iletildi ve kutlandı 💜', 
            style: TextStyle(color: Colors.white70, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
        if (_error case final error?) ...[
          const SizedBox(height: 8),
          Text(error, style: const TextStyle(color: Colors.redAccent), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CoinPurchasePage()));
            },
            icon: const Icon(Icons.add_circle_outline),
            label: const Text('Coin Satın Al'),
          ),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.of(context).pop(),
        child: const Text('Kapat'),
      ),
      if (widget.send != null && !_sent)
        FilledButton(
          onPressed: _busy ? null : _send,
          child: Text('${widget.gift.price} coin gönder'),
        ),
    ],
  );
}
