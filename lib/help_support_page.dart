import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chatmiu_support.dart';
import 'chatmiu_theme.dart';

class HelpSupportPage extends StatelessWidget {
  const HelpSupportPage({super.key});

  void openPage(BuildContext context, String title, String content) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: ChatmiuTheme.background,
          appBar: AppBar(
            title: Text(title),
            backgroundColor: ChatmiuTheme.panel,
            foregroundColor: Colors.white,
          ),
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              content,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
              ),
            ),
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
        title: const Text('Yardım ve Destek'),
        backgroundColor: ChatmiuTheme.panel,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.quiz_outlined),
            title: const Text('Sıkça Sorulan Sorular'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(
              context,
              'Sıkça Sorulan Sorular',
              'Profilinizi Hesabım bölümünden düzenleyebilirsiniz.',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.support_agent),
            title: const Text('Canlı Destek'),
            subtitle: const Text('Coin, Giriş, E-posta ve Hesap Sorunları'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final user = FirebaseAuth.instance.currentUser;
              final uid = user?.uid ?? 'guest_support';
              Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) => ChatmiuSupport(db: FirebaseFirestore.instance, uid: uid),
              ));
            },
          ),
          ListTile(
            leading: const Icon(Icons.warning),
            title: const Text('Sorun Bildir'),
            subtitle: const Text('Hata ve teknik aksaklık bildirimi'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final user = FirebaseAuth.instance.currentUser;
              final uid = user?.uid ?? 'guest_support';
              Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) => ChatmiuSupport(db: FirebaseFirestore.instance, uid: uid),
              ));
            },
          ),
          ListTile(
            leading: const Icon(Icons.security),
            title: const Text('Güvenlik Merkezi'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(
              context,
              'Güvenlik Merkezi',
              'Kişisel bilgilerinizi ve şifrenizi paylaşmayın.',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Gizlilik Politikası'),
            subtitle: const Text('Resmi gizlilik ve veri politikamız'),
            trailing: const Icon(Icons.open_in_browser),
            onTap: () async {
              const url = 'https://thread-lipstick-755.notion.site/CHATM-U-G-ZL-L-K-POL-T-KASI-429331d4cef5805184aec22b7bfcf7e0?pvs=73';
              final uri = Uri.parse(url);
              try {
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                } else {
                  if (context.mounted) {
                    showDialog(
                      context: context,
                      builder: (_) => AlertDialog(
                        title: const Text('Gizlilik Politikası'),
                        content: SelectableText(url),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
                        ],
                      ),
                    );
                  }
                }
              } catch (_) {
                if (context.mounted) {
                  showDialog(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const Text('Gizlilik Politikası'),
                      content: SelectableText(url),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
                      ],
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }
}