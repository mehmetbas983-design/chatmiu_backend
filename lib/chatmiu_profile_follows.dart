import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'chatmiu_theme.dart';

const profileFollowsEnabled = true;

Future<void> _requestProfileFollow(
  DocumentReference<Map<String, dynamic>> reference,
  String uid,
  String peer,
) async {
  final fields = <String, dynamic>{
    'from': uid,
    'to': peer,
    'createdAt': FieldValue.serverTimestamp(),
  };
  // The server permits pending for private profiles and accepted for public ones.
  try {
    await reference.set({...fields, 'status': 'pending'});
  } on FirebaseException catch (error) {
    if (error.code != 'permission-denied') rethrow;
    await reference.set({...fields, 'status': 'accepted'});
  }
}

class ProfileFollowButton extends StatefulWidget {
  const ProfileFollowButton({super.key, required this.uid, required this.peer});

  final String uid;
  final String peer;

  @override
  State<ProfileFollowButton> createState() => _ProfileFollowButtonState();
}

class _ProfileFollowButtonState extends State<ProfileFollowButton> {
  late final _edges = FirebaseFirestore.instance.collection('chatmiuProfileFollows');
  late final _updates = _edges
      .where('from', isEqualTo: widget.uid)
      .where('to', isEqualTo: widget.peer)
      .snapshots();
  bool _saving = false;

  Future<void> _change(bool hasFollow) async {
    setState(() => _saving = true);
    final reference = _edges.doc('${widget.uid}:${widget.peer}');
    try {
      if (hasFollow) {
        await reference.delete();
      } else {
        await _requestProfileFollow(reference, widget.uid, widget.peer);
      }
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Takip işlemi tamamlanamadı.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _updates,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Text('Takip şu anda kullanılamıyor.');
        final records = snapshot.data?.docs;
        if (records == null) return const CircularProgressIndicator();
        final hasFollow = records.isNotEmpty;
        final pending = hasFollow && records.first.data()['status'] == 'pending';
        final label = pending
            ? 'İsteği iptal et'
            : hasFollow ? 'Takipten çık' : 'Takip et';
        return Column(
          children: [
            if (pending) const Text('Takip isteği bekliyor'),
            FilledButton(
              onPressed: _saving ? null : () => _change(hasFollow),
              child: Text(label),
            ),
          ],
        );
      },
    );
  }
}

class ProfileFollowCounts extends StatefulWidget {
  const ProfileFollowCounts({super.key, required this.uid});
  final String uid;

  @override
  State<ProfileFollowCounts> createState() => _ProfileFollowCountsState();
}

class _ProfileFollowCountsState extends State<ProfileFollowCounts> {
  late final _edges = FirebaseFirestore.instance.collection('chatmiuProfileFollows');
  late final _incoming = _edges.where('to', isEqualTo: widget.uid).snapshots(includeMetadataChanges: true);
  late final _outgoing = _edges.where('from', isEqualTo: widget.uid).snapshots(includeMetadataChanges: true);

  Future<void> _follow(String peer) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(peer) || peer == widget.uid) {
      _notify('Geçerli bir hesap kodu girin.');
      return;
    }
    final ref = _edges.doc('${widget.uid}:$peer');
    await _write(() => _requestProfileFollow(ref, widget.uid, peer));
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _write(Future<void> Function() action) async {
    try {
      await action();
    } on FirebaseException {
      _notify('Takip işlemi tamamlanamadı. Hesap uygunluğunu veya mevcut isteği kontrol edin.');
    }
  }

  Future<void> _browse({required bool incoming}) async {
    final stream = incoming ? _incoming : _outgoing;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (context) => Scaffold(
        backgroundColor: ChatmiuTheme.background,
        appBar: AppBar(
          title: Text(incoming ? 'Takipçiler' : 'Takip Edilenler'),
          backgroundColor: ChatmiuTheme.panel,
          foregroundColor: Colors.white,
        ),
        body: StreamBuilder(
          stream: stream,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Center(child: Text('Liste açılamadı.'));
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final documents = snapshot.data!.docs;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!incoming) ...[
                  ListTile(
                    leading: const Icon(Icons.person_add_outlined),
                    title: const Text('Hesap koduyla takip et'),
                    onTap: () => _askForCode(context),
                  ),
                  ListTile(
                    title: const Text('Hesap kodum'),
                    subtitle: SelectableText(widget.uid),
                  ),
                ],
                if (documents.isEmpty) const ListTile(title: Text('Henüz takip kaydı yok.')),
                for (final document in documents)
                  ListTile(
                    title: Text(document.data()[incoming ? 'from' : 'to'] as String),
                    subtitle: Text(document.data()['status'] == 'pending' ? 'Bekleyen istek' : 'Takip'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) => _write(() =>
                        value == 'accept'
                          ? document.reference.update({'status': 'accepted'})
                          : document.reference.delete()),
                      itemBuilder: (_) => [
                        if (incoming && document.data()['status'] == 'pending')
                          const PopupMenuItem(value: 'accept', child: Text('Kabul et')),
                        PopupMenuItem(value: 'delete', child: Text(
                          incoming
                            ? document.data()['status'] == 'pending' ? 'Reddet' : 'Takipçiyi kaldır'
                            : document.data()['status'] == 'pending' ? 'İsteği iptal et' : 'Takipten çık',
                        )),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ));
  }

  Future<void> _askForCode(BuildContext context) async {
    String entry = '';
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Takip et'),
        content: TextField(
          decoration: const InputDecoration(labelText: 'Hesap kodu'),
          onChanged: (value) => entry = value.trim(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.of(context).pop(entry), child: const Text('Takip et')),
        ],
      ),
    );
    if (mounted && code != null) await _follow(code);
  }

  Widget _count(String label, bool incoming) => Expanded(
    child: StreamBuilder(
      stream: incoming ? _incoming : _outgoing,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final count = data == null || data.metadata.isFromCache || snapshot.hasError
            ? null : data.docs.where((doc) => !doc.metadata.hasPendingWrites &&
                doc.data()['status'] == 'accepted').length;
        return InkWell(
          onTap: () => _browse(incoming: incoming),
          child: Column(children: [
            Text(count?.toString() ?? '—', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(label, textAlign: TextAlign.center),
          ]),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Row(children: [
    _count('Takipçi', true),
    _count('Takip Edilen', false),
    const Expanded(child: Column(children: [Text('—'), Text('Gönderi')])),
  ]);
}
