import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'live_demo_chat_dates.dart';
import 'chatmiu_translation.dart';
import 'live_demo_chat_store.dart';
import 'voice_message_bubble.dart';

class LiveDemoMessageHistory extends StatefulWidget {
  const LiveDemoMessageHistory({
    super.key,
    required this.history,
    required this.uid,
    required this.readReceipts,
    required this.markRead,
    this.markInboxRead,
    this.retry,
    this.loadOlder,
    this.limit,
    this.watchReply,
    this.onMessageActions,
  });

  final Stream<LiveDemoHistory> history;
  final String uid;
  final bool readReceipts;
  final Future<void> Function(String id) markRead;
  final Future<void> Function(Timestamp through)? markInboxRead;
  final VoidCallback? retry;
  final VoidCallback? loadOlder;
  final int? limit;
  final Stream<String?> Function(String id)? watchReply;
  final ValueChanged<LiveDemoMessage>? onMessageActions;

  @override
  State<LiveDemoMessageHistory> createState() => _LiveDemoMessageHistoryState();
}

class _LiveDemoMessageHistoryState extends State<LiveDemoMessageHistory>
    with WidgetsBindingObserver {
  final _reading = <String>{};
  Timestamp? _markedThrough;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _isCurrent(BuildContext context) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        ModalRoute.of(context)?.isCurrent == true;
  }

  Future<void> _markRead(LiveDemoMessage message) async {
    try {
      await widget.markRead(message.id);
    } on FirebaseException {
      // Another signed-in device may already have updated this receipt.
    } finally {
      _reading.remove(message.id);
    }
  }

  Future<void> _markInboxRead(Timestamp latest) async {
    final mark = widget.markInboxRead;
    final previous = _markedThrough;
    if (mark == null || previous != null && latest.compareTo(previous) <= 0) return;
    _markedThrough = latest;
    try {
      await mark(latest);
    } on FirebaseException {
      if (_markedThrough == latest) _markedThrough = previous;
    }
  }

  void _markVisible(LiveDemoHistory history) {
    final latest = history.messages
        .map((message) => message.createdAt)
        .whereType<Timestamp>()
        .firstOrNull;
    if (latest != null) unawaited(_markInboxRead(latest));

    if (!widget.readReceipts) return;
    for (final message in history.messages) {
      if (message.recipientUid == widget.uid &&
          message.createdAt != null &&
          !message.hasReadReceipt &&
          _reading.add(message.id)) {
        unawaited(_markRead(message));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<LiveDemoHistory>(
      stream: widget.history,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LiveDemoChatRetry(
            message: 'Mesajlar yüklenemedi. Yerel bağlantınızı kontrol edin.',
            retry: widget.retry,
          );
        }
        final history = snapshot.data;
        if (history == null) {
          return const Center(child: CircularProgressIndicator(
            semanticsLabel: 'Mesajlar yükleniyor',
          ));
        }

        if (!history.cached && _isCurrent(context)) _markVisible(history);

        final messages = history.messages;
        if (messages.isEmpty) {
          return history.cached
              ? LiveDemoChatRetry(
                  message: 'Yerel Firestore bağlantısı bekleniyor.',
                  retry: widget.retry,
                )
              : const Center(child: Text('Henüz mesaj yok.'));
        }
        final hasOlder = widget.loadOlder != null && messages.length == widget.limit;
        final now = DateTime.now();
        final indices = {for (var i = 0; i < messages.length; i++) messages[i].id: i};
        return Column(
          children: [
            if (history.cached)
              const ListTile(
                leading: Icon(Icons.cloud_off_outlined),
                title: Text('Çevrim dışı · Son yüklenen mesajlar'),
              ),
            Expanded(
              child: ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(16),
                itemCount: messages.length + (hasOlder ? 1 : 0),
                findChildIndexCallback: (key) => key is ValueKey<String> ? indices[key.value] : null,
                itemBuilder: (context, index) {
                  if (index == messages.length) {
                    return Center(
                      child: TextButton(
                        onPressed: history.cached ? null : widget.loadOlder,
                        child: const Text('Eski mesajları yükle'),
                      ),
                    );
                  }
                  final message = messages[index];
                  final date = message.createdAt?.toDate();
                  final older = index + 1 < messages.length
                      ? messages[index + 1].createdAt?.toDate()
                      : null;
                  final dayStart = date != null && (older == null || !sameChatDay(date, older));
                  return Column(
                    key: ValueKey(message.id),
                    children: [
                      if (dayStart)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            chatDayLabel(date, now),
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ),
                      _bubble(
                        message,
                        date,
                        quote: indices[message.replyTo] != null
                            ? messages[indices[message.replyTo]!].text
                            : null,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _bubble(LiveDemoMessage message, DateTime? date, {String? quote}) {
    final outgoing = message.senderUid == widget.uid;
    final status = message.readAt != null ? 'Okundu' : 'Okunmadı';
    final time = date == null ? 'Gönderiliyor' : chatMessageTime(date);
    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Card(
        color: outgoing ? const Color(0xFF59368B) : const Color(0xFF241C40),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (message.replyTo case final replyId?)
                if (quote != null)
                  _quote(quote)
                else if (widget.watchReply case final watch?)
                  _ReplyPreview(key: ValueKey(replyId), id: replyId, watch: watch),
              if (message.text.startsWith('🎤'))
                VoiceMessageBubble(text: message.text, outgoing: outgoing)
              else if (message.text.startsWith('🖼️ Görsel|'))
                _ImageMessageBubble(text: message.text)
              else if (outgoing)
                Text(message.text)
              else
                TranslatableMessage(uid: widget.uid, text: message.text),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$time${outgoing && date != null ? ' • $status' : ''}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  if (widget.onMessageActions case final actions?)
                    IconButton(
                      tooltip: 'Mesaj işlemleri',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.more_horiz, size: 18),
                      onPressed: () => actions(message),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _quote(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(color: Color(0xFFDCCAFF), fontSize: 12),
  ),
);

class _ReplyPreview extends StatefulWidget {
  const _ReplyPreview({super.key, required this.id, required this.watch});

  final String id;
  final Stream<String?> Function(String id) watch;

  @override
  State<_ReplyPreview> createState() => _ReplyPreviewState();
}

class _ReplyPreviewState extends State<_ReplyPreview> {
  late final _reply = widget.watch(widget.id);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<String?>(
      stream: _reply,
      builder: (context, snapshot) => _quote(
        snapshot.hasError
            ? 'Yanıtlanan mesaj kullanılamıyor.'
            : snapshot.data ?? (snapshot.connectionState == ConnectionState.waiting
                ? 'Yanıtlanan mesaj yükleniyor'
                : 'Yanıtlanan mesaj silinmiş.'),
      ),
    );
  }
}

class LiveDemoChatRetry extends StatelessWidget {
  const LiveDemoChatRetry({super.key, required this.message, this.retry});

  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, color: Color(0xFFB78AFF)),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (retry != null)
              TextButton(onPressed: retry, child: const Text('Tekrar dene')),
          ],
        ),
      ),
    );
  }
}

class _ImageMessageBubble extends StatelessWidget {
  const _ImageMessageBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final parts = text.split('|');
    final url = parts.length > 1 ? parts[1] : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 220, maxHeight: 220),
          child: url.startsWith('http')
              ? Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Text('[Görsel yüklenemedi]'))
              : (File(url).existsSync()
                  ? Image.file(File(url), fit: BoxFit.cover)
                  : const Text('[Görsel]')),
        ),
      ),
    );
  }
}

