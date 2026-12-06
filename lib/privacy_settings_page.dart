import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'chatmiu_theme.dart';
class PrivacySettingsPage extends StatefulWidget {
  const PrivacySettingsPage({super.key});

  @override
  State<PrivacySettingsPage> createState() =>
      _PrivacySettingsPageState();
}

class _PrivacySettingsPageState
    extends State<PrivacySettingsPage> {
  bool privateProfile = true;
  bool onlineStatus = false;
  bool readReceipts = false;
  bool showTyping = true;
  @override
  void initState() {
    super.initState();
    loadSettings();
  }

  Future<void> loadSettings() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (!mounted) return;
      if (FirebaseAuth.instance.currentUser?.uid != user.uid) return;

      final data = doc.data();

      setState(() {
        privateProfile = data?['privacy_private'] ?? true;
        onlineStatus = data?['privacy_online'] ?? false;
        readReceipts = data?['privacy_read'] ?? false;
        showTyping = data?['privacy_typing'] != false;
      });
    } catch (e) {
      debugPrint('Ayar yükleme hatası: $e');
    }
  }

  Future<void> saveSetting(String field, bool value) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set({field: value}, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Ayar kaydetme hatası: $e');
    }
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Gizlilik ve Güvenlik'),
        backgroundColor: ChatmiuTheme.panel,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        children: [
          SwitchListTile(
            title: const Text('Gizli Profil'),
            value: privateProfile,
            onChanged: (value) {
              setState(() => privateProfile = value);
              saveSetting('privacy_private', value);
            },
          ),
          SwitchListTile(
            title: const Text('Çevrimiçi Durumumu Göster'),
            subtitle: const Text('Kapalıyken diğer test hesapları durumunuzu göremez.'),
            value: onlineStatus,
            onChanged: (value) {
              setState(() => onlineStatus = value);
              saveSetting('privacy_online', value);
            },
          ),
          SwitchListTile(
            title: const Text('Yazıyor Bilgisi'),
            subtitle: const Text('Kapalıyken karşı taraf yazdığınızı göremez.'),
            value: showTyping,
            onChanged: (value) {
              setState(() => showTyping = value);
              saveSetting('privacy_typing', value);
            },
          ),
          SwitchListTile(
            title: const Text('Okundu Bilgisi'),
            value: readReceipts,
            onChanged: (value) {
              setState(() => readReceipts = value);
              saveSetting('privacy_read', value);
            },
          ),
        ],
      ),
    );
  }
}