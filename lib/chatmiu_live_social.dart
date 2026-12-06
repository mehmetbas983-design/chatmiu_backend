import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'demo_report_button.dart';
import 'demo_report_store.dart';

class ChatmiuLiveSocial extends StatefulWidget {
  const ChatmiuLiveSocial({
    super.key,
    required this.broadcast,
    required this.uid,
    this.report,
    this.moderate,
  });

  final DocumentReference<Map<String, dynamic>> broadcast;
  final String uid;
  final Future<bool> Function(String, DemoReportReason, String)? report;
  final Future<void> Function(String, String)? moderate;

  @override
  State<ChatmiuLiveSocial> createState() => _ChatmiuLiveSocialState();
}

class _ChatmiuLiveSocialState extends State<ChatmiuLiveSocial> {
  final _text = TextEditingController();
  late final _broadcast = widget.broadcast.snapshots();
  late final _comments = widget.broadcast.collection('comments');
  late final _updates = _comments.orderBy('createdAt', descending: true).limit(50).snapshots();
  bool _posting = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    final message = _text.text.trim();
    if (message.isEmpty || _posting) return;
    setState(() => _posting = true);
    try {
      final comment = _comments.doc();
      final posting = widget.broadcast.collection('posting').doc(widget.uid);
      await (widget.broadcast.firestore.batch()
        ..set(posting, {'at': FieldValue.serverTimestamp(), 'commentId': comment.id})
        ..set(comment, {
          'authorUid': widget.uid,
          'text': message,
          'createdAt': FieldValue.serverTimestamp(),
        })).commit();
      if (mounted && _text.text.trim() == message) _text.clear();
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Mesaj gönderilemedi. Sohbet iznini kontrol edin veya birkaç saniye bekleyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: _broadcast,
    builder: (context, snapshot) {
      final fields = snapshot.data?.data();
      final host = fields?['hostUid'];
      if (host is! String) return const SizedBox.shrink();
      return Column(
        children: [
          ListTile(
            dense: true,
            title: Text('${fields?['viewerCount'] ?? '—'} izleyici'),
            subtitle: Text('${fields?['followerCount'] ?? '—'} takipçi'),
            trailing: host == widget.uid ? null : _Follow(
              key: ValueKey(host),
              reference: widget.broadcast.firestore
                  .collection('chatmiuFollows').doc(host).collection('followers').doc(widget.uid),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _updates,
              builder: (context, snapshot) {
                if (snapshot.hasError) return const Center(child: Text('Canlı sohbet kullanılamıyor.'));
                final comments = snapshot.data?.docs;
                if (comments == null) return const Center(child: CircularProgressIndicator());
                return ListView.builder(
                  reverse: true,
                  itemCount: comments.length,
                  itemBuilder: (context, index) {
                    final document = comments[index];
                    final comment = document.data();
                    final author = comment['authorUid'];
                    final mine = author == widget.uid;
                    return ListTile(
                      dense: true,
                      title: Text('${comment['text']}'),
                      subtitle: Text(mine ? 'Siz' : 'Katılımcı'),
                      trailing: mine ? null : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.report case final report?)
                            DemoReportButton.live(
                              label: 'Yayın mesajı',
                              submit: (reason, description) => report(document.id, reason, description),
                            ),
                          if (widget.moderate case final moderate?)
                            if (author is String)
                              PopupMenuButton<String>(
                                tooltip: 'Katılımcıyı yönet',
                                onSelected: (action) => moderate(author, action),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'mute', child: Text('Sustur')),
                                  PopupMenuItem(value: 'unmute', child: Text('Susturmayı kaldır')),
                                  PopupMenuItem(value: 'block', child: Text('Yayından engelle')),
                                ],
                              ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(child: TextField(
                    controller: _text,
                    maxLength: 400,
                    decoration: const InputDecoration(hintText: 'Canlı sohbete yaz', counterText: ''),
                    onSubmitted: (_) => _post(),
                  )),
                  IconButton(
                    onPressed: _posting ? null : _post,
                    tooltip: 'Yayın mesajını gönder',
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Follow extends StatefulWidget {
  const _Follow({super.key, required this.reference});
  final DocumentReference<Map<String, dynamic>> reference;

  @override
  State<_Follow> createState() => _FollowState();
}

class _FollowState extends State<_Follow> {
  late final _updates = widget.reference.snapshots();
  bool _busy = false;

  Future<void> _change(bool following) async {
    setState(() => _busy = true);
    try {
      if (following) {
        await widget.reference.delete();
      } else {
        await widget.reference.set({'createdAt': FieldValue.serverTimestamp()});
      }
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Takip tercihi kaydedilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: _updates,
    builder: (context, snapshot) {
      final following = snapshot.data?.exists;
      if (following == null) return const SizedBox.shrink();
      return TextButton(
        onPressed: _busy ? null : () => _change(following),
        child: Text(following ? 'Takibi bırak' : 'Takip et'),
      );
    },
  );
}
