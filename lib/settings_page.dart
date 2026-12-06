import 'package:material_ui/material_ui.dart';

import 'chatmiu_theme.dart';
import 'chatmiu_match_service.dart';
import 'notification_settings_page.dart';
import 'privacy_settings_page.dart';
import 'blocked_users_page.dart';
import 'help_support_page.dart';
import 'giris_page.dart';
import 'package:firebase_auth/firebase_auth.dart';
class _AccountDeletionDialog extends StatefulWidget {
  const _AccountDeletionDialog();

  @override
  State<_AccountDeletionDialog> createState() => _AccountDeletionDialogState();
}

class _AccountDeletionDialogState extends State<_AccountDeletionDialog> {
  bool _sending = false;
  String? _message;
  bool _accepted = false;

  Future<void> _submit() async {
    setState(() {
      _sending = true;
      _message = null;
    });
    try {
      final result = await MatchService.request('/account-deletion-request', {});
      if (result['status'] != 'pending') {
        throw const MatchServiceError('Talep durumu doğrulanamadı.');
      }
      if (!mounted) return;
      setState(() {
        _accepted = true;
        _message = 'Talebiniz kaydedildi ve işleme alınmayı bekliyor.';
      });
    } on MatchServiceError catch (error) {
      if (mounted) setState(() => _message = error.message);
    } on FirebaseAuthException {
      if (mounted) setState(() => _message = 'Oturum doğrulanamadı. Tekrar giriş yapın.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_sending,
      child: AlertDialog(
        title: const Text('Hesap silme talebi'),
        content: Text(_message ?? 'Hesabınızın silinmesi için talep göndermek istiyor musunuz?'),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: Text(_accepted ? 'Kapat' : 'Vazgeç'),
          ),
          if (!_accepted)
            FilledButton(
              onPressed: _sending ? null : _submit,
              child: Text(_sending ? 'Gönderiliyor…' : 'Talebi gönder'),
            ),
        ],
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  void openPage(BuildContext context, Widget page) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => page),
    );
  }

  Future<void> _requestDeletion(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _AccountDeletionDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ChatmiuTheme.background,
      appBar: AppBar(
        title: const Text('Ayarlar'),
        backgroundColor: ChatmiuTheme.panel,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            child: Column(
              children: [
          ListTile(
            leading: const Icon(Icons.notifications),
            title: const Text('Bildirimler'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(
              context,
              const NotificationSettingsPage(),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.lock),
            title: const Text('Gizlilik'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(
              context,
              const PrivacySettingsPage(),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.block),
            title: const Text('Engellenen Kullanıcılar'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(
              context,
              const BlockedUsersPage(),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Yardım ve Destek'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(
              context,
              const HelpSupportPage(),
            ),
          ),
              ],
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Hesap silme talebi'),
              onTap: () => _requestDeletion(context),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: const Text(
              'Çıkış Yap',
              style: TextStyle(color: Colors.red),
            ),
            onTap: () async {
              debugPrint('CIKIS BUTONUNA BASILDI');
              await FirebaseAuth.instance.signOut();
              if (!context.mounted) return;
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(
                  builder: (context) => const LoginPage(),
                ),
                    (route) => false,
              );
            },
            ),
          ),
        ],
      ),
    );
  }
}