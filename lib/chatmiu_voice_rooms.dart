import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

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
                    'isMuted': false,
                  };
                }
                return {};
              });

              final roomRef = await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').add({
                'title': title,
                'hostUid': user.uid,
                'hostName': hostName,
                'createdAt': FieldValue.serverTimestamp(),
                'participantsCount': 1,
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
  bool _isMuted = false;
  final _msgController = TextEditingController();
  DateTime? _lastMessageTime;

  @override
  void initState() {
    super.initState();
    _incrementParticipants(1);
  }

  @override
  void dispose() {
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
      final doc = await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).get();
      if (!doc.exists) return;
      final rawSeats = doc.data()?['seats'];
      final seats = _parseSeats(rawSeats);
      bool changed = false;
      for (int i = 0; i < seats.length; i++) {
        if (seats[i]['uid'] == currentUid) {
          seats[i] = {};
          changed = true;
        }
      }
      if (changed) {
        await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).update({
          'seats': seats,
        });
      }
    } catch (_) {}
  }

  void _showSpinWheelModal(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => const _SpinWheelDialog(),
    );
  }

  Future<void> _toggleMic(List<Map<String, dynamic>> seats, String? currentUid) async {
    setState(() => _isMuted = !_isMuted);
    if (currentUid == null) return;
    bool changed = false;
    final updatedSeats = List<Map<String, dynamic>>.from(seats);
    for (int i = 0; i < updatedSeats.length; i++) {
      if (updatedSeats[i]['uid'] == currentUid) {
        updatedSeats[i] = Map<String, dynamic>.from(updatedSeats[i])..['isMuted'] = _isMuted;
        changed = true;
      }
    }
    if (changed) {
      try {
        await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).update({
          'seats': updatedSeats,
        });
      } catch (_) {}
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

      final updatedSeats = List<Map<String, dynamic>>.from(seats);
      for (int i = 0; i < updatedSeats.length; i++) {
        if (updatedSeats[i]['uid'] == currentUid) {
          updatedSeats[i] = {};
        }
      }
      updatedSeats[index] = {
        'uid': currentUid,
        'name': name,
        'gender': userGender,
        'isMuted': _isMuted,
      };

      try {
        await FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).update({
          'seats': updatedSeats,
        });
      } catch (_) {}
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
        stream: FirebaseFirestore.instance.collection('chatmiuVoiceRooms').doc(widget.roomId).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.active && (!snapshot.hasData || !snapshot.data!.exists)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ℹ️ Oda sonlandırıldı.')));
                Navigator.pop(context);
              }
            });
            return Scaffold(
              backgroundColor: ChatmiuTheme.background,
              body: const Center(child: Text('Oda sonlandırıldı...', style: TextStyle(color: Colors.white))),
            );
          }

          final roomData = snapshot.data?.data();
          final hostUid = roomData?['hostUid'] as String?;
          final isHost = currentUid != null && currentUid == hostUid;
          final seats = _parseSeats(roomData?['seats']);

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
                IconButton(
                  onPressed: () => _confirmExitOrCloseRoom(context, isHost),
                  icon: Icon(isHost ? Icons.power_settings_new : Icons.logout, color: isHost ? Colors.redAccent : Colors.white, size: 26),
                  tooltip: isHost ? 'Odayı Kapat / Sonlandır' : 'Odadan Ayrıl',
                ),
              ],
            ),
            body: Column(
              children: [
                const SizedBox(height: 12),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('🎙️ Kürsü / Koltuklar', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                      SizedBox(width: 8),
                      Text('(Erkek: Mavi 🔵 | Kadın: Pembe 🌸)', style: TextStyle(color: ChatmiuTheme.muted, fontSize: 11)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 8 Speaker Seats Grid
                SizedBox(
                  height: 185,
                  child: GridView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.82,
                    ),
                    itemCount: 8,
                    itemBuilder: (context, index) {
                      final seat = seats[index];
                      final occupantUid = seat['uid'] as String?;
                      final occupantName = seat['name'] as String?;
                      final gender = seat['gender'] as String? ?? 'male';
                      final seatIsMuted = seat['isMuted'] as bool? ?? false;
                      final isOccupied = occupantUid != null;
                      final isHostSeat = index == 0;
                      final ringColor = isHostSeat
                          ? Colors.amber
                          : (gender == 'female' ? const Color(0xFFE91E63) : const Color(0xFF2196F3));

                      return GestureDetector(
                        onTap: () => _onSeatTap(index, seats, hostUid, currentUid),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: isOccupied ? ringColor : ChatmiuTheme.muted, width: isHostSeat ? 3.0 : 2.5),
                                  ),
                                  child: CircleAvatar(
                                    radius: 22,
                                    backgroundColor: ChatmiuTheme.panel,
                                    child: Text(
                                      isOccupied && occupantName != null && occupantName.isNotEmpty
                                          ? occupantName[0].toUpperCase()
                                          : '${index + 1}',
                                      style: TextStyle(color: isOccupied ? Colors.white : ChatmiuTheme.muted, fontWeight: FontWeight.bold, fontSize: 16),
                                    ),
                                  ),
                                ),
                                if (isHostSeat)
                                  const Positioned(
                                    top: -2,
                                    right: 0,
                                    child: Text('👑', style: TextStyle(fontSize: 14)),
                                  ),
                                if (isOccupied)
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: const BoxDecoration(
                                        color: Colors.black87,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        seatIsMuted ? Icons.mic_off : Icons.mic,
                                        color: seatIsMuted ? Colors.red : Colors.green,
                                        size: 13,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isOccupied
                                  ? (occupantName ?? 'Dolu')
                                  : (isHostSeat ? 'Kürsü (Boş)' : 'Boş #${index + 1}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isOccupied ? Colors.white : ChatmiuTheme.muted,
                                fontSize: 11,
                                fontWeight: isOccupied ? FontWeight.bold : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                const Divider(color: Color(0x33FFFFFF), height: 1),

                // Room Chat / Comments Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    children: const [
                      Icon(Icons.chat_bubble_outline, color: ChatmiuTheme.muted, size: 16),
                      SizedBox(width: 6),
                      Text('💬 Oda Sohbeti / Yorumlar', style: TextStyle(color: ChatmiuTheme.muted, fontSize: 12, fontWeight: FontWeight.bold)),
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
                  padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.of(context).viewInsets.bottom + 12),
                  color: ChatmiuTheme.panel,
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => _toggleMic(seats, currentUid),
                        icon: Icon(_isMuted ? Icons.mic_off : Icons.mic, color: _isMuted ? Colors.red : Colors.green, size: 28),
                        tooltip: _isMuted ? 'Mikrofon Kapalı (Açmak için dokunun)' : 'Mikrofon Açık (Kapatmak için dokunun)',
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
                          onSubmitted: (_) async {
                            final text = _msgController.text.trim();
                            if (text.isEmpty) return;
                            final now = DateTime.now();
                            if (_lastMessageTime != null && now.difference(_lastMessageTime!) < const Duration(milliseconds: 1500)) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ Lütfen yavaş yazın.')));
                              return;
                            }
                            _lastMessageTime = now;
                            final user = FirebaseAuth.instance.currentUser;
                            if (user == null) return;
                            final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
                            final uData = userDoc.data() ?? {};
                            final name = uData['username'] as String? ??
                                uData['name'] as String? ??
                                uData['displayName'] as String? ??
                                user.displayName ??
                                'Kullanıcı';

                            await FirebaseFirestore.instance
                                .collection('chatmiuVoiceRooms')
                                .doc(widget.roomId)
                                .collection('messages')
                                .add({
                              'uid': user.uid,
                              'authorName': name,
                              'text': text,
                              'createdAt': FieldValue.serverTimestamp(),
                            });
                            _msgController.clear();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: () async {
                          final text = _msgController.text.trim();
                          if (text.isEmpty) return;

                          final now = DateTime.now();
                          if (_lastMessageTime != null && now.difference(_lastMessageTime!) < const Duration(milliseconds: 1500)) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ Lütfen biraz yavaş yazın.')));
                            return;
                          }
                          _lastMessageTime = now;

                          final user = FirebaseAuth.instance.currentUser;
                          if (user == null) return;
                          final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
                          final uData = userDoc.data() ?? {};
                          final name = uData['username'] as String? ??
                              uData['name'] as String? ??
                              uData['displayName'] as String? ??
                              user.displayName ??
                              'Kullanıcı';

                          await FirebaseFirestore.instance
                              .collection('chatmiuVoiceRooms')
                              .doc(widget.roomId)
                              .collection('messages')
                              .add({
                            'uid': user.uid,
                            'authorName': name,
                            'text': text,
                            'createdAt': FieldValue.serverTimestamp(),
                          });
                          _msgController.clear();
                        },
                        icon: const Icon(Icons.send, color: Color(0xFF942074)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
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
