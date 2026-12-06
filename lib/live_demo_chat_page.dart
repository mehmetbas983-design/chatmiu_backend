import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'chatmiu_theme.dart';

import 'chatmiu_environment.dart';
import 'chatmiu_match_service.dart';
import 'demo_presence.dart';
import 'demo_report_button.dart';
import 'live_demo_chat_dates.dart';
import 'live_demo_chat_search.dart';
import 'live_demo_chat_store.dart';
import 'live_demo_inbox.dart';
import 'live_demo_message_history.dart';
import 'chatmiu_translation.dart';
import 'live_demo_typing.dart';
import 'chatmiu_match_video.dart';
import 'coin_purchase_page.dart';
import 'chatmiu_coin_icon.dart';

const _inChatGifts = [
  (emoji: '🌹', name: 'Gül', price: 1),
  (emoji: '❤️', name: 'Kalp', price: 2),
  (emoji: '☕', name: 'Kahve', price: 3),
  (emoji: '🧁', name: 'Kek', price: 5),
  (emoji: '🍫', name: 'Çikolata', price: 8),
  (emoji: '🧸', name: 'Oyuncak Ayı', price: 10),
  (emoji: '🌈', name: 'Gökkuşağı', price: 15),
  (emoji: '🎁', name: 'Sürpriz Kutusu', price: 25),
  (emoji: '💎', name: 'Elmas', price: 35),
  (emoji: '👑', name: 'Taç', price: 50),
];

const _icebreakerQuestions = [
  'En sevdiğin tatil rotası neresi? ✈️',
  'Seni bu hayatta en çok ne mutlu eder? ✨',
  'Boş zamanlarında yapmaktan en çok keyif aldığın şey ne? 🎨',
  'Güne kahveyle mi başlarsın, çayla mı? ☕',
  'Süper bir gücün olsa hangisi olmasını isterdin? 🦸',
  'Seni anlatan tek bir kelime söylesen ne olurdu? 🌟',
  'Dinlemekten bıkmadığın o şarkı hangisi? 🎵',
  'Şu an dünyada istediğin bir yere gidebilsen neresi olurdu? 🌍',
];

class LiveDemoChatPage extends StatefulWidget {
  const LiveDemoChatPage({super.key, required this.store, this.inbox});

  final LiveDemoChatStore store;
  final LiveDemoInbox? inbox;

  @override
  State<LiveDemoChatPage> createState() => _LiveDemoChatPageState();
}

class _LiveDemoChatPageState extends State<LiveDemoChatPage> {
  late var _members = widget.store.watchDirectory();
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    _autoJoin();
  }

  Future<void> _autoJoin() async {
    try {
      await widget.store.enroll();
    } catch (_) {}
  }

  Future<void> _join() async {
    setState(() => _joining = true);
    try {
      await widget.store.enroll();
    } on FirebaseException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.code == 'profile-incomplete'
              ? 'Sohbetlere katılmak için profilinize bir kullanıcı adı ekleyin.'
              : 'Sohbete katılınamadı.')),
        );
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ChatmiuTheme.panel,
        title: const Text('Sohbetler'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _members,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LiveDemoChatRetry(
              message: 'Sohbet listesi yüklenemedi. Bağlantınızı kontrol edin.',
              retry: _retry,
            );
          }
          final directory = snapshot.data;
          if (directory == null) {
            return const Center(child: CircularProgressIndicator(
              semanticsLabel: 'Sohbetler yükleniyor',
            ));
          }
          final members = directory.docs;
          if (!members.any((member) => member.id == widget.store.uid)) {
            if (directory.metadata.isFromCache) {
              return LiveDemoChatRetry(
                message: 'Firestore bağlantısı bekleniyor.',
                retry: _retry,
              );
            }
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Katıldığınızda kullanıcı adınız yetkili sohbet katılımcılarına görünür.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _joining ? null : _join,
                      child: const Text('Sohbetlere Katıl'),
                    ),
                  ],
                ),
              ),
            );
          }

          final inbox = widget.inbox;
          final activePeers = inbox?.activePeers ?? {};
          final peers = members.where((member) {
            if (member.id == widget.store.uid) return false;
            if (member.id == 'chatmiu_system') return true;
            return activePeers.contains(member.id);
          });
          if (peers.isEmpty) {
            return const Center(child: Text('Henüz bir sohbetiniz bulunmuyor.'));
          }
          return inbox == null
              ? _peerList(peers, directory.metadata.isFromCache)
              : ListenableBuilder(
                  listenable: inbox,
                  builder: (context, _) {
                    final currentActive = inbox.activePeers;
                    final filteredPeers = members.where((member) {
                      if (member.id == widget.store.uid) return false;
                      if (member.id == 'chatmiu_system') return true;
                      return currentActive.contains(member.id);
                    });
                    if (filteredPeers.isEmpty) {
                      return const Center(child: Text('Henüz bir sohbetiniz bulunmuyor.'));
                    }
                    return _peerList(filteredPeers, directory.metadata.isFromCache);
                  },
                );
        },
      ),
    );
  }
  void _retry() => setState(() => _members = widget.store.watchDirectory());

  Widget _peerList(Iterable<ChatDocument> peers, bool cached) {
    final inbox = widget.inbox;
    final sorted = peers.toList()
      ..sort((a, b) {
        final byTime = inbox?.comparePeers(a.id, b.id) ?? 0;
        if (byTime != 0) return byTime;
        final byName = (a.data()['label'] as String)
            .compareTo(b.data()['label'] as String);
        return byName != 0 ? byName : a.id.compareTo(b.id);
      });
    final now = DateTime.now();
    final offset = cached ? 1 : 0;
    final indexes = {for (var i = 0; i < sorted.length; i++) sorted[i].id: i + offset};
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: sorted.length + offset,
      findChildIndexCallback: (key) => key is ValueKey<String> ? indexes[key.value] : null,
      itemBuilder: (context, index) {
        if (cached && index == 0) {
          return const ListTile(
            leading: Icon(Icons.cloud_off_outlined),
            title: Text('Çevrim dışı · Son yüklenen sohbetler'),
          );
        }
        final peer = sorted[index - (cached ? 1 : 0)];
        final label = peer.id == 'chatmiu_system'
            ? 'Chatmiu'
            : peer.data()['label'] as String;
        final preview = inbox?.previewFor(peer.id);
        final unread = inbox?.unreadFor(peer.id) ?? 0;
        final date = preview?.time.toDate();
        return Card(
          key: ValueKey(peer.id),
          color: ChatmiuTheme.panel,
          child: ListTile(
            contentPadding: const EdgeInsets.all(12),
            leading: CircleAvatar(
              radius: 26,
              backgroundColor: ChatmiuTheme.elevatedPanel,
              child: Text(
                label.isNotEmpty ? label[0].toUpperCase() : '?',
                style: const TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
            title: Text(label, style: TextStyle(
              fontWeight: unread > 0 ? FontWeight.bold : FontWeight.normal,
            )),
            subtitle: Text(
              preview == null
                  ? 'Henüz mesaj yok.'
                  : '${preview.senderUid == widget.store.uid ? 'Siz · ' : ''}${preview.text}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (date != null)
                  Text(
                    sameChatDay(date, now) ? chatMessageTime(date) : chatDayLabel(date, now),
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DemoPresenceDot(watch: () => widget.store.watchPresence(peer.id)),
                    if (unread > 0) ...[
                      const SizedBox(width: 8),
                      Badge.count(
                        count: unread,
                        backgroundColor: const Color(0xFF942074),
                        textColor: Colors.white,
                      ),
                    ],
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ],
            ),
            onTap: () => _openThread(peer.id, label),
          ),
        );
      },
    );
  }

  Future<void> _openThread(String peer, String label) async {
    final inbox = widget.inbox;
    inbox?.activePeer = peer;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => _LiveThread(
          store: widget.store,
          peer: peer,
          label: label,
        )),
      );
    } finally {
      if (inbox?.activePeer == peer) inbox?.activePeer = null;
    }
  }
}

enum _MessageAction { reply, copy, delete }

class _LiveThread extends StatefulWidget {
  const _LiveThread({
    required this.store,
    required this.peer,
    required this.label,
  });

  final LiveDemoChatStore store;
  final String peer;
  final String label;

  @override
  State<_LiveThread> createState() => _LiveThreadState();
}

class _LiveThreadState extends State<_LiveThread> {
  final _text = TextEditingController();
  final _composerFocus = FocusNode();
  LiveDemoMessage? _reply;
  LiveDemoDraft? _failedDraft;
  bool _typingEnabled = false;
  static const _pageSize = 40;
  int _limit = _pageSize;
  late var _opening = _open();
  late var _block = _watchBlock();
  LiveDemoTypingSession? _typing;
  Stream<LiveDemoHistory>? _history;
  bool _sending = false;
  bool _blocking = false;
  bool? _readReceipts;
  bool _savingReadReceipts = false;
  late final StreamSubscription<LiveDemoChatPrivacy> _privacy;

  @override
  void initState() {
    super.initState();
    _privacy = widget.store.watchPrivacy().listen(
      _setPrivacy,
      onError: (Object _) => _setPrivacy(null),
    );
  }

  Future<CollectionReference<Map<String, dynamic>>> _open() =>
      widget.store.open(widget.peer).timeout(const Duration(seconds: 10));

  Stream<bool> _watchBlock() => widget.store.watchBlock(widget.peer).map((blocked) {
    if (blocked) _typing?.stop();
    return blocked;
  });

  void _retryOpening() {
    setState(() {
      _history = null;
      _opening = _open();
      _block = _watchBlock();
    });
  }

  void _loadHistory(
    CollectionReference<Map<String, dynamic>> messages, {
    bool older = false,
  }) {
    setState(() {
      if (older) _limit += _pageSize;
      _history = widget.store.watchHistory(messages, limit: _limit);
    });
  }

  void _setPrivacy(LiveDemoChatPrivacy? settings) {
    if (!mounted) return;
    final typing = settings?.typing == true;
    if (!typing) _typing?.stop();
    setState(() {
      _readReceipts = settings?.readReceipts;
      _typingEnabled = typing;
    });
  }

  Future<void> _openSearch() async {
    try {
      final messages = await _opening;
      if (!mounted) return;
      _typing?.stop();
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => LiveDemoChatSearch(
          search: (term, current) => widget.store.searchHistory(messages, term, current),
        ),
      ));
    } on FirebaseException {
      if (mounted) _notify('Sohbet geçmişi açılamadı.');
    } on TimeoutException {
      if (mounted) _notify('Firestore bağlantısı bekleniyor.');
    }
  }

  Future<void> _messageActions(
    CollectionReference<Map<String, dynamic>> messages,
    LiveDemoMessage message,
    bool blocked,
  ) async {
    final own = message.senderUid == widget.store.uid && message.createdAt != null;
    final action = await showModalBottomSheet<_MessageAction>(
      context: context,
      backgroundColor: ChatmiuTheme.panel,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!blocked && message.createdAt != null)
              ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('Yanıtla'),
                onTap: () => Navigator.of(context).pop(_MessageAction.reply),
              ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('Kopyala'),
              onTap: () => Navigator.of(context).pop(_MessageAction.copy),
            ),
            if (own)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Mesajı sil'),
                onTap: () => Navigator.of(context).pop(_MessageAction.delete),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _MessageAction.reply:
        setState(() => _reply = message);
        _composerFocus.requestFocus();
      case _MessageAction.copy:
        await Clipboard.setData(ClipboardData(text: message.text));
        if (mounted) _notify('Mesaj kopyalandı.');
      case _MessageAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Mesaj silinsin mi?'),
            content: const Text('Mesaj iki katılımcı için de sohbetten kaldırılacak.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Vazgeç'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Sil'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        try {
          await widget.store.deleteMessage(messages, message.id);
          if (mounted && _reply?.id == message.id) setState(() => _reply = null);
        } on FirebaseException {
          if (mounted) _notify('Mesaj silinemedi.');
        }
    }
  }

  Future<void> _send(CollectionReference<Map<String, dynamic>> messages) async {
    final text = _text.text.trim();
    if (_sending || _failedDraft != null || text.isEmpty) return;

    final draft = widget.store.newDraft(messages, text, _reply?.id);
    _text.clear();
    setState(() => _reply = null);
    await _deliver(messages, draft, retry: false);
  }

  Future<void> _deliver(
    CollectionReference<Map<String, dynamic>> messages,
    LiveDemoDraft draft, {
    required bool retry,
  }) async {
    if (_sending) return;
    _typing?.stop();
    setState(() => _sending = true);
    try {
      await widget.store.send(messages, widget.peer, draft, retry: retry)
          .timeout(const Duration(seconds: 10));
      if (mounted) setState(() => _failedDraft = null);
    } on FirebaseException catch (error) {
      if (mounted) {
        setState(() => _failedDraft = draft);
        if (error.code == 'permission-denied') {
          _notify('Bu sohbete mesaj gönderme izni reddedildi.');
        }
      }
    } on TimeoutException {
      if (mounted) setState(() => _failedDraft = draft);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _setBlocked(bool blocked) async {
    if (_blocking) return;
    _typing?.stop();
    setState(() => _blocking = true);
    try {
      if (blocked) {
        await widget.store.unblock(widget.peer);
      } else {
        await widget.store.block(widget.peer);
      }
    } on FirebaseException {
      if (mounted) _notify(blocked ? 'Engel kaldırılamadı.' : 'Kullanıcı engellenemedi.');
    } finally {
      if (mounted) setState(() => _blocking = false);
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _enableReadReceipts() async {
    if (_savingReadReceipts) return;
    setState(() => _savingReadReceipts = true);
    try {
      await widget.store.enableReadReceipts();
    } on FirebaseException {
      if (mounted) _notify('Okundu bilgisi tercihi kaydedilemedi.');
    } finally {
      if (mounted) setState(() => _savingReadReceipts = false);
    }
  }

  AudioRecorder? _audioRecorder;
  bool _isRecordingVoice = false;
  int _voiceSeconds = 0;
  Timer? _voiceTimer;
  String? _recordedPath;

  Future<void> _startVoiceRecording() async {
    _audioRecorder ??= AudioRecorder();
    if (await _audioRecorder!.hasPermission()) {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _audioRecorder!.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      _recordedPath = path;
      setState(() {
        _isRecordingVoice = true;
        _voiceSeconds = 0;
      });
      _voiceTimer?.cancel();
      _voiceTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        if (_voiceSeconds >= 60) {
          _voiceTimer?.cancel();
        } else {
          setState(() => _voiceSeconds++);
        }
      });
    } else {
      if (mounted) {
        _notify('Ses kaydı için mikrofon izni gereklidir.');
      }
    }
  }

  Future<void> _stopAndSendVoice(CollectionReference<Map<String, dynamic>> messages) async {
    _voiceTimer?.cancel();
    final duration = _voiceSeconds == 0 ? 1 : _voiceSeconds;

    String? localPath;
    try {
      if (_audioRecorder != null && await _audioRecorder!.isRecording()) {
        localPath = await _audioRecorder!.stop();
      }
    } catch (e) {
      debugPrint('Error stopping recorder: $e');
    }
    localPath ??= _recordedPath;

    setState(() {
      _isRecordingVoice = false;
      _voiceSeconds = 0;
      _recordedPath = null;
    });

    if (localPath == null || !File(localPath).existsSync()) {
      _notify('Ses kaydı alınamadı.');
      return;
    }

    String audioUrl = localPath;
    try {
      final fileName = 'chat_voices/${DateTime.now().millisecondsSinceEpoch}_${widget.store.uid}.m4a';
      final ref = FirebaseStorage.instance.ref().child(fileName);
      await ref.putFile(File(localPath));
      audioUrl = await ref.getDownloadURL();
    } catch (e) {
      debugPrint('Firebase Storage upload error: $e. Using local path fallback.');
    }

    final formattedText = '🎤 Sesli Mesaj (0:${duration.toString().padLeft(2, '0')})|$audioUrl';

    final draft = widget.store.newDraft(
      messages,
      formattedText,
      _reply?.id,
    );
    await _deliver(messages, draft, retry: false);
  }

  Future<void> _pickAndSendPhoto(CollectionReference<Map<String, dynamic>> messages) async {
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        if (mounted) _notify('Görsel boyutu 5 MB\'dan küçük olmalıdır.');
        return;
      }

      String imageUrl = file.path;
      try {
        final fileName = 'chat_images/${DateTime.now().millisecondsSinceEpoch}_${widget.store.uid}.jpg';
        final ref = FirebaseStorage.instance.ref().child(fileName);
        await ref.putFile(File(file.path));
        imageUrl = await ref.getDownloadURL();
      } catch (e) {
        debugPrint('Firebase Storage image upload error: $e. Using local path fallback.');
      }

      final formattedText = '🖼️ Görsel|$imageUrl';
      final draft = widget.store.newDraft(messages, formattedText, _reply?.id);
      await _deliver(messages, draft, retry: false);
    } catch (e) {
      debugPrint('Error picking image: $e');
      if (mounted) _notify('Fotoğraf seçilemedi.');
    }
  }

  Future<void> _cancelVoiceRecording() async {
    _voiceTimer?.cancel();
    try {
      if (_audioRecorder != null && await _audioRecorder!.isRecording()) {
        await _audioRecorder!.stop();
      }
    } catch (e) {
      debugPrint('Error cancelling recorder: $e');
    }
    setState(() {
      _isRecordingVoice = false;
      _voiceSeconds = 0;
      _recordedPath = null;
    });
  }

  Future<void> _openGiftSheet(CollectionReference<Map<String, dynamic>> messages) async {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: ChatmiuTheme.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '🎁 Hediye Gönder',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: ChatmiuTheme.muted),
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 275,
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.8,
                  ),
                  itemCount: _inChatGifts.length,
                  itemBuilder: (context, index) {
                    final gift = _inChatGifts[index];
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _sendGift(messages, gift);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: ChatmiuTheme.elevatedPanel,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0x33E7C7FF)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(gift.emoji, style: const TextStyle(fontSize: 26)),
                            const SizedBox(height: 4),
                            Text(
                              gift.name,
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const ChatmiuCoinIcon(size: 10),
                                const SizedBox(width: 2),
                                Text(
                                  '${gift.price}',
                                  style: const TextStyle(color: Color(0xFFFFDE9F), fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendGift(
    CollectionReference<Map<String, dynamic>> messages,
    ({String emoji, String name, int price}) gift,
  ) async {
    try {
      final walletDoc = await FirebaseFirestore.instance.collection('chatmiuWallets').doc(widget.store.uid).get();
      final walletData = walletDoc.data();
      final purchased = (walletData?['purchased'] as num?)?.toInt() ?? 0;
      final bonus = (walletData?['bonus'] as num?)?.toInt() ?? 0;
      final totalCoins = purchased + bonus;

      if (totalCoins < gift.price) {
        if (!mounted) return;
        final buy = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: ChatmiuTheme.elevatedPanel,
            title: const Text('Yetersiz Coin', style: TextStyle(color: Colors.white)),
            content: Text(
              '${gift.name} hediyesini göndermek için ${gift.price} Coin gerekli. Mevcut bakiyeniz: $totalCoins Coin.',
              style: const TextStyle(color: ChatmiuTheme.muted),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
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

      final batch = FirebaseFirestore.instance.batch();
      final senderWalletRef = FirebaseFirestore.instance.collection('chatmiuWallets').doc(widget.store.uid);
      batch.set(senderWalletRef, {'purchased': FieldValue.increment(-gift.price)}, SetOptions(merge: true));

      final recipientWalletRef = FirebaseFirestore.instance.collection('chatmiuWallets').doc(widget.peer);
      batch.set(recipientWalletRef, {'bonus': FieldValue.increment(gift.price)}, SetOptions(merge: true));

      await batch.commit();

      final text = '🎁 [Hediye] ${widget.label}\'a ${gift.name} gönderdi! ${gift.emoji} (${gift.price} Coin)';
      final draft = widget.store.newDraft(messages, text, _reply?.id);
      await _deliver(messages, draft, retry: false);

      if (mounted) {
        _notify('🎉 ${gift.name} hediyesi başarıyla gönderildi!');
      }
    } catch (e) {
      if (mounted) _notify('Hediye gönderilemedi: $e');
    }
  }

  void _openIcebreakersSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: ChatmiuTheme.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '✨ Chatmiu Buz Kırıcı Sorular',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: ChatmiuTheme.muted),
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Sohbeti başlatmak için ilham verici bir soru seçin:',
                style: TextStyle(color: ChatmiuTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _icebreakerQuestions.length,
                  itemBuilder: (context, index) {
                    final question = _icebreakerQuestions[index];
                    return Card(
                      color: ChatmiuTheme.elevatedPanel,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.auto_awesome, color: Color(0xFFC48AFF)),
                        title: Text(question, style: const TextStyle(color: Colors.white, fontSize: 14)),
                        trailing: const Icon(Icons.send_rounded, color: ChatmiuTheme.accent, size: 20),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          setState(() {
                            _text.text = question;
                            _text.selection = TextSelection.fromPosition(TextPosition(offset: question.length));
                          });
                          _composerFocus.requestFocus();
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _voiceTimer?.cancel();
    _audioRecorder?.dispose();
    _typing?.stop();
    unawaited(_privacy.cancel());
    _composerFocus.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _handleCallRequest(bool isVideo) async {
    try {
      final messages = await _opening;
      final snapshot = await messages.get();
      final totalMessages = snapshot.docs.length;

      if (totalMessages < 10) {
        if (!mounted) return;
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: ChatmiuTheme.elevatedPanel,
            title: Row(
              children: [
                Icon(
                  isVideo ? Icons.videocam_off : Icons.phone_disabled,
                  color: const Color(0xFFFFDE9F),
                ),
                const SizedBox(width: 8),
                const Text('Arama Kısıtlaması', style: TextStyle(color: Colors.white)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Onunla ${isVideo ? "görüntülü" : "sesli"} aramada konuşmak için onu biraz daha tanıyın! 💬',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 12),
                Text(
                  'Kadın kullanıcıların güvenliği ve daha kaliteli sohbet için en az 10 karşılıklı mesajlaşma yapılması gereklidir.\n\n'
                  'Şu anki mesaj sayısı: $totalMessages / 10',
                  style: const TextStyle(color: ChatmiuTheme.muted, fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: (totalMessages / 10).clamp(0.0, 1.0),
                    minHeight: 8,
                    backgroundColor: ChatmiuTheme.panel,
                    color: ChatmiuTheme.accent,
                  ),
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074)),
                child: const Text('Anladım, Sohbet Et'),
              ),
            ],
          ),
        );
        return;
      }

      if (!mounted) return;
      final roomId = messages.parent!.id;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => Scaffold(
          backgroundColor: ChatmiuTheme.background,
          appBar: AppBar(
            title: Text('${widget.label} ile ${isVideo ? "Görüntülü" : "Sesli"} Görüşme'),
            backgroundColor: ChatmiuTheme.panel,
            foregroundColor: Colors.white,
          ),
          body: MatchVideo(
            roomId: roomId,
            end: () => Navigator.pop(dialogContext),
          ),
        ),
      );
    } catch (e) {
      if (mounted) _notify('Arama başlatılamadı: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: _block,
      builder: (context, block) {
        final blocked = block.data;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: ChatmiuTheme.panel,
            title: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                showDialog(
                  context: context,
                  builder: (_) => AlertDialog(
                    backgroundColor: ChatmiuTheme.panel,
                    title: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: ChatmiuTheme.elevatedPanel,
                          child: Text(widget.label.isNotEmpty ? widget.label[0] : '?', style: const TextStyle(color: Colors.white)),
                        ),
                        const SizedBox(width: 12),
                        Text(widget.label, style: const TextStyle(color: Colors.white)),
                      ],
                    ),
                    content: const Text(
                      'Bu kullanıcı Chatmiu kullanıcısıdır. Sohbet edebilir, hediye gönderebilir veya arama yapabilirsiniz.',
                      style: TextStyle(color: ChatmiuTheme.muted),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Kapat'),
                      ),
                    ],
                  ),
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: ChatmiuTheme.elevatedPanel,
                    child: Text(
                      widget.label.isNotEmpty ? widget.label[0].toUpperCase() : '?',
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const Text('Aktif', style: TextStyle(fontSize: 11, color: Colors.greenAccent)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  DemoPresenceDot(watch: () => widget.store.watchPresence(widget.peer)),
                ],
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Görüntülü Arama',
                icon: const Icon(Icons.videocam_rounded),
                onPressed: () => _handleCallRequest(true),
              ),
              IconButton(
                tooltip: 'Sesli Arama',
                icon: const Icon(Icons.phone_rounded),
                onPressed: () => _handleCallRequest(false),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded),
                tooltip: 'Diğer Seçenekler',
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'search',
                    child: const Row(
                      children: [
                        Icon(Icons.search, size: 20),
                        SizedBox(width: 12),
                        Text('Sohbette Ara'),
                      ],
                    ),
                    onTap: _openSearch,
                  ),
                  PopupMenuItem(
                    value: 'translation',
                    child: Row(
                      children: [
                        const Icon(Icons.translate, size: 20),
                        const SizedBox(width: 12),
                        const Text('Çeviri Ayarları'),
                      ],
                    ),
                    onTap: () {
                      showDialog<void>(
                        context: context,
                        builder: (_) => AlertDialog(
                          backgroundColor: ChatmiuTheme.panel,
                          title: const Text('Mesaj Çevirisi', style: TextStyle(color: Colors.white)),
                          content: SizedBox(
                            width: 300,
                            child: MessageTranslationSettings(uid: widget.store.uid),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Tamam'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  PopupMenuItem(
                    value: 'report',
                    child: FutureBuilder(
                      future: _opening,
                      builder: (context, opening) {
                        final chatId = opening.data?.parent?.id;
                        if (chatId == null || opening.hasError) return const Text('Rapor Et');
                        return DemoReportButton.live(
                          label: widget.label,
                          submit: (reason, description) =>
                              widget.store.report(chatId, widget.peer, reason, description),
                        );
                      },
                    ),
                  ),
                  if (blocked != null && !block.hasError)
                    PopupMenuItem(
                      value: 'block',
                      child: ListTile(
                        leading: Icon(blocked ? Icons.lock_open : Icons.block),
                        title: Text(blocked ? 'Engeli Kaldır' : 'Kullanıcıyı Engelle'),
                        onTap: () {
                          Navigator.pop(context);
                          _setBlocked(blocked);
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: FutureBuilder<CollectionReference<Map<String, dynamic>>>(
            future: _opening,
            builder: (context, opening) {
              if (opening.hasError || block.hasError) {
                final error = opening.error ?? block.error;
                return LiveDemoChatRetry(
                  message: error is MatchServiceError
                      ? error.message
                      : error is FirebaseException && error.code == 'permission-denied'
                          ? 'Bu sohbete erişim izni reddedildi.'
                          : 'Sohbet açılamadı. Bağlantınızı kontrol edin.',
                  retry: _retryOpening,
                );
              }
              final messages = opening.data;
              if (messages == null || blocked == null) {
                return const Center(child: CircularProgressIndicator(
                  semanticsLabel: 'Sohbet açılıyor',
                ));
              }
              return _thread(messages, blocked);
            },
          ),
        );
      },
    );
  }

  LiveDemoTypingSession _createTypingSession(
    CollectionReference<Map<String, dynamic>> messages,
  ) {
    final session = widget.store.newTypingSession(messages);
    return LiveDemoTypingSession((typing) => widget.store.writeTyping(session, typing));
  }

  Widget _thread(CollectionReference<Map<String, dynamic>> messages, bool blocked) {
    return Column(
      children: [
        Expanded(
          child: LiveDemoMessageHistory(
            history: _history ??= widget.store.watchHistory(messages, limit: _limit),
            uid: widget.store.uid,
            retry: () => _loadHistory(messages),
            loadOlder: () => _loadHistory(messages, older: true),
            limit: _limit,
            markInboxRead: (time) => widget.store.markInboxRead(messages.parent!.id, time),
            readReceipts: _readReceipts == true,
            markRead: (id) => widget.store.markRead(messages, id),
            watchReply: (id) => widget.store.watchReply(messages, id),
            onMessageActions: (message) => _messageActions(messages, message, blocked),
          ),
        ),
        if (!blocked)
          LiveDemoTypingIndicator(
            watch: () => widget.store.watchTyping(messages, widget.peer),
          ),
        if (_readReceipts == false)
          ListTile(
            title: const Text('Okundu bilgisi paylaşımı kapalı.'),
            subtitle: const Text('Açarsanız sohbetlerinizde karşı taraf okundu bilgisini görür.'),
            trailing: TextButton(
              onPressed: _savingReadReceipts ? null : _enableReadReceipts,
              child: const Text('Etkinleştir'),
            ),
          ),
        if (_failedDraft case final draft?)
          ListTile(
            leading: const Icon(Icons.error_outline, color: ChatmiuTheme.accent),
            title: const Text('Mesaj gönderilemedi.'),
            subtitle: Text(draft.text, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: _sending || blocked
                      ? null
                      : () => _deliver(messages, draft, retry: true),
                  child: const Text('Tekrar gönder'),
                ),
                IconButton(
                  tooltip: 'Başarısız gönderimi kaldır',
                  onPressed: _sending ? null : () => setState(() => _failedDraft = null),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        if (!blocked)
          if (_reply case final reply?)
            ListTile(
              leading: const Icon(Icons.reply, color: ChatmiuTheme.accent),
              title: const Text('Yanıtlanan mesaj'),
              subtitle: Text(reply.text, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Yanıtı kaldır',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _reply = null),
              ),
            ),
        if (!blocked && widget.peer != 'chatmiu_system')
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF381F33),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF5A2A50)),
            ),
            child: Row(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFA500),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: Color(0xFFED32B5),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Onunla sohbet etmek için 10 jeton kullanın.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: widget.peer == 'chatmiu_system'
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Chatmiu kanalına mesaj gönderilemez.',
                        style: TextStyle(color: ChatmiuTheme.muted, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : blocked
                    ? const Text('Bu kullanıcıya mesaj gönderemezsiniz.')
                : _isRecordingVoice
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF34172C),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.fiber_manual_record, color: Colors.redAccent, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              'Ses Kaydediliyor... 0:${_voiceSeconds.toString().padLeft(2, '0')}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: _cancelVoiceRecording,
                              child: const Text('İptal', style: TextStyle(color: Colors.white54)),
                            ),
                            IconButton(
                              icon: const Icon(Icons.send_rounded, color: ChatmiuTheme.accent),
                              onPressed: () => _stopAndSendVoice(messages),
                            ),
                          ],
                        ),
                      )
                    : Row(
                        children: [
                          IconButton(
                            tooltip: 'Fotoğraf Gönder',
                            icon: const Icon(Icons.photo_library_rounded, color: ChatmiuTheme.accent),
                            onPressed: () => _pickAndSendPhoto(messages),
                          ),
                          IconButton(
                            tooltip: 'Hediye Gönder',
                            icon: const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFDE9F)),
                            onPressed: () => _openGiftSheet(messages),
                          ),
                          IconButton(
                            tooltip: 'Buz Kırıcı Soru Sor',
                            icon: const Icon(Icons.auto_awesome, color: Color(0xFFC48AFF)),
                            onPressed: _openIcebreakersSheet,
                          ),
                          Expanded(
                            child: TextField(
                              controller: _text,
                              focusNode: _composerFocus,
                              maxLength: 2000,
                              onChanged: (value) {
                                if (!_typingEnabled) return;
                                final typing = _typing ??= _createTypingSession(messages);
                                typing.changed(value);
                              },
                              onSubmitted: (_) => _send(messages),
                              decoration: const InputDecoration(
                                hintText: 'Mesaj yaz...',
                                counterText: '',
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Sesli Mesaj Kaydet',
                            icon: const Icon(Icons.mic_none_outlined, color: ChatmiuTheme.accent),
                            onPressed: _startVoiceRecording,
                          ),
                          IconButton(
                            tooltip: 'Mesaj Gönder',
                            onPressed: _sending || _failedDraft != null
                                ? null
                                : () => _send(messages),
                            icon: const Icon(Icons.send_rounded),
                          ),
                        ],
                      ),
          ),
        ),
      ],
    );
  }

}
