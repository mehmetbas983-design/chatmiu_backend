import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_theme.dart';

import 'chatmiu_data.dart';
import 'chatmiu_gift_catalog_page.dart';
import 'coin_purchase_page.dart';

class ChatmiuWalletPage extends StatelessWidget {
  const ChatmiuWalletPage({super.key, required this.data, this.inspect = false});
  final ChatmiuData data;
  final bool inspect;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(inspect ? 'Cüzdan İşlemleri' : 'Coinlerim')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: data.wallet(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Bakiye alınamadı.');
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final wallet = snapshot.data!.data();
            return Card(
              color: ChatmiuTheme.panel,
              child: ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text('Satın alınmış coin: ${wallet?['purchased'] ?? 0}'),
                subtitle: Text('Bonus coin: ${wallet?['bonus'] ?? 0}'),
              ),
            );
          },
        ),
        if (!inspect) ...[
          ListTile(
            leading: const Icon(Icons.add_circle_outline, color: ChatmiuTheme.accent),
            title: const Text('Coin Satın Al'),
            subtitle: const Text('Jeton yüklemek için dokunun'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (_) => const CoinPurchasePage(),
            )),
          ),
          ListTile(
            leading: const Icon(Icons.card_giftcard_outlined),
            title: const Text('Hediye Kataloğu'),
            onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (_) => ChatmiuGiftCatalogPage(firestore: data.firestore),
            )),
          ),
        ],
        const ListTile(title: Text('İşlem Geçmişi')),
        _Entries(stream: data.ledger(), empty: 'Henüz coin işlemi yok.',
          row: (fields) => ListTile(
            title: Text(switch (fields['kind']) {
              'dailyReward' => 'Günlük giriş ödülü',
              'gift' => 'Hediye gönderimi',
              'matchConnection' => 'Eşleşme ücreti',
              'matchMinute' => 'Görüntülü görüşme dakikası',
              'chatOpening' => 'Sohbet açılış ücreti',
              _ => 'Coin işlemi',
            }),
            subtitle: Text(_date(fields['createdAt'])),
            trailing: Text('${fields['amount']} coin'),
          )),
      ],
    ),
  );
}

class ChatmiuAccountPage extends StatefulWidget {
  const ChatmiuAccountPage({super.key, required this.data, required this.title});
  final ChatmiuData data;
  final String title;

  @override
  State<ChatmiuAccountPage> createState() => _ChatmiuAccountPageState();
}

class _ChatmiuAccountPageState extends State<ChatmiuAccountPage> {
  bool _saving = false;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _reward;
  int _day() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  @override
  void initState() {
    super.initState();
    if (widget.title == 'Ödüllerim') _reward = widget.data.reward(_day().toString());
  }

  Future<void> _claim() async {
    if (_saving) return;
    final day = _day().toString();
    setState(() {
      _saving = true;
      _reward = widget.data.reward(day);
    });
    try {
      await widget.data.requestDailyReward(day);
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ödül isteği kaydedilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: switch (widget.title) {
      'Ödüllerim' => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _reward,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Ödül bilgisi alınamadı.'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final record = snapshot.data!.data();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const ListTile(
                title: Text('Günlük giriş ödülü'),
                subtitle: Text('Her gün 3 ücretsiz bilet ve bonus coin kazanın. Biletler sadece eşleşme görüntülü görüşmelerinde (1 bilet = 1 dk) kullanılır.'),
              ),
              if (record == null)
                FilledButton(onPressed: _saving ? null : _claim, child: const Text('Ödülü Al'))
              else
                ListTile(title: Text(record['processedAt'] == null
                    ? 'Ödül isteğiniz sunucuda bekliyor.'
                    : 'Bugünkü ödül cüzdanınıza eklendi.')),
            ],
          );
        },
      ),
      'Kazançlarım' => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: widget.data.earnings(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Kazanç bilgisi alınamadı.'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          return const Center(child: Text('Gerçek para kazancı ve nakit çekme kapalı.'));
        },
      ),
      'Yayın Geçmişim' => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Entries(stream: widget.data.history(), empty: 'Henüz yayın geçmişi yok.',
            row: (fields) => ListTile(
              title: Text(fields['title'] as String? ?? 'Canlı yayın'),
              subtitle: Text(_date(fields['createdAt'])),
            )),
        ],
      ),
      _ => const Center(child: Text('Canlı yayın sunucusu yapılandırılmadı.')),
    },
  );
}

String _date(Object? value) => value is Timestamp
    ? value.toDate().toLocal().toString().split('.').first
    : 'İşleniyor';

class _Entries extends StatelessWidget {
  const _Entries({required this.stream, required this.empty, required this.row});
  final Stream<QuerySnapshot<Map<String, dynamic>>> stream;
  final String empty;
  final Widget Function(Map<String, dynamic>) row;

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: stream,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('Kayıtlar alınamadı.');
      final docs = snapshot.data?.docs;
      if (docs == null) return const LinearProgressIndicator();
      if (docs.isEmpty) return ListTile(title: Text(empty));
      return Column(children: [for (final doc in docs) row(doc.data())]);
    },
  );
}
