import 'edit_profile_page.dart';
import 'chatmiu_data.dart';
import 'chatmiu_decorations.dart';
import 'chatmiu_environment.dart';
import 'firebase_account_error_message.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_brand.dart';
import 'chatmiu_coin_icon.dart';
import 'chatmiu_profile_follows.dart';
import 'chatmiu_theme.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';
import 'settings_page.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'giris_page.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'privacy_settings_page.dart';
import 'notification_settings_page.dart';
import 'blocked_users_page.dart';
import 'chatmiu_stories_page.dart';
import 'chatmiu_vip_page.dart';
import 'help_support_page.dart';
import 'profile_visitors_page.dart';
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.preview});

  final ({String name, String bio, int balance})? preview;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfileCounts extends StatelessWidget {
  const _ProfileCounts({this.followers});
  final int? followers;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (label, count) in [
        ('Takipçi', followers), ('Takip Edilen', null), ('Gönderi', null),
      ])
        Expanded(child: Column(children: [
          Text(count?.toString() ?? '—', style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(label, textAlign: TextAlign.center, style: const TextStyle(color: ChatmiuTheme.muted)),
        ])),
    ],
  );
}

class _ProfilePageState extends State<ProfilePage> {
  String userName = 'Kullanıcı Adı';
  String userBio = '';
  int? _birthDay;
  int? _birthMonth;
  int? _birthYear;
  Uint8List? profileImage;
  Uint8List? _coverImage;
  List<String> _interests = [];
  List<String> _languages = [];

  Future<void> _loadPrivateDetails(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
    final encoded = prefs.getString('profile-cover.$uid');
    setState(() {
      _coverImage = encoded == null ? null : base64Decode(encoded);
      _interests = prefs.getStringList('profile-interests.$uid') ?? [];
      _languages = prefs.getStringList('profile-languages.$uid') ?? [];
    });
  }

  Future<void> _changeCover() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final file = await picker.pickImage(
        source: ImageSource.gallery, maxWidth: 960, maxHeight: 720, imageQuality: 75,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      if (_photoType(bytes) == null || bytes.length > _maxPhotoBytes) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('En fazla 1 MB boyutunda JPEG veya PNG seçin.')),
        );
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      if (!await prefs.setString('profile-cover.$uid', base64Encode(bytes))) {
        throw StateError('Kapak kaydedilemedi');
      }
      if (mounted && FirebaseAuth.instance.currentUser?.uid == uid) {
        setState(() => _coverImage = bytes);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kapak fotoğrafı kaydedilemedi.')),
        );
      }
    }
  }

  Future<void> _editTags({
    required String title,
    required String key,
    required List<String> values,
    required List<String> choices,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final draft = values.toSet();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Wrap(
            spacing: 8,
            children: [
              for (final choice in choices)
                FilterChip(
                  label: Text(choice),
                  selected: draft.contains(choice),
                  onSelected: (selected) => update(() {
                    if (selected) {
                      draft.add(choice);
                    } else {
                      draft.remove(choice);
                    }
                  }),
                ),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Kaydet')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
    if (await prefs.setStringList('profile-$key.$uid', draft.toList())) {
      if (mounted) await _loadPrivateDetails(uid);
    }
  }

  Widget _detailsCard(String title, IconData icon, List<String> values, VoidCallback? edit) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: Icon(icon, color: ChatmiuTheme.accent),
          title: Text(title),
          trailing: edit == null ? null : IconButton(
            tooltip: '$title düzenle', icon: const Icon(Icons.edit_outlined), onPressed: edit,
          ),
        ),
        if (values.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text('Henüz seçim yapılmadı.'),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              for (final value in values) Chip(label: Text(value)),
            ]),
          ),
      ],
    ),
  );
  final ImagePicker picker = ImagePicker();
  static const _storagePhotos = ChatmiuEnvironment.cloud &&
      bool.fromEnvironment('CHATMIU_STORAGE_PROFILE_PHOTOS');
  static const _maxPhotoBytes = 1024 * 1024;

  Reference _photo(String uid) =>
      FirebaseStorage.instance.ref('profilePhotos/$uid/avatar');

  String? _photoType(Uint8List bytes) {
    if (bytes.length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
    if (bytes.length >= png.length &&
        Iterable<int>.generate(png.length).every((index) => bytes[index] == png[index])) {
      return 'image/png';
    }
    return null;
  }
  bool checkingEmail = false;
  bool _savingGender = false;
  String? _declaredGender;
  late final _wallet = widget.preview == null ? ChatmiuData.current()?.wallet() : null;

  Future<void> updateEmailVerification({required bool sendLink}) async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    if (user == null || checkingEmail) return;

    setState(() => checkingEmail = true);
    try {
      await user.reload();
      final refreshed = auth.currentUser;
      if (!mounted || refreshed?.uid != user.uid) return;

      var message = 'E-posta henüz doğrulanmadı.';
      if (refreshed!.emailVerified) {
        message = 'E-posta adresi doğrulandı.';
      } else if (sendLink) {
        await refreshed.sendEmailVerification();
        message = ChatmiuEnvironment.cloud
            ? 'Doğrulama bağlantısını gelen kutunuzda açın.'
            : 'Doğrulama bağlantısını Auth emülatörü terminalinde açın.';
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        final message = firebaseAccountErrorMessage(
          error.code,
          fallback: sendLink
              ? 'Doğrulama bağlantısı oluşturulamadı. Tekrar deneyin.'
              : 'Doğrulama durumu kontrol edilemedi. Tekrar deneyin.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } finally {
      if (mounted) setState(() => checkingEmail = false);
    }
  }
  Future<void> _declareGender(String gender) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _savingGender || _declaredGender != null) return;
    setState(() => _savingGender = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid)
          .set({'declaredGender': gender}, SetOptions(merge: true));
      if (mounted && FirebaseAuth.instance.currentUser?.uid == user.uid) {
        setState(() => _declaredGender = gender);
      }
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Cinsiyet beyanı kaydedilemedi.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _savingGender = false);
    }
  }

  Future<void> pickProfileImage() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );

    if (image == null) return;

    final bytes = await image.readAsBytes();

    if (!mounted) return;
    if (FirebaseAuth.instance.currentUser?.uid != user.uid) return;

    try {
      if (_storagePhotos) {
        final contentType = _photoType(bytes);
        if (contentType == null || bytes.length > _maxPhotoBytes) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('En fazla 1 MB boyutunda JPEG veya PNG seçin.'),
          ));
          return;
        }
        await _photo(user.uid).putData(bytes, SettableMetadata(contentType: contentType));
      } else {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .set({'profileImage': Blob(bytes)}, SetOptions(merge: true));
      }
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Profil fotoğrafı kaydedilemedi. Tekrar deneyin.'),
        ));
      }
      return;
    }

    if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) return;

    setState(() {
      profileImage = bytes;
    });
  }
  @override
  void initState() {
    super.initState();
    if (widget.preview case final preview?) {
      userName = preview.name;
      userBio = preview.bio;
    } else {
      _loadProfile();
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) _loadPrivateDetails(uid);
    }
  }

  late final _creatorStats = widget.preview == null ? _watchCreatorStats() : null;

  Stream<DocumentSnapshot<Map<String, dynamic>>>? _watchCreatorStats() {
    final user = FirebaseAuth.instance.currentUser;
    return user == null ? null : FirebaseFirestore.instance
        .collection('chatmiuCreatorStats').doc(user.uid).snapshots();
  }

  Future<void> _loadProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (!mounted) return;

      final data = doc.data();

      setState(() {
        userName = data?['username'] ?? 'Kullanıcı Adı';
        userBio = data?['bio'] ?? '';
        _declaredGender = data?['declaredGender'] as String?;
        profileImage = (data?['profileImage'] as Blob?)?.bytes;
        final birthDate = data?['birthDate'] as Map<String, dynamic>?;
        _birthDay = birthDate?['day'] as int?;
        _birthMonth = birthDate?['month'] as int?;
        _birthYear = birthDate?['year'] as int?;
      });
      if (_storagePhotos) {
        try {
          final stored = await _photo(user.uid).getData(_maxPhotoBytes);
          if (stored != null && mounted && FirebaseAuth.instance.currentUser?.uid == user.uid) {
            setState(() => profileImage = stored);
          }
        } on FirebaseException catch (error) {
          if (error.code != 'object-not-found') {
            debugPrint('Storage profil fotoğrafı okunamadı: ${error.code}');
          }
        }
      }
    } catch (e) {
      debugPrint('Profil yükleme hatası: $e');
    }
  }
  @override
  Widget build(BuildContext context) {
    final followUid = profileFollowsEnabled && widget.preview == null
        ? FirebaseAuth.instance.currentUser?.uid : null;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ChatmiuProfileHeader(
          name: userName,
          bio: userBio,
          cover: _coverImage == null ? null : MemoryImage(_coverImage!),
          onChangeCover: widget.preview == null ? _changeCover : null,
          avatar: GestureDetector(
            onTap: widget.preview == null ? pickProfileImage : null,
            child: CircleAvatar(
              radius: 42,
              backgroundColor: ChatmiuTheme.background,
              backgroundImage: profileImage == null ? null : MemoryImage(profileImage!),
              child: profileImage == null ? const Icon(Icons.person_outline, size: 38) : null,
            ),
          ),
          details: followUid != null
            ? ProfileFollowCounts(key: ValueKey(followUid), uid: followUid)
            : _creatorStats == null ? const _ProfileCounts() :
            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _creatorStats,
              builder: (context, snapshot) {
                final fields = snapshot.data?.data();
                final level = fields?['level'];
                final followers = fields?['followerCount'];
                return Column(children: [
                  if (level is int) Text('Yayıncı seviyesi $level'),
                  _ProfileCounts(followers: followers is int && followers >= 0 &&
                    snapshot.data?.metadata.isFromCache == false ? followers : null),
                ]);
              },
            ),
        ),
        if (FirebaseAuth.instance.currentUser case final user? when widget.preview == null)
          ProfileDecorations(key: ValueKey(user.uid), uid: user.uid),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const ChatmiuCoinIcon(),
            title: const Text('Jeton Bakiyesi'),
            trailing: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: _wallet,
                  builder: (context, snapshot) {
                    final wallet = snapshot.data?.data();
                    final purchased = wallet?['purchased'] as int? ?? 0;
                    final bonus = wallet?['bonus'] as int? ?? 0;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (widget.preview case final preview?)
                          Text('${preview.balance}', style: const TextStyle(
                            fontSize: 23, fontWeight: FontWeight.bold,
                          ))
                        else if (snapshot.hasError || _wallet == null)
                          const Text('Alınamadı')
                        else if (!snapshot.hasData)
                          const SizedBox(width: 64, child: LinearProgressIndicator())
                        else
                          Text('${purchased + bonus}', style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.bold,
                          )),
                      ],
                    );
                  },
                ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.workspace_premium_outlined, color: Color(0xFFFFDE9F)),
            title: const Text('VIP Üyelik'),
            subtitle: const Text('Ayrıcalıkları keşfetmek için dokunun'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ChatmiuVipPage()),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _detailsCard('İlgi Alanları', Icons.interests_outlined, _interests,
          widget.preview == null ? () => _editTags(
            title: 'İlgi Alanları', key: 'interests', values: _interests,
            choices: const ['Müzik', 'Oyun', 'Sinema', 'Seyahat', 'Spor', 'Sanat', 'Kitap', 'Teknoloji'],
          ) : null),
        _detailsCard('Konuşulan Diller', Icons.translate, _languages,
          widget.preview == null ? () => _editTags(
            title: 'Konuşulan Diller', key: 'languages', values: _languages,
            choices: const ['Türkçe', 'İngilizce', 'Almanca', 'Fransızca', 'İspanyolca', 'Arapça'],
          ) : null),
        Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: widget.preview == null ? pickProfileImage : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ListTile(
                  leading: Icon(Icons.photo_library_outlined, color: ChatmiuTheme.accent),
                  title: Text('Fotoğraf Galerisi'),
                  subtitle: Text('Mevcut profil fotoğrafı · Yeni fotoğraf eklemek için dokunun'),
                ),
                if (profileImage case final bytes?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.memory(bytes, width: 90, height: 90, fit: BoxFit.cover),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        const Text(
          'HESAP AYARLARI',
          style: TextStyle(
            color: Colors.white54,
            letterSpacing: 1.5,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),
        menuItem(context, Icons.person_outline, 'Profili Düzenle'),
        menuItem(context, Icons.auto_stories, 'Hikayelerim ve Anlar'),
        if (ChatmiuEnvironment.cloud)
          ListTile(
            title: const Text('Eşleşme için cinsiyet beyanı'),
            subtitle: Text(switch (_declaredGender) {
              'male' => 'Erkek',
              'female' => 'Kadın',
              _ => 'Beyan kaydedildikten sonra uygulamadan değiştirilemez.',
            }),
            trailing: _declaredGender == null
                ? PopupMenuButton<String>(
                    enabled: widget.preview == null && !_savingGender,
                    tooltip: 'Kendi beyanını seç',
                    onSelected: _declareGender,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'male', child: Text('Erkek')),
                      PopupMenuItem(value: 'female', child: Text('Kadın')),
                    ],
                  )
                : null,
          ),
        ListTile(
          leading: const Icon(Icons.verified_outlined, color: ChatmiuTheme.accent),
          title: const Text('E-posta Doğrulama'),
          subtitle: Text(
            (widget.preview != null || FirebaseAuth.instance.currentUser?.emailVerified == true)
                ? 'Doğrulandı'
                : 'Bağlantı göndermek için dokunun',
          ),
          enabled: !checkingEmail,
          onTap: (widget.preview != null || FirebaseAuth.instance.currentUser?.emailVerified == true)
              ? null
              : () => updateEmailVerification(sendLink: true),
          trailing: IconButton(
            tooltip: 'Doğrulamayı kontrol et',
            onPressed: widget.preview != null || checkingEmail
                ? null
                : () => updateEmailVerification(sendLink: false),
            icon: const Icon(Icons.refresh),
          ),
        ),
        menuItem(context, Icons.settings_outlined, 'Ayarlar'),
        menuItem(context, Icons.notifications_none, 'Bildirimler'),
        menuItem(context, Icons.shield_outlined, 'Gizlilik ve Güvenlik'),
        menuItem(context, Icons.block, 'Engellenen Kullanıcılar'),
        menuItem(context, Icons.visibility, 'Profilimi Kim Gördü?'),
        menuItem(context, Icons.support_agent, 'Yardım ve Destek'),
        const SizedBox(height: 15),
        menuItem(context, Icons.logout, 'Çıkış Yap', color: Colors.redAccent),
      ],
    );
  }

  Widget menuItem(
      BuildContext context,
      IconData icon,
      String title, {
        Color color = ChatmiuTheme.accent,
      }) {
    return Column(
      children: [
        ListTile(
          onTap: widget.preview != null ? null : () async {
            if (title == 'Çıkış Yap') {
              await FirebaseAuth.instance.signOut();
              if (!context.mounted) return;
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(
                  builder: (context) => const LoginPage(),
                ),
                    (route) => false,
              );
              return;
            }
            if (title == 'Ayarlar') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SettingsPage(),
                ),
              );
              return;
            }
            if (title == 'Profili Düzenle') {
              final user = FirebaseAuth.instance.currentUser;
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => EditProfilePage(
                    name: userName,
                    bio: userBio,
                    birthDay: _birthDay,
                    birthMonth: _birthMonth,
                    birthYear: _birthYear,
                  )
                ),
              );

              if (result != null && mounted && user != null &&
                  FirebaseAuth.instance.currentUser?.uid == user.uid) {

                try {
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(user.uid)
                      .set({
                    'username': result['name'],
                    'bio': result['bio'],
                    'birthDate': result['birthDate'],
                    'age': result['age'],
                  }, SetOptions(merge: true));
                } on FirebaseException catch (error) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(error.code == 'permission-denied'
                        ? 'Bu profili düzenleme izni reddedildi.'
                        : 'Profil kaydedilemedi. Tekrar deneyin.'),
                  ));
                  return;
                }
                if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) return;
                setState(() {
                  userName = result['name'];
                  userBio = result['bio'];
                  final birthDate = result['birthDate'] as Map<String, dynamic>?;
                  _birthDay = birthDate?['day'] as int?;
                  _birthMonth = birthDate?['month'] as int?;
                  _birthYear = birthDate?['year'] as int?;
                });
              }
              return;
            }
            if (title == 'Hikayelerim ve Anlar') {
              final user = FirebaseAuth.instance.currentUser;
              final uid = user?.uid ?? 'guest_user';
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ChatmiuStoriesPage(uid: uid),
                ),
              );
              return;
            }
            if (title == 'Gizlilik ve Güvenlik') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const PrivacySettingsPage(),
                ),
              );
              return;
            }
            if (title == 'Bildirimler') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const NotificationSettingsPage(),
                ),
              );
              return;
            }
            if (title == 'Engellenen Kullanıcılar') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const BlockedUsersPage(),
                ),
              );
              return;
            }
            if (title == 'Profilimi Kim Gördü?') {
              final user = FirebaseAuth.instance.currentUser;
              if (user != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ProfileVisitorsPage(uid: user.uid),
                  ),
                );
              }
              return;
            }
            if (title == 'Yardım ve Destek') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const HelpSupportPage(),
                ),
              );
              return;
            }
          },
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 5,
          ),
          leading: Icon(icon, color: color),
          title: Text(title),
          trailing: const Icon(
            Icons.chevron_right,
            color: Colors.white38,
          ),
        ),
        const Divider(color: Colors.white10),
      ],
    );
  }
}
