import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'admin_firebase_session.dart';
import 'admin_panel.dart';
import 'firebase_account_error_message.dart';

class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _message;

  Future<void> _signIn() async {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _message = 'E-posta adresinizi ve şifrenizi girin.');
      return;
    }

    setState(() {
      _busy = true;
      _message = null;
    });
    AdminFirebaseSession? session;
    try {
      final admin = session = await AdminFirebaseSession.getInstance();
      if (!mounted) return;
      final authorized = await admin.signIn(email, password);
      if (!mounted) return;
      if (!authorized) {
        setState(() => _message = 'Bu hesabın yönetici yetkisi yok.');
        return;
      }

      _password.clear();
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => AdminPanel(auth: admin.auth, firestore: admin.firestore),
        ),
      );
    } on FirebaseException catch (error) {
      if (mounted) {
        setState(() => _message = error.code == 'admin-local-only'
            ? 'Panel yalnızca yerel demo ortamında açılır.'
            : firebaseAccountErrorMessage(
                error.code,
                fallback: 'Yönetici girişi tamamlanamadı. Tekrar deneyin.',
              ));
      }
    } finally {
      try {
        await session?.signOut();
      } on FirebaseException {
        if (mounted) {
          setState(() => _message = 'Yönetici oturumu kapatılamadı. Tekrar deneyin.');
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Yönetici Girişi')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _email,
                    enabled: !_busy,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Yönetici e-postası'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _password,
                    enabled: !_busy,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Şifre'),
                    onSubmitted: (_) => _signIn(),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _signIn,
                    child: const Text('Panele Giriş Yap'),
                  ),
                  if (_message case final message?)
                    Text(message, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
