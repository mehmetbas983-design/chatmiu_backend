import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_data.dart';
import 'chatmiu_gifts.dart';
import 'chatmiu_wallet_page.dart';
import 'demo_report_store.dart';

class ChatmiuAdminOverview extends StatefulWidget {
  const ChatmiuAdminOverview({super.key, required this.firestore});
  final FirebaseFirestore firestore;

  @override
  State<ChatmiuAdminOverview> createState() => _ChatmiuAdminOverviewState();
}

class _ChatmiuAdminOverviewState extends State<ChatmiuAdminOverview> {
  static const _labels = ['Chatmiu platform payı', 'Gider rezervi', 'Yayıncı payı'];
  static const _fields = ['platform', 'reserve', 'host'];
  static const _defaults = [50, 25, 25];
  late final _policy = widget.firestore.collection('chatmiuConfig').doc('revenue');
  late final _policyStream = _policy.snapshots();
  late final _live = widget.firestore.collection('chatmiuLive')
      .orderBy('startedAt', descending: true).limit(30).snapshots();

  Future<void> _edit(List<int> current) async {
    final result = await showDialog<List<int>>(
      context: context,
      builder: (_) => _RevenueDialog(initial: current, labels: _labels),
    );
    if (result == null || !mounted) return;
    try {
      await _policy.set({
        for (var index = 0; index < _fields.length; index++) _fields[index]: result[index],
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gelir dağılımı kaydedilemedi.')),
        );
      }
    }
  }

  Future<void> _editPrice() async {
    final change = await showDialog<(String, int)>(
      context: context,
      builder: (_) => const _GiftPriceDialog(),
    );
    if (!mounted || change == null) return;
    try {
      await widget.firestore.collection('chatmiuGiftPrices').doc(change.$1).set({
        'price': change.$2, 'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hediye fiyatı kaydedilemedi.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        title: const Text('Hediye Fiyatları'),
        trailing: IconButton(
          tooltip: 'Hediye fiyatı düzenle',
          onPressed: _editPrice,
          icon: const Icon(Icons.edit_outlined),
        ),
      ),
      ListTile(
        title: const Text('Coin İşlemleri'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => _WalletReview(firestore: widget.firestore),
        )),
      ),
      ListTile(
        title: const Text('Yayın Şikâyetleri'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => _BroadcastReports(firestore: widget.firestore),
        )),
      ),
      const Text('Canlı Yayınlar'),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _live,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Yayınlar alınamadı.');
          final entries = snapshot.data?.docs;
          if (entries == null) return const LinearProgressIndicator();
          if (entries.isEmpty) return const ListTile(title: Text('Aktif yayın yok.'));
          return Column(children: [
            for (final entry in entries)
              ListTile(
                title: Text('${entry.data()['hostName'] ?? entry.id}'),
                subtitle: Text('${entry.data()['country'] ?? ''}'),
                trailing: Text('${entry.data()['viewerCount'] ?? '—'} izleyici'),
              ),
          ]);
        },
      ),
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _policyStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Gelir dağılımı alınamadı.');
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final policy = snapshot.data!.data();
          final values = [
            for (var i = 0; i < _fields.length; i++) policy?[_fields[i]] as int? ?? _defaults[i],
          ];
          return ListTile(
            title: const Text('Gelir Dağılımı'),
            subtitle: Text([
              for (var i = 0; i < _labels.length; i++) '${_labels[i]} %${values[i]}',
            ].join(' · ')),
            trailing: IconButton(
              tooltip: 'Gelir dağılımını düzenle',
              onPressed: () => _edit(values),
              icon: const Icon(Icons.edit_outlined),
            ),
          );
        },
      ),
    ],
  );
}

class _BroadcastReports extends StatefulWidget {
  const _BroadcastReports({required this.firestore});
  final FirebaseFirestore firestore;

  @override
  State<_BroadcastReports> createState() => _BroadcastReportsState();
}

class _BroadcastReportsState extends State<_BroadcastReports> {
  static const _statuses = {
    'pending': 'Beklemede', 'reviewed': 'İncelendi', 'resolved': 'Sonuçlandırıldı',
  };
  late final _reports = widget.firestore.collection('chatmiuBroadcastReports')
      .orderBy('createdAt', descending: true).limit(50).snapshots();

  Future<void> _review(DocumentReference<Map<String, dynamic>> reference, String status) async {
    try {
      final uid = FirebaseAuth.instanceFor(app: widget.firestore.app).currentUser?.uid;
      if (uid == null) return;
      await reference.update({
        'status': status, 'reviewedBy': uid, 'reviewedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Şikâyet durumu kaydedilemedi.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Yayın Şikâyetleri')),
    body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _reports,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Şikâyetler alınamadı.'));
        final reports = snapshot.data?.docs;
        if (reports == null) return const Center(child: CircularProgressIndicator());
        if (reports.isEmpty) return const Center(child: Text('Yayın şikâyeti yok.'));
        return ListView.builder(
          itemCount: reports.length,
          itemBuilder: (context, index) {
            final report = reports[index];
            final data = report.data();
            final reason = DemoReportReason.values
                .where((entry) => entry.name == data['reason']).firstOrNull;
            final date = (data['createdAt'] as Timestamp?)?.toDate().toLocal();
            return ListTile(
              title: Text(reason?.label ?? 'Yayın şikâyeti'),
              subtitle: Text([
                'Yayıncı ${data['hostUid']}',
                if (data['messageId'] != null) 'Mesaj ${data['messageId']} · Yazar ${data['subjectUid']}',
                if (data['messageText'] case final String message) message,
                '${data['description']}',
                if (date != null) '$date',
              ].join('\n')),
              trailing: PopupMenuButton<String>(
                tooltip: _statuses[data['status']] ?? 'Şikâyet durumu',
                onSelected: (status) => _review(report.reference, status),
                itemBuilder: (_) => [
                  for (final entry in _statuses.entries)
                    PopupMenuItem(value: entry.key, child: Text(entry.value)),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}

class _WalletReview extends StatefulWidget {
  const _WalletReview({required this.firestore});
  final FirebaseFirestore firestore;

  @override
  State<_WalletReview> createState() => _WalletReviewState();
}

class _WalletReviewState extends State<_WalletReview> {
  late final _wallets = widget.firestore.collection('chatmiuWallets').limit(100).snapshots();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Coin İşlemleri')),
    body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _wallets,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Cüzdanlar alınamadı.'));
        final wallets = snapshot.data?.docs;
        if (wallets == null) return const Center(child: CircularProgressIndicator());
        if (wallets.isEmpty) return const Center(child: Text('Henüz işlem kaydı yok.'));
        return ListView.builder(
          itemCount: wallets.length,
          itemBuilder: (context, index) {
            final entry = wallets[index];
            return ListTile(
              title: Text(entry.id),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) => ChatmiuWalletPage(
                  data: ChatmiuData(widget.firestore, entry.id), inspect: true,
                ),
              )),
            );
          },
        );
      },
    ),
  );
}

class _GiftPriceDialog extends StatefulWidget {
  const _GiftPriceDialog();

  @override
  State<_GiftPriceDialog> createState() => _GiftPriceDialogState();
}

class _GiftPriceDialogState extends State<_GiftPriceDialog> {
  final _form = GlobalKey<FormState>();
  final _price = TextEditingController();
  ChatmiuGift? _gift;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Hediye Fiyatı'),
    scrollable: true,
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<ChatmiuGift>(
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Hediye'),
            items: [
              for (final gift in chatmiuGifts)
                DropdownMenuItem(value: gift, child: Text('${gift.emoji} ${gift.name}')),
            ],
            onChanged: (gift) => setState(() => _gift = gift),
          ),
          TextFormField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Yeni fiyat', suffixText: 'coin'),
            validator: (text) {
              final value = int.tryParse(text ?? '');
              return value == null || value < 1 || value > 2500 ? '1–2.500 coin girin.' : null;
            },
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('İptal')),
      FilledButton(
        onPressed: _gift == null ? null : () {
          if (_form.currentState!.validate()) {
            Navigator.of(context).pop((_gift!.id, int.parse(_price.text)));
          }
        },
        child: const Text('Kaydet'),
      ),
    ],
  );
}

class _RevenueDialog extends StatefulWidget {
  const _RevenueDialog({required this.initial, required this.labels});
  final List<int> initial;
  final List<String> labels;

  @override
  State<_RevenueDialog> createState() => _RevenueDialogState();
}

class _RevenueDialogState extends State<_RevenueDialog> {
  late final _inputs = [
    for (final value in widget.initial) TextEditingController(text: '$value'),
  ];
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    for (final input in _inputs) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Gelir Dağılımı'),
    scrollable: true,
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < _inputs.length; index++)
            TextFormField(
              controller: _inputs[index],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: widget.labels[index], suffixText: '%'),
              validator: (_) {
                final values = _inputs.map((input) => int.tryParse(input.text)).toList();
                final value = values[index];
                if (value == null || value < 0 || value > 100) return '0–100 arası tam sayı girin.';
                if (index == _inputs.length - 1 &&
                    values.whereType<int>().fold<int>(0, (total, share) => total + share) != 100) {
                  return 'Payların toplamı %100 olmalı.';
                }
                return null;
              },
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('İptal')),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.of(context).pop([for (final input in _inputs) int.parse(input.text)]);
          }
        },
        child: const Text('Kaydet'),
      ),
    ],
  );
}
