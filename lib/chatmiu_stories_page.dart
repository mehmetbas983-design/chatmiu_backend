import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'chatmiu_theme.dart';

class ChatmiuStoriesPage extends StatefulWidget {
  const ChatmiuStoriesPage({super.key, required this.uid});
  final String uid;

  @override
  State<ChatmiuStoriesPage> createState() => _ChatmiuStoriesPageState();
}

class _ChatmiuStoriesPageState extends State<ChatmiuStoriesPage> {
  final _picker = ImagePicker();
  bool _uploading = false;

  CollectionReference<Map<String, dynamic>> get _storiesRef =>
      FirebaseFirestore.instance.collection('chatmiuStories');

  Future<void> _addStory() async {
    if (_uploading) return;
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery, maxWidth: 800, maxHeight: 1200, imageQuality: 75,
      );
      if (file == null) return;
      setState(() => _uploading = true);
      final bytes = await file.readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Hikaye görseli en fazla 2 MB olmalıdır.')),
          );
        }
        return;
      }
      final base64Image = base64Encode(bytes);
      await _storiesRef.add({
        'uid': widget.uid,
        'image': base64Image,
        'viewCount': 0,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hikayeniz başarıyla paylaşıldı! ✨')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hikaye paylaşılamadı. Tekrar deneyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _showViewers(BuildContext context, DocumentSnapshot<Map<String, dynamic>> storyDoc) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: ChatmiuTheme.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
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
                    '👀 Hikayeyi Görüntüleyenler',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: ChatmiuTheme.muted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Bu hikayeyi inceleyen kullanıcılar ve görüntülenme istatistikleri:',
                style: TextStyle(color: ChatmiuTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: storyDoc.reference.collection('viewers').orderBy('viewedAt', descending: true).snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(child: Text('Görüntüleyenler yüklenemedi.', style: TextStyle(color: Colors.white70)));
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final viewers = snapshot.data!.docs;
                    if (viewers.isEmpty) {
                      return const Center(
                        child: Text('Henüz bu hikayeyi görüntüleyen kimse yok.', style: TextStyle(color: ChatmiuTheme.muted)),
                      );
                    }
                    return ListView.builder(
                      shrinkWrap: true,
                      itemCount: viewers.length,
                      itemBuilder: (context, index) {
                        final viewer = viewers[index].data();
                        final name = viewer['viewerName'] as String? ?? 'Kullanıcı';
                        final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
                        return ListTile(
                          leading: CircleAvatar(backgroundColor: const Color(0xFF59368B), child: Text(initial, style: const TextStyle(color: Colors.white))),
                          title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          subtitle: const Text('Görüntülendi', style: TextStyle(color: ChatmiuTheme.muted, fontSize: 12)),
                          trailing: const Icon(Icons.remove_red_eye, color: ChatmiuTheme.accent, size: 20),
                        );
                      },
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
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Hikayelerim ve Anlar'),
        backgroundColor: ChatmiuTheme.panel,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: _uploading ? null : _addStory,
              icon: const Icon(Icons.add_a_photo),
              label: Text(_uploading ? 'Yükleniyor…' : 'Yeni Hikaye / An Ekle'),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _storiesRef.snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Hikayeler yüklenemedi: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs = snapshot.data!.docs.toList();
                docs.sort((a, b) {
                  final aTime = (a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
                  final bTime = (b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
                  return bTime.compareTo(aTime);
                });
                if (docs.isEmpty) {
                  return const Center(
                    child: Text('Henüz paylaştığınız bir hikaye yok.', style: TextStyle(color: ChatmiuTheme.muted)),
                  );
                }
                return GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.75,
                  ),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data();
                    final base64Image = data['image'] as String?;
                    final viewCount = data['viewCount'] as int? ?? 0;
                    Uint8List? bytes;
                    try {
                      if (base64Image != null) bytes = base64Decode(base64Image);
                    } catch (_) {}

                    return Card(
                      color: ChatmiuTheme.panel,
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          bytes != null
                              ? Image.memory(bytes, fit: BoxFit.cover)
                              : const Center(child: Icon(Icons.image, color: ChatmiuTheme.muted)),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: CircleAvatar(
                              backgroundColor: Colors.black54,
                              child: IconButton(
                                icon: const Icon(Icons.delete, color: Colors.white, size: 18),
                                onPressed: () async {
                                  await doc.reference.delete();
                                },
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 8,
                            left: 6,
                            right: 6,
                            child: InkWell(
                              onTap: () => _showViewers(context, doc),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.remove_red_eye, color: Colors.white, size: 14),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        '$viewCount Görüntülenme',
                                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
