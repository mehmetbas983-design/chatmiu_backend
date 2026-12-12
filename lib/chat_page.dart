
import 'dart:async';
import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'voice_message_bubble.dart';

import 'chatmiu_theme.dart';

import 'demo_block_button.dart';
import 'chatmiu_environment.dart';
import 'demo_block_list.dart';
import 'demo_contact_profile_page.dart';
import 'demo_report_button.dart';
import 'demo_report_store.dart';
import 'live_demo_chat_page.dart';
import 'live_demo_chat_store.dart';
import 'live_demo_inbox.dart';
import 'chatmiu_match_video.dart';
import 'chatmiu_coin_icon.dart';

const _demoInChatGifts = [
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

const _demoIcebreakerQuestions = [
  'En sevdiğin tatil rotası neresi? ✈️',
  'Seni bu hayatta en çok ne mutlu eder? ✨',
  'Boş zamanlarında yapmaktan en çok keyif aldığın şey ne? 🎨',
  'Güne kahveyle mi başlarsın, çayla mı? ☕',
  'Süper bir gücün olsa hangisi olmasını isterdin? 🦸',
  'Seni anlatan tek bir kelime söylesen ne olurdu? 🌟',
  'Dinlemekten bıkmadığın o şarkı hangisi? 🎵',
  'Şu an dünyada istediğin bir yere gidebilsen neresi olurdu? 🌍',
];

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, this.inbox, this.visualPreview = false});

  final LiveDemoInbox? inbox;
  final bool visualPreview;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  String search = '';
  late final _live = widget.visualPreview ? null : LiveDemoChatStore.forCurrentAccount();
  final Map<DemoContact, int> _unreadCounts = {
    DemoContact.values.firstOrNull ?? DemoContact.deniz: 2,
  };

  @override
  Widget build(BuildContext context) {
    final live = _live;
    if (!widget.visualPreview) {
      if (live == null) return const Center(child: Text('Sohbet oturumu bulunamadı.'));
      return LiveDemoChatPage(store: live, inbox: widget.inbox);
    }
    final filtered = DemoContact.values.where(
      (contact) => contact.label.toLowerCase().contains(search.toLowerCase()),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          onChanged: (value) {
            setState(() => search = value);
          },
          decoration: InputDecoration(
            hintText: 'Sohbet ara...',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            fillColor: ChatmiuTheme.panel,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        if (_live case final live?)
          ListTile(
            leading: const Icon(Icons.forum_outlined, color: ChatmiuTheme.accent),
            title: const Text('Canlı Test Sohbetleri'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => LiveDemoChatPage(store: live, inbox: widget.inbox),
              ),
            ),
          ),
        const SizedBox(height: 24),
        const Text(
          'MESAJLAR',
          style: TextStyle(
            color: Colors.white54,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 12),
        for (final contact in filtered)
          Card(
            color: ChatmiuTheme.panel,
            child: ListTile(
              contentPadding: const EdgeInsets.all(12),
              leading: CircleAvatar(
                radius: 26,
                backgroundColor: ChatmiuTheme.elevatedPanel,
                child: Text(
                  contact.label[0],
                  style: const TextStyle(fontSize: 24),
                ),
              ),
              title: Text(
                contact.label,
                style: TextStyle(
                  fontWeight: (_unreadCounts[contact] ?? 0) > 0 ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              subtitle: Text(
                (_unreadCounts[contact] ?? 0) > 0 ? 'Yeni mesajınız var 💌' : 'Deneme sohbeti',
                style: TextStyle(
                  color: (_unreadCounts[contact] ?? 0) > 0 ? Colors.white : ChatmiuTheme.muted,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ((_unreadCounts[contact] ?? 0) > 0) ...[
                    Badge.count(
                      count: _unreadCounts[contact]!,
                      backgroundColor: const Color(0xFF942074),
                      textColor: Colors.white,
                    ),
                    const SizedBox(width: 8),
                  ],
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: widget.visualPreview ? null : () {
                setState(() {
                  _unreadCounts[contact] = 0;
                });
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => MessagePage(contact: contact),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class MessagePage extends StatefulWidget {
  const MessagePage({
    super.key,
    required this.contact,
    this.blockList,
    this.reportStore,
  });

  final DemoContact contact;
  final DemoBlockList? blockList;
  final DemoReportStore? reportStore;

  @override
  State<MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends State<MessagePage> {
  final controller = TextEditingController();
  final List<String> messages = [];
  late final _blockList = widget.blockList ?? DemoBlockList.forCurrentAccount();
  late final _blockedContacts = _blockList?.watch();

  void sendMessage() {
    final message = controller.text.trim();

    if (message.isEmpty) return;

    setState(() {
      messages.add(message);
    });

    controller.clear();
  }

  @override
  void dispose() {
    _voiceTimer?.cancel();
    _audioRecorder?.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blockList = _blockList;
    if (blockList == null) return _page(_conversation());

    return StreamBuilder<Set<DemoContact>>(
      stream: _blockedContacts,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _page(const Center(
            child: Text('Engelleme durumu kontrol edilemedi.'),
          ));
        }
        final blocked = snapshot.data;
        if (blocked == null) {
          return _page(const Center(child: CircularProgressIndicator()));
        }
        if (blocked.contains(widget.contact)) {
          return _page(const Center(
            child: Text('Bu kullanıcıya mesaj gönderemezsiniz.'),
          ));
        }
        return _page(
          _conversation(),
          onBlock: () => DemoBlockButton.save(
            context, blockList, widget.contact, blocked: true,
          ),
        );
      },
    );
  }

  void _handleCallRequest(bool isVideo) {
    final totalMessages = messages.length;
    if (totalMessages < 10) {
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

    final roomId = 'demo_call_${widget.contact.name}';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Scaffold(
        backgroundColor: ChatmiuTheme.background,
        appBar: AppBar(
          title: Text('${widget.contact.label} ile ${isVideo ? "Görüntülü" : "Sesli"} Görüşme'),
          backgroundColor: ChatmiuTheme.panel,
          foregroundColor: Colors.white,
        ),
        body: MatchVideo(
          roomId: roomId,
          end: () => Navigator.pop(dialogContext),
        ),
      ),
    );
  }

  void _openGiftSheet() {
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
                height: 250,
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.8,
                  ),
                  itemCount: _demoInChatGifts.length,
                  itemBuilder: (context, index) {
                    final gift = _demoInChatGifts[index];
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        setState(() {
                          messages.add('🎁 [Hediye] ${widget.contact.label}\'a ${gift.name} gönderdi! ${gift.emoji} (${gift.price} Coin)');
                        });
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
                  itemCount: _demoIcebreakerQuestions.length,
                  itemBuilder: (context, index) {
                    final question = _demoIcebreakerQuestions[index];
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
                            controller.text = question;
                          });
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ses kaydı için mikrofon izni gereklidir.')),
        );
      }
    }
  }

  Future<void> _stopAndSendVoice() async {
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
      return;
    }

    String audioUrl = localPath;
    try {
      final fileName = 'chat_voices/${DateTime.now().millisecondsSinceEpoch}.m4a';
      final ref = FirebaseStorage.instance.ref().child(fileName);
      await ref.putFile(File(localPath));
      audioUrl = await ref.getDownloadURL();
    } catch (e) {
      debugPrint('Firebase Storage upload error: $e');
    }

    final formattedText = '🎤 Sesli Mesaj (0:${duration.toString().padLeft(2, '0')})|$audioUrl';
    setState(() {
      messages.add(formattedText);
    });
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

  Widget _page(Widget body, {VoidCallback? onBlock}) {
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        backgroundColor: ChatmiuTheme.panel,
        title: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DemoContactProfilePage(
                  contact: widget.contact,
                  blockList: _blockList,
                  reportStore: widget.reportStore,
                ),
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
                  widget.contact.label[0],
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  widget.contact.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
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
                value: 'profile',
                child: const Row(
                  children: [
                    Icon(Icons.person_outline, size: 20),
                    SizedBox(width: 12),
                    Flexible(child: Text('Profili Görüntüle')),
                  ],
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => DemoContactProfilePage(
                        contact: widget.contact,
                        blockList: _blockList,
                        reportStore: widget.reportStore,
                      ),
                    ),
                  );
                },
              ),
              PopupMenuItem(
                value: 'report',
                onTap: () => DemoReportButton.showReport(
                  context,
                  contact: widget.contact,
                  reportStore: widget.reportStore,
                ),
                child: const Text('Raporla'),
              ),
              if (onBlock != null)
                PopupMenuItem(
                  value: 'block',
                  onTap: onBlock,
                  child: const Text('Engelle'),
                ),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: body,
    );
  }

  Widget _conversation() {
    return SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Deneme sohbeti - Gerçek kullanıcı bağlantısı yok.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54),
              ),
            ),
            Expanded(
              child: ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(16),
                itemCount: messages.length,
                itemBuilder: (context, index) {
                  final message =
                  messages[messages.length - 1 - index];

                  return Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      constraints: const BoxConstraints(
                        maxWidth: 280,
                      ),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF942074),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: message.startsWith('🎤')
                          ? VoiceMessageBubble(text: message, outgoing: true)
                          : Text(message),
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              color: ChatmiuTheme.panel,
              child: _isRecordingVoice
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
                            'Ses Kaydedidediliyor... 0:${_voiceSeconds.toString().padLeft(2, '0')}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: _cancelVoiceRecording,
                            child: const Text('İptal', style: TextStyle(color: Colors.white54)),
                          ),
                          IconButton(
                            icon: const Icon(Icons.send_rounded, color: ChatmiuTheme.accent),
                            onPressed: _stopAndSendVoice,
                          ),
                        ],
                      ),
                    )
                  : Row(
                      children: [
                        IconButton(
                          tooltip: 'Hediye Gönder',
                          icon: const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFDE9F)),
                          onPressed: _openGiftSheet,
                        ),
                        IconButton(
                          tooltip: 'Buz Kırıcı Soru Sor',
                          icon: const Icon(Icons.auto_awesome, color: Color(0xFFC48AFF)),
                          onPressed: _openIcebreakersSheet,
                        ),
                        Expanded(
                          child: TextField(
                            controller: controller,
                            onSubmitted: (_) => sendMessage(),
                            decoration: InputDecoration(
                              hintText: 'Mesaj yaz...',
                              filled: true,
                              fillColor: ChatmiuTheme.panel,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(25),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Sesli Mesaj Kaydet',
                          icon: const Icon(Icons.mic_none_outlined, color: ChatmiuTheme.accent),
                          onPressed: _startVoiceRecording,
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          onPressed: sendMessage,
                          icon: const Icon(
                            Icons.send_rounded,
                            color: ChatmiuTheme.accent,
                            size: 26,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
    );
  }
}

