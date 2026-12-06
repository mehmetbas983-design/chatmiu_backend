import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'chatmiu_theme.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState
    extends State<NotificationSettingsPage> {
  bool messages = true;
  bool matches = true;
  bool announcements = false;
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

      final data = doc.data();

      setState(() {
        messages = data?['notifications_messages'] ?? true;
        matches = data?['notifications_matches'] ?? true;
        announcements = data?['notifications_announcements'] ?? false;
      });
    } catch (e) {
      debugPrint('Bildirim yükleme hatası: $e');
    }
  }

  Future<void> saveSettings() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set({
        'notifications_messages': messages,
        'notifications_matches': matches,
        'notifications_announcements': announcements,
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Bildirim kaydetme hatası: $e');
    }
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Bildirimler'),
        backgroundColor: ChatmiuTheme.background,
        foregroundColor: ChatmiuTheme.text,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Mesaj Bildirimleri', style: TextStyle(color: ChatmiuTheme.text)),
            value: messages,
            activeColor: ChatmiuTheme.pink,
            onChanged: (value) {
              setState(() => messages = value);
              saveSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Eşleşme Bildirimleri', style: TextStyle(color: ChatmiuTheme.text)),
            value: matches,
            activeColor: ChatmiuTheme.pink,
            onChanged: (value) {
              setState(() => matches = value);
              saveSettings();
            },
          ),
          SwitchListTile(
            title: const Text('Duyurular', style: TextStyle(color: ChatmiuTheme.text)),
            value: announcements,
            activeColor: ChatmiuTheme.pink,
            onChanged: (value) {
              setState(() => announcements = value);
              saveSettings();
            },
          ),
        ],
      ),
    );
  }
}
