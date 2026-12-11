import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart' as rtc;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chatmiu_data.dart';
import 'chatmiu_environment.dart';
import 'chatmiu_theme.dart';
import 'chatmiu_wallet_page.dart';

class ChatmiuLiveRoom extends StatefulWidget {
  const ChatmiuLiveRoom({super.key, this.broadcast});
  final ChatmiuDocument? broadcast;

  @override
  State<ChatmiuLiveRoom> createState() => _ChatmiuLiveRoomState();
}

class _ChatmiuLiveRoomState extends State<ChatmiuLiveRoom> {
  static const _mediaUrl = String.fromEnvironment('CHATMIU_MEDIA_URL');
  static final _server = Uri.tryParse(_mediaUrl.isNotEmpty
      ? _mediaUrl
      : 'https://chatmiu-backend.onrender.com/broadcast');
  late final _auth = FirebaseAuth.instance;
  late final _uid = _auth.currentUser?.uid;
  rtc.Room? _room;
  rtc.LocalVideoTrack? _localVideoTrack;
  rtc.LocalAudioTrack? _localAudioTrack;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _listing;
  rtc.EventsListener<rtc.RoomEvent>? _events;
  final _title = TextEditingController();
  final _commentController = TextEditingController();

  String _category = 'chat';
  bool _camera = true;
  bool _microphone = true;
  bool _changingMedia = false;
  bool _frontCamera = true;
  bool _postingComment = false;

  static const _categories = {
    'chat': 'Sohbet', 'music': 'Müzik', 'games': 'Oyun', 'other': 'Diğer',
  };

  String? _roomId;
  String? _error;
  bool _busy = false;
  bool _reconnecting = false;
  bool _ended = false;
  int _attempt = 0;
  bool _ageRequired = false;
  bool _agePending = false;
  bool _ageBusy = false;
  late final AppLifecycleListener _ageLifecycle;

  bool get _host => widget.broadcast == null;
  bool get _configured => true;

  final List<(int id, String emoji, double xOffset, DateTime time)> _floatingItems = [];

  void _spawnGiftAnimation(String emoji) {
    setState(() {
      _floatingItems.add((
        DateTime.now().microsecondsSinceEpoch,
        emoji,
        (DateTime.now().millisecond % 200) - 100.0,
        DateTime.now(),
      ));
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _floatingItems.removeWhere((item) => DateTime.now().difference(item.$4).inSeconds >= 3);
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _roomId = widget.broadcast?.id;
    _ageLifecycle = AppLifecycleListener(onResume: () {
      if (_agePending) unawaited(_verifyAge(checkOnly: true));
    });
    if (!_host && _configured) {
      _listing = widget.broadcast!.reference.snapshots(includeMetadataChanges: true)
          .listen((snapshot) {
        if (mounted && !_ended && !snapshot.metadata.isFromCache && !snapshot.exists) {
          _end();
        }
      }, onError: (Object _) {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_connect());
      });
    }
  }

  Future<Map<String, dynamic>> _call(String path, Map<String, dynamic> payload) async {
    final account = _auth.currentUser;
    if (account == null || account.uid != _uid) throw const _MediaError('Oturum sona erdi.');
    final idToken = await account.getIdToken();
    if (idToken == null || idToken.isEmpty) throw const _MediaError('Oturum doğrulanamadı.');
    final server = _server;
    if (server == null || !server.hasAuthority ||
        (ChatmiuEnvironment.cloud && server.scheme != 'https')) {
      throw const _MediaError('Medya sunucusu adresi tanımlı değil.');
    }
    final response = await http.post(
      server.replace(path: '${server.path.replaceFirst(RegExp(r'/$'), '')}$path'),
      headers: {
        'Authorization': 'Bearer $idToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 12));
    final decoded = response.headers['content-type']?.contains('application/json') == true
        ? jsonDecode(response.body) : null;
    final fields = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    if (fields['code'] == 'adult-verification-required') {
      throw const _MediaError('Canlı yayın için yaş doğrulaması gerekiyor.', ageRequired: true);
    }
    if (fields['code'] == 'age-verification-unavailable') {
      throw const _MediaError('Yaş doğrulama hizmeti henüz etkin değil.');
    }
    if (fields['code'] == 'age-verification-busy') {
      throw const _MediaError('Doğrulama hazırlanıyor. Biraz sonra tekrar dene.');
    }
    if (fields['code'] == 'creator-verification-required') {
      throw const _MediaError('Yayıncı adı veya ülke bilgisi eksik ya da geçersiz.');
    }
    if (fields['code'] == 'invalid-broadcast-details') {
      throw const _MediaError('Geçerli bir yayın başlığı ve kategori girin.');
    }
    if (response.statusCode == 403) {
      throw const _MediaError('Bu yayına erişim izniniz yok.');
    }
    if (response.statusCode != 200) {
      throw const _MediaError('Yayın servisine bağlanılamadı.');
    }
    return fields;
  }

  Future<void> _verifyAge({required bool checkOnly}) async {
    if (_ageBusy || _ended) return;
    setState(() => _ageBusy = true);
    try {
      final result = await _call(checkOnly ? '/age/status' : '/age/start', {});
      if (!mounted || _ended) return;
      final status = result['status'];
      if (status == 'verified') {
        setState(() {
          _ageRequired = false;
          _agePending = false;
          _error = _host ? 'Yaşın doğrulandı. Yayını başlatabilirsin.' : null;
        });
        if (!_host) unawaited(_connect());
      } else if (status == 'pending') {
        setState(() {
          _agePending = true;
          _error = 'Yoti adımını tamamladıktan sonra bu ekrana dön.';
        });
        if (!checkOnly) {
          final value = result['url'];
          final url = value is String ? Uri.tryParse(value) : null;
          if (url == null || url.origin != 'https://age.yoti.com' ||
              url.userInfo.isNotEmpty ||
              !await launchUrl(url, mode: LaunchMode.externalApplication)) {
            throw const _MediaError('Yoti doğrulama sayfası açılamadı.');
          }
        }
      } else {
        setState(() {
          _agePending = false;
          _error = status == 'expired'
              ? 'Doğrulama oturumu sona erdi. Tekrar başlatabilirsin.'
              : 'Yaş doğrulaması tamamlanamadı.';
        });
      }
    } on _MediaError catch (error) {
      if (mounted && !_ended) setState(() => _error = error.message);
    } catch (_) {
      if (mounted && !_ended) setState(() => _error = 'Yaş doğrulama servisine bağlanılamadı.');
    } finally {
      if (mounted) setState(() => _ageBusy = false);
    }
  }

  Widget _ageAction() => FilledButton(
    onPressed: _ageBusy ? null : () => _verifyAge(checkOnly: _agePending),
    child: Text(_ageBusy
        ? 'Doğrulama kontrol ediliyor…'
        : _agePending ? 'Doğrulamayı Kontrol Et' : 'Yaşımı Doğrula'),
  );

  Future<void> _connect() async {
    if (_busy || _ended || !_configured) return;
    final attempt = ++_attempt;
    setState(() {
      _error = null;
      _busy = true;
    });
    final room = rtc.Room();
    rtc.LocalVideoTrack? camera;
    rtc.LocalAudioTrack? microphone;
    String? grantedRoom;
    var adopted = false;
    try {
      await _release();
      if (!mounted || attempt != _attempt) return;
      final grant = await _call('/token', {
        'role': _host ? 'host' : 'viewer',
        'room': _host ? null : widget.broadcast!.id,
        if (_host) ...{'title': _title.text.trim(), 'category': _category},
      });
      final roomId = grant['room'];
      final token = grant['token'];
      if (roomId is String && _host) grantedRoom = roomId;
      final signal = ChatmiuEnvironment.cloud
          ? ChatmiuEnvironment.videoServer(grant['url'])
          : grant['url'];
      if (roomId is! String || roomId.isEmpty ||
          (!_host && roomId != widget.broadcast!.id) ||
          signal is! String || token is! String || token.isEmpty) {
        throw const _MediaError('Yayın odası bilgileri doğrulanamadı.');
      }
      if (!mounted || attempt != _attempt) return;
      await room.connect(signal, token).timeout(const Duration(seconds: 15));
      if (!mounted || attempt != _attempt) return;
      if (_host) {
        final publisher = room.localParticipant;
        if (publisher == null) throw const _MediaError('Yayın odasına katılınamadı.');
        camera = await rtc.LocalVideoTrack.createCameraTrack(
          const rtc.CameraCaptureOptions(cameraPosition: rtc.CameraPosition.front),
        );
        microphone = await rtc.LocalAudioTrack.create();
        if (!mounted || attempt != _attempt) return;
        await publisher.publishVideoTrack(camera);
        await publisher.publishAudioTrack(microphone);
      }
      if (!mounted || attempt != _attempt) return;
      room.addListener(_refresh);
      _events = room.createListener()
        ..on<rtc.RoomReconnectingEvent>((_) {
          if (mounted && identical(_room, room)) setState(() => _reconnecting = true);
        })
        ..on<rtc.RoomReconnectedEvent>((_) {
          if (mounted && identical(_room, room)) setState(() => _reconnecting = false);
        })
        ..on<rtc.RoomDisconnectedEvent>((_) {
          if (mounted && identical(_room, room)) {
            setState(() {
              _reconnecting = false;
              _error = 'Yayın bağlantısı kesildi.';
            });
          }
        });
      setState(() {
        _room = room;
        _roomId = roomId;
        _localVideoTrack = camera;
        _localAudioTrack = microphone;
        _camera = true;
        _frontCamera = true;
        _microphone = true;
      });
      adopted = true;
    } on _MediaError catch (error) {
      if (mounted && attempt == _attempt) {
        setState(() {
          _error = error.message;
          _ageRequired = error.ageRequired;
        });
      }
    } catch (_) {
      if (mounted && attempt == _attempt) {
        setState(() => _error = _host
          ? 'Yayın başlatılamadı. Bağlantıyı ve kamera/mikrofon izinlerini kontrol edin.'
          : 'Yayın bağlantısı kurulamadı.');
      }
    } finally {
      if (!adopted) {
        try {
          await camera?.dispose();
          await microphone?.dispose();
        } finally {
          await _closeRoom(room);
          if (grantedRoom != null) await _endOnServer(grantedRoom);
        }
      }
      if (mounted && attempt == _attempt) setState(() => _busy = false);
    }
  }

  Future<void> _toggleMedia({required bool camera}) async {
    if (!_host || _changingMedia) return;
    setState(() => _changingMedia = true);
    try {
      if (camera) {
        final enabled = !_camera;
        if (_localVideoTrack != null) {
          if (enabled) {
            await _localVideoTrack!.unmute();
          } else {
            await _localVideoTrack!.mute();
          }
        }
        if (mounted) setState(() => _camera = enabled);
      } else {
        final enabled = !_microphone;
        if (_localAudioTrack != null) {
          if (enabled) {
            await _localAudioTrack!.unmute();
          } else {
            await _localAudioTrack!.mute();
          }
        }
        if (mounted) setState(() => _microphone = enabled);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kamera veya mikrofon ayarı değiştirilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _changingMedia = false);
    }
  }

  Future<void> _switchCamera() async {
    if (_changingMedia || _localVideoTrack == null) return;
    setState(() => _changingMedia = true);
    try {
      final newPosition = _frontCamera ? rtc.CameraPosition.back : rtc.CameraPosition.front;
      await _localVideoTrack!.restartTrack(
        rtc.CameraCaptureOptions(cameraPosition: newPosition),
      );
      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kamera değiştirilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _changingMedia = false);
    }
  }

  Future<void> _sendLiveComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _postingComment || _roomId == null || _uid == null) return;
    setState(() => _postingComment = true);
    try {
      final userDoc = await FirebaseFirestore.instance.collection('users').doc(_uid).get();
      final uData = userDoc.data() ?? {};
      final name = uData['username'] as String? ??
          uData['name'] as String? ??
          uData['displayName'] as String? ??
          _auth.currentUser?.displayName ??
          'Kullanıcı';

      await FirebaseFirestore.instance
          .collection('chatmiuLive')
          .doc(_roomId)
          .collection('comments')
          .add({
        'authorUid': _uid,
        'authorName': name,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });
      _commentController.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('⚠️ Mesaj gönderilemedi: $e')));
      }
    } finally {
      if (mounted) setState(() => _postingComment = false);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _endOnServer(String id) async {
    try {
      await _call('/end', {'room': id});
    } catch (_) {
      // Server cleanup fallback
    }
  }

  Future<void> _closeRoom(rtc.Room room) async {
    try {
      await room.disconnect();
    } catch (_) {
    } finally {
      try {
        await room.dispose();
      } catch (_) {}
    }
  }

  Future<void> _release() async {
    final room = _room;
    _room = null;
    final events = _events;
    _events = null;

    try {
      await _localVideoTrack?.stop();
      await _localVideoTrack?.dispose();
      _localVideoTrack = null;
      await _localAudioTrack?.stop();
      await _localAudioTrack?.dispose();
      _localAudioTrack = null;
    } catch (_) {}

    if (room == null) return;
    room.removeListener(_refresh);
    try {
      await events?.dispose();
    } catch (_) {
    } finally {
      await _closeRoom(room);
    }
  }

  void _end() {
    final id = _roomId;
    setState(() {
      _attempt++;
      _ended = true;
      _busy = false;
      _reconnecting = false;
    });
    unawaited(_release());
    if (_host && id != null) {
      unawaited(_endOnServer(id));
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _attempt++;
    _ageLifecycle.dispose();
    _title.dispose();
    _commentController.dispose();
    unawaited(_listing?.cancel());
    final id = _roomId;
    unawaited(_release());
    if (_host && id != null && !_ended) {
      unawaited(_endOnServer(id));
    }
    super.dispose();
  }

  rtc.VideoTrack? _video() {
    if (_host && _localVideoTrack != null && _camera) {
      return _localVideoTrack;
    }
    final room = _room;
    final hostUid = widget.broadcast?.data()['hostUid'];
    final rtc.Participant<rtc.TrackPublication>? participant = _host
        ? room?.localParticipant
        : room?.remoteParticipants.values
            .where((remote) => remote.identity == hostUid).firstOrNull;
    for (final publication in participant?.videoTrackPublications ?? const <rtc.TrackPublication>[]) {
      if (publication.track case final rtc.VideoTrack track when !publication.muted) {
        return track;
      }
    }
    return null;
  }

  void _showHostProfileModal(BuildContext context, String hostName, String? hostUid) {
    showModalBottomSheet(
      context: context,
      backgroundColor: ChatmiuTheme.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: const Color(0xFF942074),
              child: Text(
                hostName.isNotEmpty ? hostName[0].toUpperCase() : 'Y',
                style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 12),
            Text(hostName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)),
            const SizedBox(height: 4),
            const Text('🔴 Canlı Yayın Sahibi', style: TextStyle(color: ChatmiuTheme.muted, fontSize: 13)),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                final data = ChatmiuData.current();
                if (data != null) {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => ChatmiuAccountPage(data: data, title: hostName)));
                }
              },
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074)),
              child: const Text('Profili Görüntüle', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final video = _video();
    final broadcastData = widget.broadcast?.data();
    final broadcastTitle = broadcastData?['title'] as String? ?? _title.text.trim();
    final hostUid = broadcastData?['hostUid'] as String? ?? _uid;

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: hostUid != null ? FirebaseFirestore.instance.collection('users').doc(hostUid).snapshots() : null,
      builder: (context, userSnap) {
        final uData = userSnap.data?.data();
        final hostName = uData?['username'] as String? ??
            uData?['name'] as String? ??
            uData?['displayName'] as String? ??
            broadcastData?['hostName'] as String? ??
            'Yayıncı';

        return Scaffold(
          backgroundColor: Colors.black,
          body: _ended
              ? const Center(child: Text('Yayın sona erdi.', style: TextStyle(color: Colors.white, fontSize: 18)))
              : (_host && _roomId == null)
                  ? SafeArea(child: _setup())
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        // 1. Full Screen Video Feed (TikTok / Instagram Live Style)
                        Positioned.fill(
                          child: video != null
                              ? FittedBox(
                                  fit: BoxFit.cover,
                                  clipBehavior: Clip.hardEdge,
                                  child: SizedBox(
                                    width: MediaQuery.of(context).size.width,
                                    height: MediaQuery.of(context).size.height,
                                    child: rtc.VideoTrackRenderer(video),
                                  ),
                                )
                              : Container(
                                  color: const Color(0xFF19141F),
                                  child: Center(
                                    child: _status(),
                                  ),
                                ),
                        ),

                        // 2. Top & Bottom Gradient Overlay for readability
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withOpacity(0.7),
                                    Colors.transparent,
                                    Colors.transparent,
                                    Colors.black.withOpacity(0.8),
                                  ],
                                  stops: const [0.0, 0.22, 0.6, 1.0],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // 3. Floating Gift Animations Overlay
                        for (final item in _floatingItems)
                          Positioned(
                            bottom: 140,
                            right: 20,
                            child: _AnimatedFloatingEmoji(key: ValueKey(item.$1), emoji: item.$2, xOffset: item.$3),
                          ),

                        // 4. TikTok Style Top Header
                        Positioned(
                          top: MediaQuery.of(context).padding.top + 8,
                          left: 14,
                          right: 14,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Host Info Pill (Clickable -> Opens Profile Modal)
                              GestureDetector(
                                onTap: () => _showHostProfileModal(context, hostName, hostUid),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0x99000000),
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(color: Colors.white24, width: 0.8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircleAvatar(
                                        radius: 15,
                                        backgroundColor: const Color(0xFF942074),
                                        child: Text(
                                          hostName.isNotEmpty ? hostName[0].toUpperCase() : 'Y',
                                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            hostName,
                                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                                          ),
                                          Row(
                                            children: [
                                              Container(width: 6, height: 6, decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle)),
                                              const SizedBox(width: 4),
                                              Text(
                                                broadcastTitle.isNotEmpty ? broadcastTitle : 'CANLI YAYIN',
                                                style: const TextStyle(color: Color(0xFFFF80AB), fontSize: 10, fontWeight: FontWeight.bold),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              // Top Action Icons
                              Row(
                                children: [
                                  if (_host && _room != null && !_ended) ...[
                                    IconButton(
                                      onPressed: _changingMedia ? null : _switchCamera,
                                      icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white, size: 24),
                                      tooltip: 'Kamerayı Değiştir',
                                    ),
                                    IconButton(
                                      onPressed: _changingMedia ? null : () => _toggleMedia(camera: false),
                                      icon: Icon(_microphone ? Icons.mic : Icons.mic_off, color: _microphone ? Colors.white : Colors.red, size: 24),
                                      tooltip: _microphone ? 'Sesi Kapat' : 'Sesi Aç',
                                    ),
                                  ],
                                  IconButton(
                                    onPressed: _end,
                                    icon: const Icon(Icons.close, color: Colors.white, size: 28),
                                    tooltip: 'Yayını Kapat',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // 5. TikTok Style Live Overlay Chat Box & Bottom Control Bar
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: EdgeInsets.fromLTRB(14, 8, 14, MediaQuery.of(context).viewInsets.bottom + 12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Live Chat Comments Stream Box
                                if (_roomId != null)
                                  SizedBox(
                                    height: 180,
                                    width: MediaQuery.of(context).size.width * 0.78,
                                    child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                                      stream: FirebaseFirestore.instance
                                          .collection('chatmiuLive')
                                          .doc(_roomId)
                                          .collection('comments')
                                          .orderBy('createdAt', descending: true)
                                          .limit(40)
                                          .snapshots(),
                                      builder: (context, commentSnap) {
                                        final comments = commentSnap.data?.docs ?? [];
                                        if (comments.isEmpty) {
                                          return const Align(
                                            alignment: Alignment.bottomLeft,
                                            child: Padding(
                                              padding: EdgeInsets.only(bottom: 8),
                                              child: Text('💬 Canlı sohbete ilk yorumu yazın!', style: TextStyle(color: Colors.white70, fontSize: 12)),
                                            ),
                                          );
                                        }

                                        return ListView.builder(
                                          reverse: true,
                                          padding: EdgeInsets.zero,
                                          itemCount: comments.length,
                                          itemBuilder: (context, index) {
                                            final cData = comments[index].data();
                                            final cAuthor = cData['authorName'] as String? ?? 'Katılımcı';
                                            final cText = cData['text'] as String? ?? '';
                                            final isHostComment = cData['authorUid'] == broadcastData?['hostUid'] || (_host && cData['authorUid'] == _uid);

                                            return Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 3),
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black54,
                                                    borderRadius: BorderRadius.circular(12),
                                                  ),
                                                  child: RichText(
                                                    text: TextSpan(
                                                      children: [
                                                        TextSpan(
                                                          text: '$cAuthor: ',
                                                          style: TextStyle(
                                                            color: isHostComment ? const Color(0xFFFFD54F) : const Color(0xFFC7A0FA),
                                                            fontWeight: FontWeight.bold,
                                                            fontSize: 13,
                                                          ),
                                                        ),
                                                        TextSpan(text: cText, style: const TextStyle(color: Colors.white, fontSize: 13)),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        );
                                      },
                                    ),
                                  ),

                                const SizedBox(height: 10),

                                // Bottom Input Field & Gift Action Button
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _commentController,
                                        style: const TextStyle(color: Colors.white, fontSize: 14),
                                        decoration: InputDecoration(
                                          hintText: 'Canlı sohbete yorum yaz...',
                                          hintStyle: const TextStyle(color: Colors.white60, fontSize: 13),
                                          filled: true,
                                          fillColor: const Color(0x66000000),
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                                        ),
                                        onSubmitted: (_) => _sendLiveComment(),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      onPressed: _postingComment ? null : _sendLiveComment,
                                      icon: const Icon(Icons.send, color: Color(0xFFC7A0FA)),
                                      tooltip: 'Yorum Gönder',
                                    ),
                                    IconButton(
                                      onPressed: () => _spawnGiftAnimation(['🎁', '🌹', '👑', '💎', '🚀'][DateTime.now().second % 5]),
                                      icon: const Icon(Icons.card_giftcard, color: Colors.amber, size: 28),
                                      tooltip: 'Hediye Gönder',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
        );
      },
    );
  }

  Widget _setup() => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.all(24),
    children: [
      const Icon(Icons.live_tv_outlined, size: 54, color: Color(0xFFFFA4DE)),
      const SizedBox(height: 16),
      const Text('🔴 Canlı Yayın Başlat', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
      const SizedBox(height: 16),
      TextField(
        controller: _title,
        maxLength: 80,
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(
          labelText: 'Yayın Başlığı',
          labelStyle: TextStyle(color: ChatmiuTheme.muted),
          filled: true,
          fillColor: Color(0x33FFFFFF),
          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: _category,
        style: const TextStyle(color: Colors.white),
        dropdownColor: ChatmiuTheme.panel,
        decoration: const InputDecoration(
          labelText: 'Kategori',
          labelStyle: TextStyle(color: ChatmiuTheme.muted),
          filled: true,
          fillColor: Color(0x33FFFFFF),
          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
        ),
        items: [
          for (final entry in _categories.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value, style: const TextStyle(color: Colors.white))),
        ],
        onChanged: (value) {
          if (value != null) setState(() => _category = value);
        },
      ),
      const SizedBox(height: 20),
      Text(_error ?? 'Kamera ve mikrofon izni yalnızca yayın başlatılırken istenir.', style: const TextStyle(color: ChatmiuTheme.muted, fontSize: 12), textAlign: TextAlign.center),
      const SizedBox(height: 16),
      if (_ageRequired)
        _ageAction()
      else FilledButton(
        onPressed: !_busy && _title.text.trim().isNotEmpty ? _connect : null,
        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074), padding: const EdgeInsets.symmetric(vertical: 14)),
        child: Text(
          _busy ? 'Yayın bağlantısı kuruluyor…' : 'Yayını Başlat',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
    ],
  );

  Widget _status() {
    if (_busy || _reconnecting) return const CircularProgressIndicator();
    if (_error != null || (_host && _room == null)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_error ?? 'Başlattığınızda kamera ve mikrofon izni istenir.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
          const SizedBox(height: 12),
          if (_ageRequired)
            _ageAction()
          else FilledButton(
            onPressed: _connect,
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074)),
            child: Text(_error == null ? 'Yayını Başlat' : 'Tekrar Bağlan'),
          ),
        ],
      );
    }
    return const Text('Yayın görüntüsü bekleniyor...', style: TextStyle(color: Colors.white));
  }
}

class _MediaError implements Exception {
  const _MediaError(this.message, {this.ageRequired = false});
  final String message;
  final bool ageRequired;
}

class _AnimatedFloatingEmoji extends StatelessWidget {
  const _AnimatedFloatingEmoji({super.key, required this.emoji, required this.xOffset});
  final String emoji;
  final double xOffset;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(seconds: 3),
      builder: (context, value, child) {
        return Transform.translate(
          offset: Offset(xOffset * (1 - value), -value * 240),
          child: Opacity(
            opacity: (1.0 - value).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.8 + (value * 0.8),
              child: Text(emoji, style: const TextStyle(fontSize: 42)),
            ),
          ),
        );
      },
    );
  }
}
