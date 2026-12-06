import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

const supportEnabled = true;
const _categories = {
  'account': 'Hesap ve Profil Sorunları',
  'payment': 'Coin / Jeton ve Ödeme Sorunları',
  'login': 'Giriş Yapma & Şifre Sıfırlama',
  'deletion': 'Hesap Silme Talebi',
  'email': 'E-posta Doğrulama Sorunları',
  'technical': 'Teknik ve Hata Bildirimleri',
  'safety': 'Güvenlik ve Şikâyetler',
  'other': 'Diğer Konular',
};
const _states = {
  'waiting': 'Bekliyor',
  'reviewing': 'İnceleniyor',
  'answered': 'Yanıtlandı',
  'resolved': 'Çözüldü',
};
const _privacyHint = 'Şifre, kart bilgisi veya gereksiz kişisel bilgi paylaşmayın.';

class ChatmiuSupport extends StatefulWidget {
  const ChatmiuSupport({
    super.key, required this.db, required this.uid, this.staff = false,
  });

  final FirebaseFirestore db;
  final String uid;
  final bool staff;

  @override
  State<ChatmiuSupport> createState() => _ChatmiuSupportState();
}

class _ChatmiuSupportState extends State<ChatmiuSupport> with WidgetsBindingObserver {
  late final _tickets = widget.db.collection('chatmiuSupportTickets');
  late final _presence = widget.db.collection('chatmiuSupportPresence');
  late final _people = _presence.orderBy('seenAt', descending: true).limit(20)
      .snapshots(includeMetadataChanges: true);
  Stream<QuerySnapshot<Map<String, dynamic>>>? _feed;
  String? _filter;
  Timer? _timer;
  bool _onDuty = false;
  bool _presenceWrite = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (widget.staff) {
        if (_onDuty) unawaited(_heartbeat());
      } else {
        setState(() {});
      }
    });
  }

  void _refresh() {
    Query<Map<String, dynamic>> query = _tickets;
    if (!widget.staff) query = query.where('owner', isEqualTo: widget.uid);
    _feed = query.orderBy('updatedAt', descending: true).limit(100).snapshots();
  }

  void _notify(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _heartbeat() async {
    if (_presenceWrite || !_onDuty) return;
    _presenceWrite = true;
    try {
      await _presence.doc(widget.uid).set({'seenAt': FieldValue.serverTimestamp()});
    } on FirebaseException {
      if (_onDuty && mounted) {
        setState(() => _onDuty = false);
        _notify('Görevli durumu güncellenemedi.');
      }
    } finally {
      _presenceWrite = false;
      if (!_onDuty) await _removePresence();
    }
  }

  Future<void> _removePresence() async {
    try {
      await _presence.doc(widget.uid).delete();
    } on FirebaseException {
      // Consumers expire stale leases after 45 seconds.
    }
  }

  void _offDuty() {
    if (!_onDuty) return;
    _onDuty = false;
    if (!_presenceWrite) unawaited(_removePresence());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _onDuty) {
      setState(_offDuty);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _offDuty();
    super.dispose();
  }

  Future<void> _create() async {
    final draft = await showDialog<({String category, String text})>(
      context: context,
      builder: (_) => const _SupportDraft(),
    );
    if (draft == null || !mounted) return;
    final ticket = _tickets.doc();
    final event = ticket.collection('events').doc();
    final botEvent = ticket.collection('events').doc();

    final autoReply = switch (draft.category) {
      'payment' => '🤖 **Chatmiu Canlı Destek Asistanı**\n\nJeton ve ödeme talebiniz alındı. Ödeme dekontunuzu veya referans numaranızı bu sohbete yazarak iletebilirsiniz. Destek ekibimiz kontrol edip bakiyenizi anında güncelleyecektir.',
      'login' => '🤖 **Chatmiu Canlı Destek Asistanı**\n\nGiriş yapma sorununuz için: Giriş ekranındaki \'Şifremi Unuttum\' butonunu kullanarak şifre sıfırlama bağlantısı talep edebilirsiniz. Sorun devam ederse e-posta adresinizi buraya yazabilirsiniz.',
      'deletion' => '🤖 **Chatmiu Canlı Destek Asistanı**\n\nHesap silme talebiniz işleme alınmıştır. Hesabınızın ve kişisel verilerinizin kalıcı olarak silinmesini onaylamak için lütfen bu mesaja \'SİLME ONAYI\' yazarak yanıt verin.',
      'email' => '🤖 **Chatmiu Canlı Destek Asistanı**\n\nE-posta doğrulama bağlantınız tekrar tetiklendi. Lütfen e-posta kutunuzun Spam/Gereksiz klasörünü kontrol edin. Sorun yaşarsanız farklı bir e-posta bildirebilirsiniz.',
      _ => '🤖 **Chatmiu Canlı Destek Asistanı**\n\nDestek talebiniz Canlı Destek merkezimize iletildi. Müşteri temsilcimiz en kısa sürede sizinle bu sohbet üzerinden iletişime geçecektir.',
    };

    final batch = widget.db.batch()
      ..set(ticket, {
        'owner': widget.uid, 'category': draft.category, 'status': 'waiting',
        'updatedAt': FieldValue.serverTimestamp(), 'lastEvent': botEvent.id,
        'lastUserEvent': event.id, 'staffReadEvent': '',
      })
      ..set(event, _event('message', draft.text, widget.uid))
      ..set(botEvent, _event('message', autoReply, 'chatmiu_system'));
    try {
      await batch.commit();
      if (mounted) _open(ticket);
    } on FirebaseException {
      _notify('Talep kaydedilemedi. Tekrar deneyin.');
    }
  }

  void _open(DocumentReference<Map<String, dynamic>> ticket) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _SupportThread(
      ticket: ticket, uid: widget.uid, staff: widget.staff,
    )));
  }

  Widget _availability() => StreamBuilder(
    stream: _people,
    builder: (context, snapshot) {
      final fresh = snapshot.data?.metadata.isFromCache == false &&
          snapshot.data!.docs.any((doc) {
            final seen = doc.data()['seenAt'];
            if (seen is! Timestamp) return false;
            final seconds = DateTime.now().difference(seen.toDate()).inSeconds;
            return seconds >= -5 && seconds < 45;
          });
      return Text(fresh ? 'Destek çevrim içi' : 'Canlı görevli doğrulanamadı. Talep bırakabilirsiniz.');
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.staff ? 'Destek Talepleri' : 'Yardım ve Destek')),
    body: Column(
      children: [
        if (widget.staff) ...[
          SwitchListTile(title: const Text('Görevdeyim'), value: _onDuty,
            onChanged: (value) {
              setState(() {
                if (value) {
                  _onDuty = true;
                } else {
                  _offDuty();
                }
              });
              if (value) unawaited(_heartbeat());
            }),
          DropdownButton<String>(
            value: _filter ?? '',
            items: [
              const DropdownMenuItem(value: '', child: Text('Tüm kategoriler')),
              for (final entry in _categories.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (value) => setState(() => _filter = value == '' ? null : value),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              _availability(),
              const SizedBox(height: 8),
              FilledButton.icon(onPressed: _create, icon: const Icon(Icons.support_agent),
                label: const Text('Yeni destek talebi')),
            ]),
          ),
        Expanded(child: StreamBuilder(
          stream: _feed,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Center(child: Text('Destek taleplerine erişilemiyor.'));
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final docs = snapshot.data!.docs.where((doc) =>
              _filter == null || doc.data()['category'] == _filter).toList()
              ..sort((a, b) => _time(b.data()).compareTo(_time(a.data())));
            if (docs.isEmpty) return const Center(child: Text('Bu görünümde talep yok.'));
            return ListView.builder(
              itemCount: docs.length,
              itemBuilder: (context, index) {
                final doc = docs[index];
                final data = doc.data();
                final unread = widget.staff && data['lastUserEvent'] != data['staffReadEvent'];
                return ListTile(
                  title: Text(_categories[data['category']] ?? 'Talep'),
                  subtitle: Text('${_states[data['status']] ?? ''} · ${doc.id}'),
                  trailing: unread ? const Icon(Icons.mark_chat_unread_outlined,
                    semanticLabel: 'Okunmamış mesaj') : const Icon(Icons.chevron_right),
                  onTap: () => _open(doc.reference),
                );
              },
            );
          },
        )),
      ],
    ),
  );
}

int _time(Map<String, dynamic> data) =>
    (data['updatedAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;

Map<String, dynamic> _event(String kind, String body, String uid) => {
  'kind': kind, 'body': body, 'actor': uid, 'createdAt': FieldValue.serverTimestamp(),
};

class _SupportDraft extends StatefulWidget {
  const _SupportDraft();
  @override
  State<_SupportDraft> createState() => _SupportDraftState();
}

class _SupportDraftState extends State<_SupportDraft> {
  String _category = 'account';
  String _text = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Yeni destek talebi'),
    content: SingleChildScrollView(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(_privacyHint),
        DropdownButton<String>(
          value: _category, isExpanded: true,
          items: [
            for (final entry in _categories.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (value) { if (value != null) setState(() => _category = value); },
        ),
        TextField(maxLength: 2000, maxLines: 4,
          decoration: const InputDecoration(labelText: 'Talebiniz'),
          onChanged: (value) => setState(() => _text = value.trim())),
      ],
    )),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
      FilledButton(
        onPressed: _text.isEmpty ? null :
          () => Navigator.pop(context, (category: _category, text: _text)),
        child: const Text('Gönder'),
      ),
    ],
  );
}

class _SupportThread extends StatefulWidget {
  const _SupportThread({required this.ticket, required this.uid, required this.staff});
  final DocumentReference<Map<String, dynamic>> ticket;
  final String uid;
  final bool staff;
  @override
  State<_SupportThread> createState() => _SupportThreadState();
}

class _SupportThreadState extends State<_SupportThread> {
  final _text = TextEditingController();
  late final _ticket = widget.ticket.snapshots();
  late final _entries = widget.ticket.collection('events')
      .orderBy('createdAt', descending: true).limit(100).snapshots();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('İşlem kaydedilemedi. Talebin durumunu kontrol edin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _append(String kind, String body) => _perform(() async {
    if (body.isEmpty) return;
    final event = widget.ticket.collection('events').doc();
    await widget.ticket.firestore.runTransaction((transaction) async {
      final data = (await transaction.get(widget.ticket)).data();
      if (data == null || data['status'] == 'resolved') throw StateError('Ticket closed');
      final status = kind == 'status' ? body : widget.staff ? 'answered' : 'waiting';
      transaction
        ..set(event, _event(kind, body, widget.uid))
        ..update(widget.ticket, {
          'status': status, 'lastEvent': event.id,
          'updatedAt': FieldValue.serverTimestamp(),
          if (widget.staff) 'staffReadEvent': data['lastUserEvent']
          else 'lastUserEvent': event.id,
        });
    });
    if (mounted && kind == 'message' && _text.text.trim() == body) _text.clear();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Destek Görüşmesi')),
    body: StreamBuilder(
      stream: _ticket,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Görüşmeye erişilemiyor.'));
        final data = snapshot.data?.data();
        if (data == null) return const Center(child: CircularProgressIndicator());
        final closed = data['status'] == 'resolved';
        return Column(children: [
          ListTile(title: SelectableText(widget.ticket.id),
            subtitle: Text(_states[data['status']] ?? ''),
            trailing: widget.staff && !closed ? PopupMenuButton<String>(
              enabled: !_busy,
              tooltip: 'Durumu güncelle',
              onSelected: (value) => _append('status', value),
              itemBuilder: (_) => [
                for (final entry in _states.entries)
                  if (entry.key != data['status'])
                    PopupMenuItem(value: entry.key, child: Text(entry.value)),
              ],
            ) : null),
          if (widget.staff && data['lastUserEvent'] != data['staffReadEvent'])
            TextButton(
              onPressed: _busy ? null : () => _perform(() =>
                widget.ticket.update({'staffReadEvent': data['lastUserEvent']})),
              child: const Text('Okundu işaretle'),
            ),
          Expanded(child: StreamBuilder(
            stream: _entries,
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Center(child: Text('Mesajlar açılamadı.'));
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snapshot.data!.docs;
              return ListView.builder(reverse: true, itemCount: docs.length,
                itemBuilder: (context, index) {
                  final item = docs[index].data();
                  final status = item['kind'] == 'status';
                  final actor = item['actor'];
                  final author = actor == 'chatmiu_system'
                      ? 'Chatmiu'
                      : actor == data['owner'] ? 'Talep sahibi' : 'Destek';
                  final value = status ? _states[item['body']] ?? '' : item['body'] as String;
                  return Card(child: ListTile(
                    title: SelectableText(value),
                    subtitle: Text(status ? 'Durum değişikliği' : author),
                  ));
                });
            },
          )),
          if (!closed) SafeArea(top: false, child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              const Text(_privacyHint),
              Row(children: [
                Expanded(child: TextField(controller: _text, maxLength: 2000,
                  decoration: const InputDecoration(labelText: 'Mesaj'))),
                IconButton(icon: const Icon(Icons.send), tooltip: 'Gönder',
                  onPressed: _busy ? null : () => _append('message', _text.text.trim())),
              ]),
            ]),
          )),
        ]);
      },
    ),
  );
}
