import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_data.dart';
import 'chatmiu_theme.dart';
import 'chatmiu_live_room.dart';
import 'chatmiu_profile_follows.dart';
import 'chatmiu_wallet_page.dart';
import 'chatmiu_stories_page.dart';
import 'chatmiu_voice_rooms.dart';

Future<Uint8List> _preparePostPhoto(Uint8List bytes) async {
  // Leave room for the caption and metadata in Firestore's document.
  const maxPhotoBytes = 700 * 1024;
  if (bytes.length <= maxPhotoBytes) return bytes;

  for (final longestEdge in [1024, 768, 512, 384]) {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        if (width <= longestEdge && height <= longestEdge) {
          return ui.TargetImageSize(width: width, height: height);
        }
        return width >= height
            ? ui.TargetImageSize(width: longestEdge)
            : ui.TargetImageSize(height: longestEdge);
      },
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (png != null && png.lengthInBytes <= maxPhotoBytes) {
          return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
        }
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
  throw const FormatException('Gönderi fotoğrafı çok büyük.');
}

class _PostAuthorProfile extends StatelessWidget {
  const _PostAuthorProfile({
    required this.authorUid,
    required this.authorName,
    required this.avatarUrl,
    required this.country,
  });

  final String authorUid;
  final String authorName;
  final String? avatarUrl;
  final String country;

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    final avatar = avatarUrl;
    final image = avatar != null && avatar.startsWith('http')
        ? NetworkImage(avatar)
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Center(
              child: CircleAvatar(
                radius: 48,
                foregroundImage: image,
                child: Text(authorName.isEmpty ? 'U' : authorName[0].toUpperCase()),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              authorName,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(country, textAlign: TextAlign.center),
            if (currentUid != null && currentUid != authorUid) ...[
              const SizedBox(height: 16),
              Center(
                child: ProfileFollowButton(
                  uid: currentUid,
                  peer: authorUid,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class DiscoverMenu extends StatelessWidget {
  const DiscoverMenu({super.key});

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    icon: const Icon(Icons.menu),
    tooltip: 'Keşfet menüsü',
    onSelected: (option) {
      final data = ChatmiuData.current();
      if (data == null) return;
      Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => switch (option) {
          'Coinlerim' => ChatmiuWalletPage(data: data),
          'Canlı Yayın Aç' => const ChatmiuLiveRoom(),
          _ => ChatmiuAccountPage(data: data, title: option),
        },
      ));
    },
    itemBuilder: (_) => [
      for (final option in const [
        'Canlı Yayın Aç', 'Coinlerim', 'Ödüllerim', 'Kazançlarım', 'Yayın Geçmişim',
      ])
        PopupMenuItem(value: option, child: Text(option)),
    ],
  );
}

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key, this.previewBroadcasts});

  final List<Map<String, dynamic>>? previewBroadcasts;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  int _selectedTab = 0; // 0: Canlı, 1: Keşfet (Sosyal Akış), 2: Hikayeler, 3: Popüler
  late final _data = widget.previewBroadcasts == null ? ChatmiuData.current() : null;
  final _scroll = ScrollController();
  static const _pageSize = 10;
  int _limit = _pageSize;
  bool _canLoadMore = false;
  Timer? _expires;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _stream;

  @override
  void initState() {
    super.initState();
    _stream = _query();
    _scroll.addListener(_loadMore);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>>? _query() {
    final data = _data ?? ChatmiuData.current();
    return data?.live.limit(_limit).snapshots(includeMetadataChanges: true);
  }

  void _loadMore() {
    if (_selectedTab != 0) return;
    if (!_canLoadMore || _scroll.position.extentAfter > 260) return;
    _canLoadMore = false;
    setState(() {
      _limit += _pageSize;
      _stream = _query();
    });
  }

  @override
  void dispose() {
    _expires?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _showCreatePostModal(BuildContext context) {
    final textController = TextEditingController();
    final imageController = TextEditingController();
    Uint8List? selectedImageBytes;
    bool isUploading = false;
    bool isPicking = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ChatmiuTheme.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          Future<void> pickPhoto(ImageSource source) async {
            setModalState(() => isPicking = true);
            try {
              final photo = await ImagePicker().pickImage(
                source: source,
                maxWidth: 1440,
                maxHeight: 1440,
                imageQuality: 85,
              );
              if (photo == null || !context.mounted) return;
              final bytes = await _preparePostPhoto(await photo.readAsBytes());
              if (context.mounted) {
                setModalState(() => selectedImageBytes = bytes);
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Fotoğraf açılamadı. Başka bir fotoğraf seçin.')),
                );
              }
            } finally {
              if (context.mounted) setModalState(() => isPicking = false);
            }
          }

          return SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('✨ Keşfet\'te Gönderi Paylaş', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: textController,
                    maxLines: 3,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: 'Ne düşünüyorsun? Herkese açık paylaş...',
                      hintStyle: TextStyle(color: ChatmiuTheme.muted),
                      filled: true,
                      fillColor: Color(0x33FFFFFF),
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Selected Image Preview or Picker Buttons
                  if (selectedImageBytes != null) ...[
                    Stack(
                      alignment: Alignment.topRight,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            selectedImageBytes!,
                            height: 170,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: CircleAvatar(
                            backgroundColor: const Color(0xB3000000),
                            radius: 16,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.close, color: Colors.white, size: 18),
                              onPressed: isUploading ? null : () => setModalState(() {
                                selectedImageBytes = null;
                                imageController.clear();
                              }),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isPicking || isUploading
                                ? null
                                : () => pickPhoto(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library, color: Color(0xFFC7A0FA)),
                            label: const Text('Galeriden Seç', style: TextStyle(color: Colors.white)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFF942074)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isPicking || isUploading
                                ? null
                                : () => pickPhoto(ImageSource.camera),
                            icon: const Icon(Icons.camera_alt, color: Color(0xFFC7A0FA)),
                            label: const Text('Kamera', style: TextStyle(color: Colors.white)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFF942074)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: imageController,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: const InputDecoration(
                        hintText: 'Veya Fotoğraf Web URL (https://...)',
                        hintStyle: TextStyle(color: ChatmiuTheme.muted, fontSize: 12),
                        filled: true,
                        fillColor: Color(0x22FFFFFF),
                        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        prefixIcon: Icon(Icons.link, color: ChatmiuTheme.muted, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Post Share Button
                  FilledButton(
                    onPressed: isUploading || isPicking
                        ? null
                        : () async {
                            final text = textController.text.trim();
                            final manualUrl = imageController.text.trim();
                            if (text.isEmpty && selectedImageBytes == null && manualUrl.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lütfen bir metin yazın veya fotoğraf ekleyin.')));
                              return;
                            }

                            final user = FirebaseAuth.instance.currentUser;
                            if (user == null) return;

                            final photo = selectedImageBytes;
                            final photoUrl = photo == null && manualUrl.isNotEmpty
                                ? manualUrl
                                : null;
                            setModalState(() => isUploading = true);

                            try {
                              final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
                              final uData = userDoc.data() ?? {};
                              final name = uData['username'] as String? ??
                                  uData['name'] as String? ??
                                  uData['displayName'] as String? ??
                                  user.displayName ??
                                  (user.email != null && user.email!.contains('@') ? user.email!.split('@').first : 'Kullanıcı');
                              final country = uData['country'] as String? ?? 'TR';
                              final avatar = uData['photoUrl'] as String? ?? uData['avatarUrl'] as String? ?? uData['profileImageUrl'] as String? ?? user.photoURL;

                              await FirebaseFirestore.instance.collection('chatmiuPosts').add({
                                'uid': user.uid,
                                'authorName': name,
                                'authorAvatar': avatar,
                                'country': country,
                                'text': text,
                                'imageUrl': photoUrl,
                                if (photo != null) 'imageBytes': Blob(photo),
                                'likes': <String>[],
                                'createdAt': FieldValue.serverTimestamp(),
                              });

                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Gönderiniz Keşfet\'te paylaşıldı.')),
                                );
                                Navigator.pop(context);
                              }
                            } catch (_) {
                              if (context.mounted) {
                                setModalState(() => isUploading = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Gönderi paylaşılamadı. Tekrar deneyin.')),
                                );
                              }
                            }
                          },
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF942074), padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: isUploading
                        ? const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                              SizedBox(width: 10),
                              Text('Gönderi paylaşılıyor…', style: TextStyle(fontWeight: FontWeight.bold)),
                            ],
                          )
                        : const Text('Keşfet\'te Paylaş 🚀', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          if (_selectedTab == 1) {
            _showCreatePostModal(context);
          } else if (_selectedTab == 2) {
            showCreateVoiceRoomModal(context);
          } else {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ChatmiuLiveRoom()),
            );
          }
        },
        backgroundColor: const Color(0xFF942074),
        foregroundColor: Colors.white,
        icon: Icon(_selectedTab == 1 ? Icons.post_add : (_selectedTab == 2 ? Icons.mic : Icons.videocam_rounded)),
        label: Text(_selectedTab == 1 ? 'Gönderi Paylaş' : (_selectedTab == 2 ? 'Oda Oluştur' : 'Canlı Yayın Aç'), style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _buildTabChip(0, '🔴 Canlı Yayınlar', Icons.live_tv),
                const SizedBox(width: 8),
                _buildTabChip(1, '🌟 Keşfet', Icons.explore),
                const SizedBox(width: 8),
                _buildTabChip(2, '🎙️ Sesli Odalar', Icons.mic),
                const SizedBox(width: 8),
                _buildTabChip(3, '🎬 Hikayeler', Icons.auto_stories),
                const SizedBox(width: 8),
                _buildTabChip(4, '🔥 Popüler', Icons.local_fire_department),
              ],
            ),
          ),
          Expanded(child: _buildTabContent(context)),
        ],
      ),
    );
  }

  Widget _buildTabChip(int index, String label, IconData icon) {
    final selected = _selectedTab == index;
    return ChoiceChip(
      selected: selected,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: selected ? Colors.white : ChatmiuTheme.muted),
          const SizedBox(width: 6),
          Text(label),
        ],
      ),
      selectedColor: const Color(0xFF942074),
      backgroundColor: ChatmiuTheme.panel,
      labelStyle: TextStyle(
        color: selected ? Colors.white : ChatmiuTheme.muted,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
      ),
      onSelected: (_) => setState(() => _selectedTab = index),
    );
  }

  Widget _buildTabContent(BuildContext context) {
    if (_selectedTab == 1) {
      return _buildDiscoverFeed(context);
    }

    if (_selectedTab == 2) {
      return const VoiceRoomsView();
    }

    if (_selectedTab == 3) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.auto_stories, size: 64, color: ChatmiuTheme.accent),
              const SizedBox(height: 16),
              const Text('Hikayeler ve Anlar', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Paylaştığınız hikayeleri ve anları yönetmek için aşağıdaki butona dokunun.', textAlign: TextAlign.center, style: TextStyle(color: ChatmiuTheme.muted)),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () {
                  final user = FirebaseAuth.instance.currentUser;
                  Navigator.push(context, MaterialPageRoute(builder: (_) => ChatmiuStoriesPage(uid: user?.uid ?? 'guest')));
                },
                child: const Text('Hikayelerime Git'),
              ),
            ],
          ),
        ),
      );
    }

    if (widget.previewBroadcasts case final broadcasts?) {
      return _grid(broadcasts.length, (_, index) => _card(broadcasts[index], null));
    }
    final data = _data ?? ChatmiuData.current();
    if (data == null) return const Center(child: Text('Yayınları görmek için giriş yapın.', style: TextStyle(color: Colors.white)));
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: TextButton(
            onPressed: () => setState(() => _stream = _query()),
            child: const Text('Yayınlar yüklenemedi. Tekrar dene'),
          ));
        }
        final data = snapshot.data;
        if (data == null) return const Center(child: CircularProgressIndicator());
        if (data.metadata.isFromCache) {
          return const Center(child: Text('Canlı yayın bağlantısı bekleniyor.', style: TextStyle(color: Colors.white)));
        }
        final now = DateTime.now();
        var broadcasts = data.docs.where((doc) {
          final time = doc.data()['confirmedAt'];
          return time is Timestamp && now.difference(time.toDate()) < const Duration(seconds: 35);
        }).toList();

        if (_selectedTab == 3) {
          broadcasts.sort((a, b) => (b.data()['viewerCount'] ?? 0).compareTo(a.data()['viewerCount'] ?? 0));
        }

        _expires?.cancel();
        if (broadcasts.isNotEmpty) {
          final firstExpiry = broadcasts
              .map((doc) => (doc.data()['confirmedAt'] as Timestamp).toDate())
              .reduce((a, b) => a.isBefore(b) ? a : b)
              .add(const Duration(seconds: 35));
          _expires = Timer(firstExpiry.difference(now), () {
            if (mounted) setState(() {});
          });
        }
        _canLoadMore = data.docs.length == _limit;
        if (broadcasts.isEmpty) return const Center(child: Text('Şu anda aktif yayın yok.', style: TextStyle(color: Colors.white)));
        return _grid(broadcasts.length, (context, index) {
          final broadcast = broadcasts[index];
          return _card(broadcast.data(), () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => ChatmiuLiveRoom(broadcast: broadcast)),
          ));
        });
      },
    );
  }

  Widget _buildDiscoverFeed(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('chatmiuPosts').orderBy('createdAt', descending: true).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Gönderiler yüklenemedi.', style: TextStyle(color: Colors.white)),
                  Text('${snapshot.error}', style: const TextStyle(color: ChatmiuTheme.muted, fontSize: 12)),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.explore_outlined, size: 64, color: ChatmiuTheme.accent),
                  const SizedBox(height: 16),
                  const Text('Keşfet Akışı Boş', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text('İlk gönderiyi paylaşan sen ol! Fotoğraf veya metin (tweet) paylaşarak keşfette yerini al.', textAlign: TextAlign.center, style: TextStyle(color: ChatmiuTheme.muted)),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => _showCreatePostModal(context),
                    icon: const Icon(Icons.post_add),
                    label: const Text('Gönderi Paylaş'),
                  ),
                ],
              ),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            return _PostCard(postId: doc.id, data: data);
          },
        );
      },
    );
  }

  Widget _grid(int count, IndexedWidgetBuilder itemBuilder) => GridView.builder(
    controller: _scroll,
    padding: const EdgeInsets.all(16),
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 2,
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: .78,
    ),
    itemCount: count,
    itemBuilder: itemBuilder,
  );

  Widget _card(Map<String, dynamic> fields, VoidCallback? onTap) {
    final preview = onTap == null;
    return Card(
      color: ChatmiuTheme.panel,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (preview && fields['previewArt'] is int)
              _PreviewArtwork(variant: fields['previewArt'] as int)
            else
              _Photo(url: fields['photoUrl']),
            const DecoratedBox(decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x5519141F), Colors.transparent, Color(0xFF211627)],
                stops: [0, .35, 1],
              ),
            )),
            Positioned(
              left: 10, top: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xDB302735),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0x668945AD)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(preview ? 'ÖRNEK' : 'CANLI',
                    style: const TextStyle(
                      color: ChatmiuTheme.text, fontSize: 11, fontWeight: FontWeight.w700,
                    )),
                ),
              ),
            ),
            Positioned(
              left: 12, right: 12, bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(fields['title'] as String? ?? fields['hostName'] as String? ?? 'Yayıncı',
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: ChatmiuTheme.text, fontWeight: FontWeight.w700)),
                  Text('${fields['country'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: ChatmiuTheme.muted, fontSize: 12)),
                  if (fields['viewerCount'] case final int count)
                    Text('$count izleyici', style: const TextStyle(color: ChatmiuTheme.text, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({required this.postId, required this.data});
  final String postId;
  final Map<String, dynamic> data;

  void _showCommentsModal(BuildContext context, String postId) {
    final commentController = TextEditingController();
    var sending = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: ChatmiuTheme.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 16),
          child: Column(
            children: [
              const Text('💬 Yorumlar', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Expanded(
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('chatmiuPosts')
                      .doc(postId)
                      .collection('comments')
                      .orderBy('createdAt', descending: true)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(child: Text('Yorumlar yüklenemedi.'));
                    }
                    if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                    final docs = snapshot.data!.docs;
                    if (docs.isEmpty) return const Center(child: Text('Henüz yorum yok. İlk yorumu sen yaz!', style: TextStyle(color: ChatmiuTheme.muted)));
                    return ListView.builder(
                      controller: scrollController,
                      itemCount: docs.length,
                      itemBuilder: (context, index) {
                        final commentDoc = docs[index];
                        final commentData = commentDoc.data();
                        final commentId = commentDoc.id;
                        final cAuthor = commentData['authorName'] ?? 'Kullanıcı';
                        final cAvatar = commentData['authorAvatar'] as String?;
                        final cText = commentData['text'] ?? '';
                        final cUid = commentData['uid'] as String?;
                        final currentUid = FirebaseAuth.instance.currentUser?.uid;
                        final isMyComment = currentUid != null && currentUid == cUid;

                        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                          stream: cUid != null ? FirebaseFirestore.instance.collection('users').doc(cUid).snapshots() : null,
                          builder: (context, cUserSnap) {
                            final cUserData = cUserSnap.data?.data();
                            final authorName = cUserData?['username'] as String? ?? cUserData?['name'] as String? ?? cUserData?['displayName'] as String? ?? cAuthor;
                            final avatarUrl = cUserData?['photoUrl'] as String? ?? cUserData?['avatarUrl'] as String? ?? cUserData?['profileImageUrl'] as String? ?? cAvatar;

                            return ListTile(
                              onTap: () {
                                showModalBottomSheet(
                                  context: context,
                                  backgroundColor: ChatmiuTheme.panel,
                                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
                                  builder: (ctx) => Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CircleAvatar(
                                          radius: 26,
                                          backgroundColor: ChatmiuTheme.accent,
                                          backgroundImage: avatarUrl != null && avatarUrl.startsWith('http') ? NetworkImage(avatarUrl) : null,
                                          child: avatarUrl == null || !avatarUrl.startsWith('http')
                                              ? Text(authorName.isNotEmpty ? authorName[0].toUpperCase() : 'U', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold))
                                              : null,
                                        ),
                                        const SizedBox(height: 10),
                                        Text(authorName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                                        const SizedBox(height: 16),
                                        if (isMyComment)
                                          ListTile(
                                            leading: const Icon(Icons.delete_outline, color: Colors.red),
                                            title: const Text('Yorumu Sil', style: TextStyle(color: Colors.red)),
                                            onTap: () async {
                                              Navigator.pop(ctx);
                                              try {
                                                await FirebaseFirestore.instance
                                                    .collection('chatmiuPosts')
                                                    .doc(postId)
                                                    .collection('comments')
                                                    .doc(commentId)
                                                    .delete();
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Yorum silindi.')));
                                                }
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('⚠️ Yorum silinemedi: $e')));
                                                }
                                              }
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                              leading: CircleAvatar(
                                backgroundColor: ChatmiuTheme.accent,
                                backgroundImage: avatarUrl != null && avatarUrl.startsWith('http') ? NetworkImage(avatarUrl) : null,
                                child: avatarUrl == null || !avatarUrl.startsWith('http')
                                    ? Text(authorName.isNotEmpty ? authorName[0].toUpperCase() : 'U', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))
                                    : null,
                              ),
                              title: Text(authorName, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                              subtitle: Text(cText, style: const TextStyle(color: ChatmiuTheme.text, fontSize: 14)),
                              trailing: isMyComment
                                  ? const Icon(Icons.more_vert, color: ChatmiuTheme.muted, size: 18)
                                  : null,
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: commentController,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        hintText: 'Yorum yaz...',
                        hintStyle: TextStyle(color: ChatmiuTheme.muted),
                        filled: true,
                        fillColor: Color(0x33FFFFFF),
                        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide.none),
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: () async {
                      final text = commentController.text.trim();
                      if (sending || text.isEmpty) return;
                      final user = FirebaseAuth.instance.currentUser;
                      if (user == null) return;

                      sending = true;
                      try {
                        final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
                        final uData = userDoc.data() ?? {};
                        final name = uData['username'] as String? ??
                            uData['name'] as String? ??
                            uData['displayName'] as String? ??
                            user.displayName ??
                            (user.email != null && user.email!.contains('@') ? user.email!.split('@').first : 'Kullanıcı');
                        final avatar = uData['photoUrl'] as String? ?? uData['avatarUrl'] as String? ?? uData['profileImageUrl'] as String? ?? user.photoURL;

                        await FirebaseFirestore.instance
                            .collection('chatmiuPosts')
                            .doc(postId)
                            .collection('comments')
                            .add({
                          'uid': user.uid,
                          'authorName': name,
                          'authorAvatar': avatar,
                          'text': text,
                          'createdAt': FieldValue.serverTimestamp(),
                        });
                        if (context.mounted && commentController.text.trim() == text) {
                          commentController.clear();
                        }
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Yorum eklenemedi. Tekrar deneyin.')),
                          );
                        }
                      } finally {
                        sending = false;
                      }
                    },
                    icon: const Icon(Icons.send, color: Color(0xFF942074)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    final authorUid = data['uid'] as String?;
    final isMyPost = currentUid != null && currentUid == authorUid;
    final likes = List<String>.from(data['likes'] ?? []);
    final isLiked = currentUid != null && likes.contains(currentUid);
    final text = data['text'] as String? ?? '';
    final imageUrl = data['imageUrl'] as String?;
    final photo = data['imageBytes'];
    final ImageProvider? postImage = photo is Blob
        ? MemoryImage(photo.bytes)
        : (imageUrl != null && imageUrl.isNotEmpty ? NetworkImage(imageUrl) : null);
    final fallbackAuthorName = data['authorName'] as String? ?? 'Kullanıcı';
    final fallbackAvatarUrl = data['authorAvatar'] as String?;
    final country = data['country'] as String? ?? 'TR';

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: authorUid != null && authorUid.isNotEmpty
          ? FirebaseFirestore.instance.collection('users').doc(authorUid).snapshots()
          : null,
      builder: (context, userSnapshot) {
        final userData = userSnapshot.data?.data();
        final authorName = userData?['username'] as String? ??
            userData?['name'] as String? ??
            userData?['displayName'] as String? ??
            fallbackAuthorName;
        final avatarUrl = userData?['photoUrl'] as String? ??
            userData?['avatarUrl'] as String? ??
            userData?['profileImageUrl'] as String? ??
            fallbackAvatarUrl;

        return Card(
          color: ChatmiuTheme.panel,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: authorUid == null || authorUid.isEmpty
                            ? null
                            : () => Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) => _PostAuthorProfile(
                                      authorUid: authorUid,
                                      authorName: authorName,
                                      avatarUrl: avatarUrl,
                                      country: country,
                                    ),
                                  ),
                                ),
                        child: Row(
                          children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: ChatmiuTheme.accent,
                                backgroundImage: avatarUrl != null && avatarUrl.startsWith('http')
                                    ? NetworkImage(avatarUrl)
                                    : null,
                                child: avatarUrl == null || !avatarUrl.startsWith('http')
                                    ? Text(
                                        authorName.isNotEmpty ? authorName[0].toUpperCase() : 'U',
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(authorName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                                    Text(country, style: const TextStyle(color: ChatmiuTheme.muted, fontSize: 12)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (isMyPost)
                      PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert, color: ChatmiuTheme.muted, size: 20),
                        color: ChatmiuTheme.panel,
                        onSelected: (val) async {
                          if (val == 'delete') {
                            try {
                              await FirebaseFirestore.instance.collection('chatmiuPosts').doc(postId).delete();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gönderi silindi.')));
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('⚠️ Gönderi silinemedi: $e')));
                              }
                            }
                          }
                        },
                        itemBuilder: (ctx) => [
                          const PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [
                                Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                SizedBox(width: 8),
                                Text('Gönderiyi Sil', style: TextStyle(color: Colors.red)),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(text, style: const TextStyle(color: ChatmiuTheme.text, fontSize: 15)),
                ],
                if (postImage != null) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image(
                      image: postImage,
                      fit: BoxFit.contain,
                      width: double.infinity,
                      height: 300,
                      errorBuilder: (context, error, stackTrace) => const Center(
                        child: Text('Fotoğraf görüntülenemedi.'),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Divider(color: Color(0x33FFFFFF), height: 1),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        if (currentUid == null) return;
                        final ref = FirebaseFirestore.instance.collection('chatmiuPosts').doc(postId);
                        try {
                          if (isLiked) {
                            await ref.update({
                              'likes': FieldValue.arrayRemove([currentUid]),
                            });
                          } else {
                            await ref.update({
                              'likes': FieldValue.arrayUnion([currentUid]),
                            });
                          }
                        } catch (e) {
                          debugPrint('Like error: $e');
                        }
                      },
                      icon: Icon(isLiked ? Icons.favorite : Icons.favorite_border, color: isLiked ? Colors.red : ChatmiuTheme.muted),
                      label: Text('${likes.length}', style: TextStyle(color: isLiked ? Colors.red : ChatmiuTheme.muted)),
                    ),
                    StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream: FirebaseFirestore.instance
                          .collection('chatmiuPosts')
                          .doc(postId)
                          .collection('comments')
                          .snapshots(),
                      builder: (context, commentSnapshot) {
                        final commentCount = commentSnapshot.data?.docs.length ?? 0;
                        return TextButton.icon(
                          onPressed: () => _showCommentsModal(context, postId),
                          icon: const Icon(Icons.chat_bubble_outline, color: ChatmiuTheme.muted),
                          label: Text(
                            commentCount > 0 ? '$commentCount Yorum' : 'Yorum',
                            style: const TextStyle(color: ChatmiuTheme.muted),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gönderi bağlantısı kopyalandı.')));
                      },
                      icon: const Icon(Icons.share_outlined, color: ChatmiuTheme.muted, size: 20),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PreviewArtwork extends StatelessWidget {
  const _PreviewArtwork({required this.variant});

  final int variant;

  @override
  Widget build(BuildContext context) {
    const accents = [Color(0xFF9E5AF0), Color(0xFFCA559F), Color(0xFF695CC8)];
    final accent = accents[variant % accents.length];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(variant.isEven ? -.6 : .65, -.55),
          radius: 1.15,
          colors: [accent, const Color(0xFF4B2D57), ChatmiuTheme.background],
          stops: const [0, .48, 1],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final size in [52.0, 84.0, 116.0])
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0x50FFF0FF)),
              ),
            ),
          const Icon(Icons.auto_awesome, color: Color(0xFFFFE4F7), size: 28),
        ],
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.url});
  final Object? url;

  @override
  Widget build(BuildContext context) {
    const fallback = DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFF41294E), Color(0xFF513040), ChatmiuTheme.panel],
      )),
      child: Center(child: Icon(Icons.person_outline, size: 42, color: ChatmiuTheme.accent)),
    );
    final value = url;
    final parsed = value is String ? Uri.tryParse(value) : null;
    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) return fallback;
    return Image.network(parsed.toString(), fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback);
  }
}
