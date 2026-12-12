import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:livekit_client/livekit_client.dart' as rtc;
import 'package:material_ui/material_ui.dart';

import 'chatmiu_data.dart';
import 'chatmiu_environment.dart';
import 'chatmiu_match_service.dart';
import 'chatmiu_theme.dart';

List<Map<String, dynamic>> _parseSeats(dynamic rawSeats) {
  final List<Map<String, dynamic>> result = [];
  if (rawSeats is List) {
    for (var item in rawSeats) {
      if (item is Map) {
        result.add(Map<String, dynamic>.from(item));
      } else {
        result.add(<String, dynamic>{});
      }
    }
  }
  while (result.length < 8) {
    result.add(<String, dynamic>{});
  }
  return result;
}

void showCreateVoiceRoomModal(BuildContext context) {
  final titleController = TextEditingController();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: ChatmiuTheme.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('🎙️ Yeni Sesli Oda Oluştur', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          TextField(
            controller: titleController,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              hintText: 'Oda Başlığı (Örn: Gece Sohbetleri & Müzik)...',
              hintStyle: TextStyle(color: ChatmiuTheme.muted),
              filled: true,
              fillColor: Color(0x33FFFFFF),
              border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () async {
              final title = titleController.text.trim();
              if (title.isEmpty) return;
              final user = FirebaseAuth.instance.currentUser;
              if (user == null) return;

              final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
              final uData = userDoc.data() ?? {};
              final hostName = uData['username'] as String? ??
                  uData['name'] as String? ??
                  uData['displayName'] as String? ??
                  user.displayName ??
                  (user.email != null && user.email!.contains('@') ? user.email!.split('@').first : 'Oda Sahibi');
              final userGender = uData['declaredGender'] as String? ?? 'male';

              final initialSeats = List.generate(8, (index) {
                if (index == 0) {
                  return {
                    'uid': user.uid,
                    'name': hostName,
                    'gender': userGender,
                    'isMuted': true,
                  };
                }
                return {};
              });

              final roomRef = await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').add({
                'title': title,
                'hostUid': user.uid,
                'hostName': hostName,
                'createdAt': FieldValue.serverTimestamp(),
                'participantsCount': 0,
                'seats': initialSeats,
              });

              if (context.mounted) {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (_) => VoiceRoomDetailPage(roomId: roomRef.id, roomTitle: title)));
              }
            },
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074)),
            child: const Text('Odayı Başlat', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    ),
  );
}

class VoiceRoomsView extends StatelessWidget {
  const VoiceRoomsView({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('chatmiuVoiceRooms').orderBy('createdAt', descending: true).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Odalar yüklenemedi.', style: TextStyle(color: Colors.white)));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.mic_none, size: 64, color: ChatmiuTheme.accent),
                  const SizedBox(height: 16),
                  const Text('Aktif Sesli Oda Yok', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text('Sağ alttaki butona basarak ilk sesli odayı aç ve sohbete başla!', textAlign: TextAlign.center, style: TextStyle(color: ChatmiuTheme.muted)),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => showCreateVoiceRoomModal(context),
                    icon: const Icon(Icons.mic),
                    label: const Text('Oda Oluştur'),
                  ),
                ],
              ),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            return Card(
              color: ChatmiuTheme.panel,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF942074),
                  child: Icon(Icons.mic, color: Colors.white),
                ),
                title: Text(data['title'] ?? 'Sesli Oda', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                subtitle: Text('Yayıncı: ${data['hostName'] ?? 'Bilinmiyor'} • 👥 ${data['participantsCount'] ?? 1} kişi', style: const TextStyle(color: ChatmiuTheme.muted)),
                trailing: FilledButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VoiceRoomDetailPage(roomId: doc.id, roomTitle: data['title'] ?? 'Sesli Oda'))),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074), padding: const EdgeInsets.symmetric(horizontal: 16)),
                  child: const Text('Katıl'),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class VoiceRoomDetailPage extends StatefulWidget {
  const VoiceRoomDetailPage({super.key, required this.roomId, required this.roomTitle});
  final String roomId;
  final String roomTitle;

  @override
  State<VoiceRoomDetailPage> createState() => _VoiceRoomDetailPageState();
}

class _VoiceRoomDetailPageState extends State<VoiceRoomDetailPage> {
  bool _isMuted = true;
  bool _connectingAudio = false;
  bool _changingMic = false;
  bool _canSpeak = false;
  bool _closing = false;
  String? _audioError;
  rtc.Room? _media;
  rtc.EventsListener<rtc.RoomEvent>? _speakerEvents;
  bool _changingPhoto = false;
  late final _roomRef = FirebaseFirestore.instance
      .collection('chatmiuVoiceRooms').doc(widget.roomId);
  late final _roomUpdates = _roomRef.snapshots();
  late final _joinEntry = _roomRef.collection('messages').doc();
  bool _joinAnnounced = false;

  Future<void> _announceJoin() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || _joinAnnounced || _closing) return;
    _joinAnnounced = true;
    try {
      await ChatmiuData.announceRoomJoin(entry: _joinEntry, uid: uid, live: false);
    } catch (_) {
      _joinAnnounced = false;
      if (mounted) debugPrint('Sesli odaya katılım mesajı kaydedilemedi.');
    }
  }
  final _msgController = TextEditingController();
  DateTime? _lastMessageTime;
  bool _sendingMessage = false;

  @override
  void initState() {
    super.initState();
    _incrementParticipants(1);
    unawaited(_connectAudio());
  }

  @override
  void dispose() {
    _closing = true;
    unawaited(_releaseAudio());
    _vacateSeatIfSitting();
    _incrementParticipants(-1);
    _msgController.dispose();
    super.dispose();
  }

  Future<void> _incrementParticipants(int delta) async {
    try {
      await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).update({
        'participantsCount': FieldValue.increment(delta),
      });
    } catch (_) {}
  }

  Future<void> _vacateSeatIfSitting() async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentUid == null) return;
    try {
      await _roomRef.firestore.runTransaction((transaction) async {
        final room = await transaction.get(_roomRef);
        if (!room.exists) return;
        final seats = _parseSeats(room.data()?['seats']);
        final index = seats.indexWhere((seat) => seat['uid'] == currentUid);
        if (index < 0) return;
        seats[index] = {};
        transaction.update(_roomRef, {'seats': seats});
      });
    } catch (_) {}
  }

  void _showSpinWheelModal(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => const _SpinWheelDialog(),
    );
  }

  void _refreshAudio() {
    if (mounted && !_closing) setState(() {});
  }

  Future<void> _disposeAudioRoom(rtc.Room room) async {
    try {
      await room.disconnect();
    } finally {
      await room.dispose();
    }
  }

  Future<void> _releaseAudio() async {
    final room = _media;
    final speakerEvents = _speakerEvents;
    _media = null;
    _speakerEvents = null;
    await speakerEvents?.dispose();
    if (room == null) return;
    room.removeListener(_refreshAudio);
    await _disposeAudioRoom(room);
  }

  Future<void> _connectAudio() async {
    if (_connectingAudio || _closing) return;
    setState(() {
      _connectingAudio = true;
      _audioError = null;
      _isMuted = true;
    });
    rtc.Room? pendingRoom;
    try {
      await _releaseAudio();
      final grant = await MatchService.request('/voice-room-token', {
        'roomId': widget.roomId,
      });
      if (!mounted || _closing) return;
      final server = ChatmiuEnvironment.videoServer(grant['url']);
      final token = grant['token'];
      if (server == null || token is! String || token.isEmpty ||
          grant['room'] != 'chatmiu-voice-${widget.roomId}') {
        throw StateError('Ses odası doğrulanamadı.');
      }

      final room = rtc.Room();
      pendingRoom = room;
      await room.connect(server, token).timeout(const Duration(seconds: 15));
      if (!mounted || _closing) return;
      room.addListener(_refreshAudio);
      _speakerEvents = room.createListener()
        ..on<rtc.ActiveSpeakersChangedEvent>((_) => _refreshAudio())
        ..on<rtc.RoomDisconnectedEvent>((event) {
          if (!mounted || _closing) return;
          if (event.reason == rtc.DisconnectReason.participantRemoved) {
            final route = ModalRoute.of(context);
            if (route == null || !route.isActive) return;
            _showAudioMessage('Oda sahibi sizi odadan çıkardı.');
            final navigator = Navigator.of(context);
            navigator.popUntil((candidate) => candidate == route);
            navigator.pop();
          }
        });
      _media = room;
      _canSpeak = grant['canSpeak'] == true;
      pendingRoom = null;
      unawaited(_announceJoin());
    } catch (_) {
      if (mounted && !_closing) {
        _audioError = 'Ses bağlantısı kurulamadı.';
      }
    } finally {
      if (mounted && !_closing) {
        setState(() => _connectingAudio = false);
      }
      if (pendingRoom != null) await _disposeAudioRoom(pendingRoom);
    }
  }

  Future<void> _toggleMic(List<Map<String, dynamic>> seats, String? currentUid) async {
    if (_changingMic || _connectingAudio || currentUid == null) return;
    if (!seats.any((seat) => seat['uid'] == currentUid)) {
      _showAudioMessage('Konuşmak için önce bir koltuğa oturun.');
      return;
    }
    final enable = !(_media?.localParticipant?.isMicrophoneEnabled() ?? false);
    setState(() => _changingMic = true);
    try {
      if (enable && (!_canSpeak || _media?.connectionState != rtc.ConnectionState.connected)) {
        await _connectAudio();
      }
      if (!mounted || _closing) return;
      final participant = _media?.localParticipant;
      if (participant == null || (enable && !_canSpeak)) {
        _showAudioMessage('Mikrofon açılamadı. Ses bağlantısını kontrol edin.');
        return;
      }

      await participant.setMicrophoneEnabled(enable);
      final muted = !participant.isMicrophoneEnabled();
      if (!mounted || _closing) return;
      setState(() => _isMuted = muted);
      await _roomRef.firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(_roomRef);
        if (!snapshot.exists) return;
        final current = _parseSeats(snapshot.data()?['seats']);
        final index = current.indexWhere((seat) => seat['uid'] == currentUid);
        if (index < 0) return;
        current[index]['isMuted'] = muted;
        transaction.update(_roomRef, {'seats': current});
      });
    } catch (_) {
      if (mounted && !_closing) {
        _showAudioMessage('Mikrofon değiştirilemedi. Mikrofon iznini ve bağlantıyı kontrol edin.');
      }
    } finally {
      if (mounted && !_closing) setState(() => _changingMic = false);
    }
  }

  void _showAudioMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _muteAfterLeavingSeat() async {
    final participant = _media?.localParticipant;
    if (participant == null || !participant.isMicrophoneEnabled()) return;
    try {
      await participant.setMicrophoneEnabled(false);
    } catch (_) {
      await _releaseAudio();
    }
    if (mounted && !_closing) setState(() => _isMuted = true);
  }

  Future<void> _sendRoomMessage() async {
    final text = _msgController.text.trim();
    final user = FirebaseAuth.instance.currentUser;
    if (_sendingMessage || text.isEmpty || user == null) return;
    final now = DateTime.now();
    final lastMessageTime = _lastMessageTime;
    if (lastMessageTime != null &&
        now.difference(lastMessageTime) < const Duration(milliseconds: 1500)) {
      _showAudioMessage('Lütfen biraz yavaş yazın.');
      return;
    }

    setState(() => _sendingMessage = true);
    try {
      final profile = await _roomRef.firestore.collection('users').doc(user.uid).get();
      final data = profile.data();
      final name = data?['username'] as String? ??
          data?['name'] as String? ??
          data?['displayName'] as String? ??
          user.displayName ??
          'Kullanıcı';

      await _roomRef.collection('messages').add({
        'uid': user.uid,
        'authorName': name,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });
      _lastMessageTime = DateTime.now();
      if (mounted && _msgController.text.trim() == text) {
        _msgController.clear();
      }
    } catch (_) {
      if (mounted) _showAudioMessage('Oda mesajı gönderilemedi. Tekrar deneyin.');
    } finally {
      if (mounted) setState(() => _sendingMessage = false);
    }
  }

  Future<void> _showRoomMembers() async {
    try {
      final result = await MatchService.request('/voice-room-token', {
        'roomId': widget.roomId,
        'action': 'list',
      });
      if (!mounted || _closing) return;
      final members = (result['participants'] as List).whereType<Map<String, dynamic>>()
          .where((member) => member['uid'] is String).toList();
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: ChatmiuTheme.panel,
        builder: (sheetContext) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('Odadaki kullanıcılar')),
              if (members.isEmpty)
                const ListTile(title: Text('Odada başka kullanıcı yok.')),
              for (final member in members)
                ListTile(
                  title: Text(member['name'] as String? ?? 'Katılımcı'),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Kullanıcıyı yönet',
                    onSelected: (action) {
                      Navigator.pop(sheetContext);
                      unawaited(_moderateRoomMember(
                        member['uid'] as String,
                        member['name'] as String? ?? 'Katılımcı',
                        action,
                      ));
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'kick', child: Text('Odadan At')),
                      PopupMenuItem(value: 'block', child: Text('Tekrar Girişini Engelle')),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    } catch (_) {
      if (mounted && !_closing) _showAudioMessage('Katılımcılar yüklenemedi.');
    }
  }

  Future<void> _moderateRoomMember(String uid, String name, String action) async {
    final blocking = action == 'block';
    final label = blocking ? 'Tekrar Girişini Engelle' : 'Odadan At';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(label),
        content: Text(blocking
            ? '$name odadan çıkarılacak ve bu odaya tekrar giremeyecek.'
            : '$name odadan çıkarılacak. Daha sonra tekrar katılabilir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(label)),
        ],
      ),
    );
    if (confirmed != true || !mounted || _closing) return;
    try {
      final result = await MatchService.request('/voice-room-token', {
        'roomId': widget.roomId,
        'action': action,
        'target': uid,
      });
      if (result['removed'] != true) throw StateError('İşlem doğrulanamadı.');
      if (mounted && !_closing) {
        _showAudioMessage(blocking ? '$name için bu odaya giriş engellendi.' : '$name odadan çıkarıldı.');
      }
    } catch (_) {
      if (mounted && !_closing) _showAudioMessage('İşlem tamamlanamadı. Tekrar deneyin.');
    }
  }

  Future<void> _confirmExitOrCloseRoom(BuildContext context, bool isHost) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ChatmiuTheme.panel,
        title: Text(isHost ? '🔴 Odayı Kapat' : '🚪 Odadan Ayrıl', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(
          isHost
              ? 'Odayı sonlandırmak istediğinizden emin misiniz? Tüm katılımcıların oda bağlantısı kesilecektir.'
              : 'Sesli odadan ayrılmak istiyor musunuz?',
          style: const TextStyle(color: ChatmiuTheme.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç', style: TextStyle(color: ChatmiuTheme.muted)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: isHost ? Colors.red : const Color(0xFF942074)),
            child: Text(isHost ? 'Odayı Kapat' : 'Ayrıl', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      if (isHost) {
        try {
          await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).delete();
        } catch (_) {}
      } else {
        await _vacateSeatIfSitting();
      }
      if (context.mounted) {
        Navigator.pop(context);
      }
    }
  }

  static const _reactions = ['👏', '❤️', '😂', '🔥'];

  Future<void> _updateOwnSeat(
    String uid,
    void Function(Map<String, dynamic>) change, {
    Map<String, dynamic>? newSeat,
  }) async {
    if (_closing || FirebaseAuth.instance.currentUser?.uid != uid) return;
    await _roomRef.firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(_roomRef);
      if (!snapshot.exists || _closing) return;
      final seats = _parseSeats(snapshot.data()?['seats']);
      var index = seats.indexWhere((seat) => seat['uid'] == uid);
      if (index < 0 && newSeat != null) {
        index = seats.indexWhere((seat) => seat['uid'] == null);
        if (index < 0) throw StateError('Oda koltukları dolu.');
        seats[index] = newSeat;
      }
      if (index < 0) return;
      change(seats[index]);
      transaction.update(_roomRef, {'seats': seats});
    });
  }

  Future<Uint8List?> _readSeatPhoto(String uid) async {
    if (const bool.fromEnvironment('CHATMIU_STORAGE_PROFILE_PHOTOS')) {
      try {
        final bytes = await FirebaseStorage.instance
            .ref('profilePhotos/$uid/avatar').getData(1024 * 1024);
        if (bytes != null) return bytes;
      } on FirebaseException catch (error) {
        if (error.code != 'object-not-found') rethrow;
      }
    }
    final profile = await _roomRef.firestore.collection('users').doc(uid).get();
    final photo = profile.data()?['profileImage'];
    return photo is Blob ? photo.bytes : null;
  }

  Future<void> _changeSeatPhoto(String uid, {bool remove = false, bool gallery = false}) async {
    if (_changingPhoto) return;
    _changingPhoto = true;
    try {
      if (remove) {
        await _updateOwnSeat(uid, (seat) => seat.remove('photo'));
        return;
      }

      Uint8List? bytes;
      if (gallery) {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 512, maxHeight: 512,
        );
        if (picked == null) return;
        bytes = await picked.readAsBytes();
      } else {
        bytes = await _readSeatPhoto(uid);
      }
      if (!mounted || _closing) return;
      if (bytes == null) {
        _showAudioMessage('Profil fotoğrafınız yok. Galeriden bir fotoğraf seçebilirsiniz.');
        return;
      }

      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          if (width <= 128 && height <= 128) return ui.TargetImageSize(width: width, height: height);
          return width >= height ? const ui.TargetImageSize(width: 128)
              : const ui.TargetImageSize(height: 128);
        },
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
          if (png == null || png.lengthInBytes > 72 * 1024) {
            throw const FormatException('Oda fotoğrafı hazırlanamadı.');
          }
          final photo = Blob(png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
          final profile = (await _roomRef.firestore.collection('users').doc(uid).get()).data();
          final name = profile?['username'] as String? ??
              profile?['name'] as String? ??
              FirebaseAuth.instance.currentUser?.displayName ?? 'Katılımcı';
          await _updateOwnSeat(uid, (seat) => seat['photo'] = photo, newSeat: {
            'uid': uid,
            'name': name,
            'gender': profile?['declaredGender'] as String? ?? 'male',
            'isMuted': true,
          });
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } on StateError {
      if (mounted && !_closing) _showAudioMessage('Boş koltuk yok. Bir koltuk boşalınca tekrar deneyin.');
    } catch (_) {
      if (mounted && !_closing) _showAudioMessage('Koltuk fotoğrafı değiştirilemedi.');
    } finally {
      _changingPhoto = false;
    }
  }

  Future<void> _sendReaction(String uid, String emoji) async {
    try {
      await _updateOwnSeat(uid, (seat) {
        seat['reaction'] = emoji;
        seat['reactedAt'] = DateTime.now().millisecondsSinceEpoch;
      });
    } catch (_) {
      if (mounted && !_closing) _showAudioMessage('Tepki gönderilemedi.');
    }
  }

  void _onSeatTap(int index, List<Map<String, dynamic>> seats, String? hostUid, String? currentUid) async {
    if (currentUid == null) return;
    final seat = index < seats.length ? seats[index] : {};
    final occupantUid = seat['uid'] as String?;
    final occupantName = seat['name'] as String?;
    final isOccupied = occupantUid != null;

    if (!isOccupied) {
      // Sit down on empty seat
      final userDoc = await FirebaseFirestore.instance.collection('users').doc(currentUid).get();
      final uData = userDoc.data() ?? {};
      final name = uData['username'] as String? ??
          uData['name'] as String? ??
          uData['displayName'] as String? ??
          FirebaseAuth.instance.currentUser?.displayName ??
          'Kullanıcı';
      final userGender = uData['declaredGender'] as String? ?? 'male';

      if (!mounted || _closing) return;
      try {
        await _roomRef.firestore.runTransaction((transaction) async {
          final room = await transaction.get(_roomRef);
          if (!room.exists || _closing) return;
          final currentSeats = _parseSeats(room.data()?['seats']);
          if (currentSeats[index]['uid'] != null) throw StateError('Koltuk dolu.');
          final previous = currentSeats.indexWhere((seat) => seat['uid'] == currentUid);
          final presentation = previous < 0 ? <String, dynamic>{} : currentSeats[previous];
          if (previous >= 0) currentSeats[previous] = {};
          currentSeats[index] = {
            ...presentation,
            'uid': currentUid,
            'name': name,
            'gender': userGender,
            'isMuted': _isMuted,
          };
          transaction.update(_roomRef, {'seats': currentSeats});
        });
      } catch (_) {
        if (mounted && !_closing) _showAudioMessage('Koltuk alınamadı. Başka bir koltuk seçin.');
      }
    } else if (occupantUid == currentUid) {
      // Tap own seat
      showModalBottomSheet(
        context: context,
        backgroundColor: ChatmiuTheme.panel,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (context) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Koltuk #${index + 1} (${occupantName ?? 'Siz'})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 16),
              ListTile(
                leading: Icon(_isMuted ? Icons.mic_off : Icons.mic, color: _isMuted ? Colors.red : Colors.green),
                title: Text(_isMuted ? 'Mikrofonu Aç' : 'Mikrofonu Kapat', style: const TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(context);
                  _toggleMic(seats, currentUid);
                },
              ),
              ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: const Text('Profil fotoğrafımı odada göster'),
                onTap: () {
                  Navigator.pop(context);
                  unawaited(_changeSeatPhoto(currentUid));
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Koltuk için galeriden fotoğraf seç'),
                onTap: () {
                  Navigator.pop(context);
                  unawaited(_changeSeatPhoto(currentUid, gallery: true));
                },
              ),
              if (seat['photo'] is Blob)
                ListTile(
                  leading: const Icon(Icons.hide_image_outlined),
                  title: const Text('Koltuk fotoğrafını kaldır'),
                  onTap: () {
                    Navigator.pop(context);
                    unawaited(_changeSeatPhoto(currentUid, remove: true));
                  },
                ),
              ListTile(
                leading: const Icon(Icons.event_seat, color: Colors.orange),
                title: const Text('Koltuktan Kalk', style: TextStyle(color: Colors.white)),
                onTap: () async {
                  Navigator.pop(context);
                  final updatedSeats = List<Map<String, dynamic>>.from(seats);
                  updatedSeats[index] = {};
                  try {
                    await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).update({
                      'seats': updatedSeats,
                    });
                  } catch (_) {}
                },
              ),
            ],
          ),
        ),
      );
    } else {
      // Tap another user's seat
      final isHost = currentUid == hostUid;
      showModalBottomSheet(
        context: context,
        backgroundColor: ChatmiuTheme.panel,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (context) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: const Color(0xFF942074),
                child: Text(occupantName != null && occupantName.isNotEmpty ? occupantName[0].toUpperCase() : '?', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 12),
              Text(occupantName ?? 'Kullanıcı', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 4),
              Text(occupantUid == hostUid ? '👑 Oda Sahibi (Kürsü)' : '🎙️ Konuşmacı', style: const TextStyle(color: ChatmiuTheme.muted, fontSize: 13)),
              const SizedBox(height: 16),
              if (isHost && occupantUid != hostUid)
                ListTile(
                  leading: const Icon(Icons.person_remove, color: Colors.red),
                  title: const Text('Kullanıcıyı Koltuktan İndir', style: TextStyle(color: Colors.red)),
                  onTap: () async {
                    Navigator.pop(context);
                    final updatedSeats = List<Map<String, dynamic>>.from(seats);
                    updatedSeats[index] = {};
                    try {
                      await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).update({
                        'seats': updatedSeats,
                      });
                    } catch (_) {}
                  },
                ),
            ],
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _vacateSeatIfSitting();
        }
      },
      child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _roomUpdates,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Scaffold(
              appBar: AppBar(title: Text(widget.roomTitle)),
              body: const Center(child: Text('Oda bilgileri yüklenemedi.')),
            );
          }
          if (snapshot.hasData && !snapshot.data!.exists) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_closing) {
                _closing = true;
                unawaited(_releaseAudio());
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ℹ️ Oda sonlandırıldı.')));
                Navigator.pop(context);
              }
            });
            return Scaffold(
              backgroundColor: ChatmiuTheme.background,
              body: const Center(child: Text('Oda sonlandırıldı...', style: TextStyle(color: Colors.white))),
            );
          }

          final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
          final bottomPadding = MediaQuery.paddingOf(context).bottom;
          final roomData = snapshot.data?.data();
          final hostUid = roomData?['hostUid'] as String?;
          final isHost = currentUid != null && currentUid == hostUid;
          final seats = _parseSeats(roomData?['seats']);
          if (roomData != null && !seats.any((seat) => seat['uid'] == currentUid) &&
              _media?.localParticipant?.isMicrophoneEnabled() == true) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_closing) unawaited(_muteAfterLeavingSeat());
            });
          }

          return Scaffold(
            backgroundColor: ChatmiuTheme.background,
            appBar: AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(roomData?['title'] ?? widget.roomTitle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text('Yayıncı: ${roomData?['hostName'] ?? 'Oda Sahibi'}', style: const TextStyle(fontSize: 11, color: ChatmiuTheme.muted)),
                ],
              ),
              backgroundColor: ChatmiuTheme.panel,
              foregroundColor: Colors.white,
              actions: [
                IconButton(
                  onPressed: () => _showSpinWheelModal(context),
                  icon: const Icon(Icons.casino, color: Colors.amber, size: 26),
                  tooltip: 'Sesli Oda Şans Çarkı (Çarkıfelek)',
                ),
                if (isHost)
                  IconButton(
                    tooltip: 'Odadaki kullanıcıları yönet',
                    onPressed: _showRoomMembers,
                    icon: const Icon(Icons.manage_accounts_outlined),
                  ),
                if (currentUid != null)
                  PopupMenuButton<String>(
                    tooltip: 'Koltuk fotoğrafı',
                    icon: const Icon(Icons.add_a_photo_outlined),
                    onSelected: (choice) => _changeSeatPhoto(currentUid, gallery: choice == 'gallery'),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'profile', child: Text('Profil fotoğrafımla koltuğa geç')),
                      PopupMenuItem(value: 'gallery', child: Text('Galeriden koltuk fotoğrafı seç')),
                    ],
                  ),
                IconButton(
                  onPressed: () => _confirmExitOrCloseRoom(context, isHost),
                  icon: Icon(isHost ? Icons.power_settings_new : Icons.logout, color: isHost ? Colors.redAccent : Colors.white, size: 26),
                  tooltip: isHost ? 'Odayı Kapat / Sonlandır' : 'Odadan Ayrıl',
                ),
              ],
            ),
            body: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF351C46), Color(0xFF171027), Color(0xFF2D183C)],
                ),
              ),
              child: Column(
              children: [
                if (_connectingAudio)
                  const LinearProgressIndicator()
                else if (_media?.connectionState != rtc.ConnectionState.connected)
                  TextButton.icon(
                    onPressed: _connectAudio,
                    icon: const Icon(Icons.refresh),
                    label: Text(_audioError ?? 'Ses bağlantısı kesildi. Yeniden bağlan'),
                  ),
                if (!keyboardOpen)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final seatHeight = (constraints.maxWidth / 4)
                          .clamp(78.0, 108.0).toDouble();
                      return SizedBox(
                        height: seatHeight * 2 + 20,
                        child: GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            crossAxisSpacing: 4,
                            mainAxisSpacing: 8,
                            mainAxisExtent: seatHeight,
                          ),
                          itemCount: seats.length,
                          itemBuilder: (context, index) {
                            final seat = seats[index];
                            final uid = seat['uid'];
                            return _VoiceSeat(
                              seat: seat,
                              isHost: uid != null && uid == hostUid,
                              speaking: uid != null && (_media?.activeSpeakers
                                  .any((speaker) => speaker.identity == uid) ?? false),
                              onTap: () => _onSeatTap(index, seats, hostUid, currentUid),
                            );
                          },
                        ),
                      );
                    },
                  ),

                const Divider(color: Color(0x33FFFFFF), height: 1),

                // Room Chat / Comments Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    children: const [
                      Icon(Icons.chat_bubble_outline, color: ChatmiuTheme.muted, size: 16),
                      SizedBox(width: 6),
                      Text('Oda sohbeti', style: TextStyle(color: ChatmiuTheme.muted, fontSize: 12, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),

                // Room Chat Messages Stream
                Expanded(
                  child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: FirebaseFirestore.instance
                        .collection('chatmiuVoiceRooms')
                        .doc(widget.roomId)
                        .collection('messages')
                        .orderBy('createdAt', descending: true)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Center(child: Text('Mesajlar yüklenemedi.', style: TextStyle(color: ChatmiuTheme.muted)));
                      }
                      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                      final docs = snapshot.data!.docs;

                      if (docs.isEmpty) {
                        return const Center(
                          child: Text('💬 Henüz mesaj yok. İlk mesajı yazın!', style: TextStyle(color: ChatmiuTheme.muted, fontSize: 13)),
                        );
                      }

                      return ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final msg = docs[index].data();
                          final author = msg['authorName'] ?? 'Kullanıcı';
                          if (msg['kind'] == 'join') {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Text('$author odaya katıldı',
                                style: const TextStyle(color: Color(0xFFE2C6FA), fontSize: 13)),
                            );
                          }
                          final text = msg['text'] ?? '';
                          final isMe = currentUid != null && msg['uid'] == currentUid;

                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isMe ? const Color(0x40942074) : const Color(0x22FFFFFF),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: RichText(
                                  text: TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '$author: ',
                                        style: TextStyle(
                                          color: isMe ? const Color(0xFFFFD54F) : const Color(0xFFC7A0FA),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                      TextSpan(text: text, style: const TextStyle(color: Colors.white, fontSize: 13)),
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

                // Bottom Bar: Mic Toggle & Chat Input
                Container(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + bottomPadding),
                  color: ChatmiuTheme.panel,
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: _connectingAudio || _changingMic
                      ? null
                      : () => _toggleMic(seats, currentUid),
                        icon: Icon(_isMuted ? Icons.mic_off : Icons.mic, color: _isMuted ? Colors.red : Colors.green, size: 28),
                        tooltip: _isMuted ? 'Mikrofon Kapalı (Açmak için dokunun)' : 'Mikrofon Açık (Kapatmak için dokunun)',
                      ),
                      if (currentUid != null && seats.any((seat) => seat['uid'] == currentUid))
                        PopupMenuButton<String>(
                          tooltip: 'Emoji tepkisi gönder',
                          icon: const Icon(Icons.emoji_emotions_outlined, color: Color(0xFFFFC1A3)),
                          onSelected: (emoji) => _sendReaction(currentUid, emoji),
                          itemBuilder: (_) => [
                            for (final emoji in _reactions)
                              PopupMenuItem(value: emoji, child: Text(emoji)),
                          ],
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _msgController,
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            hintText: 'Odaya mesaj yaz...',
                            hintStyle: TextStyle(color: ChatmiuTheme.muted),
                            filled: true,
                            fillColor: Color(0x33FFFFFF),
                            border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
                            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          ),
                          onSubmitted: (_) => _sendRoomMessage(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: _sendingMessage ? null : _sendRoomMessage,
                        icon: const Icon(Icons.send, color: Color(0xFF942074)),
                      ),
                    ],
                  ),
                ),
              ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _VoiceSeat extends StatelessWidget {
  const _VoiceSeat({
    required this.seat,
    required this.isHost,
    required this.speaking,
    required this.onTap,
  });

  final Map<String, dynamic> seat;
  final bool isHost;
  final bool speaking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final occupied = seat['uid'] is String;
    final muted = seat['isMuted'] == true;
    final name = seat['name'] is String && (seat['name'] as String).trim().isNotEmpty
        ? (seat['name'] as String).trim() : 'Kullanıcı';
    final photo = seat['photo'];
    final reaction = seat['reaction'];
    final reactedAt = seat['reactedAt'];
    final showReaction = reaction is String &&
        _VoiceRoomDetailPageState._reactions.contains(reaction) &&
        reactedAt is int &&
        (DateTime.now().millisecondsSinceEpoch - reactedAt).abs() < 2500;
    final color = isHost ? const Color(0xFFFFCA72)
        : speaking ? const Color(0xFF5DFBE9) : const Color(0xFFC78AF6);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.all(3),
                      padding: EdgeInsets.all(occupied ? 4 : 1),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: occupied ? SweepGradient(
                          colors: [color, const Color(0xFF492756), color, Colors.white, color],
                        ) : null,
                        color: occupied ? null : const Color(0xFF301842),
                        border: Border.all(color: occupied ? color : const Color(0xFF80568F)),
                        boxShadow: speaking
                            ? [BoxShadow(color: const Color(0xFF5DFBE9).withValues(alpha: .75), blurRadius: 14)]
                            : null,
                      ),
                      child: CircleAvatar(
                        backgroundColor: const Color(0xFF301842),
                        foregroundImage: occupied && photo is Blob ? MemoryImage(photo.bytes) : null,
                        onForegroundImageError: occupied && photo is Blob ? (_, _) {} : null,
                        child: occupied
                            ? Text(name[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 20))
                            : const Icon(Icons.event_seat_outlined, color: Color(0xFFE4B7F7)),
                      ),
                    ),
                  ),
                  if (isHost)
                    const Positioned(
                      top: -3,
                      child: Text('👑', style: TextStyle(fontSize: 16)),
                    ),
                  if (occupied && (muted || speaking))
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: CircleAvatar(
                        radius: 9,
                        backgroundColor: const Color(0xFF261333),
                        child: Icon(muted ? Icons.mic_off : Icons.graphic_eq,
                            size: 12, color: muted ? const Color(0xFFFF94AE) : const Color(0xFF5DFBE9)),
                      ),
                    ),
                  if (showReaction)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey((reaction, reactedAt)),
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 1800),
                        builder: (context, progress, child) => Opacity(
                          opacity: (1 - progress).clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, -24 * progress),
                            child: child,
                          ),
                        ),
                        child: Text(reaction, style: const TextStyle(fontSize: 22)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            occupied ? name : 'Otur',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: occupied ? Colors.white : const Color(0xFFD7B5E5), fontSize: 12,
                fontWeight: occupied ? FontWeight.w700 : FontWeight.w500),
          ),
          if (isHost || speaking)
            Text(isHost ? 'Oda sahibi' : 'Konuşuyor',
                maxLines: 1, style: TextStyle(fontSize: 9, color: color)),
        ],
      ),
    );
  }
}

class _SpinWheelDialog extends StatefulWidget {
  const _SpinWheelDialog();

  @override
  State<_SpinWheelDialog> createState() => _SpinWheelDialogState();
}

class _SpinWheelDialogState extends State<_SpinWheelDialog> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  bool _spinning = false;
  String? _resultMessage;

  final List<String> _prizes = [
    '🪙 1 Jeton',
    '🪙 5 Jeton',
    '🎟️ 1 Bilet',
    '👑 1 Saat VIP',
    '🪙 10 Jeton',
    '🌹 Ücretsiz Gül',
    '🔄 Tekrar Dene',
    '🎁 50 Jeton',
  ];

  void _spin() {
    if (_spinning) return;
    setState(() {
      _spinning = true;
      _resultMessage = null;
    });

    final random = math.Random();
    final extraIndex = random.nextInt(_prizes.length);

    _controller.duration = const Duration(seconds: 4);
    _controller.forward(from: 0).then((_) {
      if (mounted) {
        setState(() {
          _spinning = false;
          _resultMessage = '🎉 Tebrikler! Kazandığınız Ödül: ${_prizes[extraIndex]}';
        });
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: ChatmiuTheme.panel,
      title: const Text('🎡 Sesli Oda Şans Çarkı', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Günde 1 defa çarkı çevir, harika ödüller kazan!', style: TextStyle(color: ChatmiuTheme.muted, fontSize: 13), textAlign: TextAlign.center),
          const SizedBox(height: 20),
          SizedBox(
            width: 200,
            height: 200,
            child: Stack(
              alignment: Alignment.center,
              children: [
                RotationTransition(
                  turns: Tween(begin: 0.0, end: 5.0).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic)),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const SweepGradient(
                        colors: [Color(0xFF942074), Color(0xFFC7A0FA), Color(0xFFFFE4F7), Color(0xFF942074)],
                      ),
                      border: Border.all(color: Colors.amber, width: 3),
                    ),
                    child: const Center(child: Text('🎁', style: TextStyle(fontSize: 48))),
                  ),
                ),
                const Positioned(
                  top: 0,
                  child: Icon(Icons.arrow_drop_down, color: Colors.amber, size: 36),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (_resultMessage != null)
            Text(_resultMessage!, style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 16), textAlign: TextAlign.center),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat', style: TextStyle(color: ChatmiuTheme.muted))),
        FilledButton(
          onPressed: _spinning ? null : _spin,
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074)),
          child: Text(_spinning ? 'Çark Dönüyor...' : 'Çarkı Çevir 🎡', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
