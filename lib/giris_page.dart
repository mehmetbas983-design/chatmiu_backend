import 'adult_declaration.dart';
import 'chatmiu_environment.dart';
import 'admin_login_page.dart';
import 'firebase_account_error_message.dart';
import 'live_demo_chat_store.dart';
import 'main.dart';
import 'package:material_ui/material_ui.dart';

import 'chatmiu_brand.dart';
import 'chatmiu_theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool hidePassword = true;
  bool registerMode = false;
  bool busy = false;
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final usernameController = TextEditingController();
  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    usernameController.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-.65, -.85),
            radius: 1.1,
            colors: [Color(0xFF472446), Color(0xFF2D1D38), ChatmiuTheme.background],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints:
                const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    const ChatmiuLogo(size: 88),
                    const SizedBox(height: 16),
                    const ChatmiuWordmark(),
                    const SizedBox(height: 24),
                    Text(
                      registerMode
                          ? 'Hesap Oluştur'
                          : 'Hoş geldin!',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 25),
                    if (registerMode) ...[
                      TextField(
                        controller: usernameController,
                        decoration: fieldStyle(
                          'Kullanıcı adı',
                          Icons.person_outline,
                        ),
                      ),
                      const SizedBox(height: 15),
                    ],
                    TextField(
                      controller: emailController,
                      keyboardType:
                      TextInputType.emailAddress,
                      decoration: fieldStyle(
                        'E-posta adresi',
                        Icons.mail_outline,
                      ),
                    ),
                    const SizedBox(height: 15),
                    TextField(
                      controller: passwordController,
                      obscureText: hidePassword,
                      decoration: fieldStyle(
                        'Şifre',
                        Icons.lock_outline,
                      ).copyWith(
                        suffixIcon: IconButton(
                          icon: Icon(
                            hidePassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                          onPressed: () {
                            setState(() {
                              hidePassword =
                              !hidePassword;
                            });
                          },
                        ),
                      ),
                    ),

                    const SizedBox(height: 25),
                    Container(
                      width: double.infinity,
                      height: 56,
                      decoration: BoxDecoration(
                        color: busy ? ChatmiuTheme.elevatedPanel : null,
                        gradient: busy ? null : ChatmiuTheme.actionGradient,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          elevation: 0,
                          backgroundColor: Colors.transparent,
                          disabledBackgroundColor: Colors.transparent,
                          foregroundColor: ChatmiuTheme.text,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: busy ? null : submit,
                        child: Text(
                          registerMode ? 'Kayıt Ol' : 'Giriş Yap',
                        ),







                      ),
                    ),
                    if (!registerMode)
                      TextButton(
                        onPressed: busy ? null : resetPassword,
                        child: const Text('Şifremi Unuttum'),
                      ),
                    const SizedBox(height: 15),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: OutlinedButton(
                        onPressed: busy ? null : () {
                          setState(() {
                            registerMode = !registerMode;
                          });
                        },
                        child: Text(
                          registerMode
                              ? 'Giriş Ekranına Dön'
                              : 'Hesap Oluştur',
                        ),
                      ),
                    ),
                    if (!registerMode)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => Navigator.of(context).push<void>(
                                MaterialPageRoute(
                                  builder: (_) => const AdminLoginPage(),
                                ),
                              ),
                        child: const Text('Yönetici Girişi'),
                      ),
                    const SizedBox(height: 25),
                    const Icon(
                      Icons.shield_outlined,
                      color: ChatmiuTheme.accent,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Gizlilik ve Güvenlik',
                      style: TextStyle(
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> submit() async {
    final email = emailController.text.trim();
    final password = passwordController.text;
    final username = usernameController.text.trim();
    if (email.isEmpty || password.isEmpty ||
        (registerMode && username.isEmpty)) {
      showMessage('Lütfen tüm alanları doldurun.');
      return;
    }

    setState(() => busy = true);
    try {
      final auth = FirebaseAuth.instance;
      if (registerMode) {
        final credential = await auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        final user = credential.user!;
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'username': username,
          'bio': '',
          adultDeclarationField: false,
          'createdAt': FieldValue.serverTimestamp(),
        });
        await LiveDemoChatStore.ensureWelcomeAndAccess(user.uid, username);
        try {
          final ticketRef = FirebaseFirestore.instance.collection('chatmiuSupportTickets').doc();
          final eventRef = ticketRef.collection('events').doc();
          await FirebaseFirestore.instance.runTransaction((transaction) async {
            transaction.set(ticketRef, {
              'owner': user.uid,
              'category': 'account',
              'status': 'waiting',
              'updatedAt': FieldValue.serverTimestamp(),
              'lastEvent': eventRef.id,
              'lastUserEvent': eventRef.id,
              'staffReadEvent': '',
            });
            transaction.set(eventRef, {
              'kind': 'message',
              'body': '🎉 Chatmiu Ailesine Hoş Geldin! 💜\n\n'
                      'Merhaba $username! Chatmiu dünyasına katıldığın için çok heyecanlıyız. 🚀\n'
                      'Burada yeni insanlarla tanışabilir, canlı yayınları keşfedebilir, harika hediyeler gönderebilir ve güvenli bir şekilde sohbet edebilirsin. ✨\n\n'
                      'Herhangi bir sorunda, önerinde veya yardıma ihtiyaç duyduğunda \'Yardım ve Destek\' bölümünden bize dilediğin zaman ulaşabilirsin. 🤝\n\n'
                      'Keyifli sohbetler dileriz! 🌟',
              'actor': 'chatmiu_system',
              'createdAt': FieldValue.serverTimestamp(),
            });
          });
        } catch (e) {
          debugPrint('Chatmiu Welcome Message Error: $e');
        }
        try {
          await user.sendEmailVerification();
          if (mounted) {
            showMessage(ChatmiuEnvironment.cloud
                ? 'E-posta doğrulama bağlantısını gelen kutunuzda açın.'
                : 'Doğrulama bağlantısını Auth emülatörü terminalinde açın.');
          }
        } on FirebaseAuthException catch (error) {
          if (mounted) {
            showMessage(
              firebaseAccountErrorMessage(
                error.code,
                fallback: 'Doğrulama bağlantısı oluşturulamadı. '
                    'Hesabım bölümünden tekrar deneyin.',
              ),
            );
          }
        }
      } else {
        await auth.signInWithEmailAndPassword(email: email, password: password);
      }

      final signedIn = auth.currentUser;
      if (!mounted || signedIn == null) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (context) => AdultDeclarationGate(
          user: signedIn,
          child: const MainPage(),
          onExit: () => Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(builder: (_) => const LoginPage()),
          ),
        )),
      );
    } on FirebaseAuthException catch (error) {
      assert(() {
        final operation = registerMode ? 'signup' : 'signin';
        debugPrint(
          'Chatmiu Auth: operation=$operation mode=${ChatmiuEnvironment.mode} '
          'code=${error.code}',
        );
        return true;
      }());
      if (mounted) {
        if (registerMode && error.code == 'email-already-in-use') {
          setState(() {
            registerMode = false;
          });
          showMessage('Bu e-posta adresiyle bir hesap var. Giriş yaparak devam edin.');
          return;
        }
        showMessage(
          !ChatmiuEnvironment.cloud && error.code == 'network-request-failed'
              ? 'Yerel Firebase emülatörüne ulaşılamadı. Bulut için '
                  'Chatmiu Android Cloud yapılandırmasını kullanın.'
              : firebaseAccountErrorMessage(
                  error.code,
                  fallback: registerMode
                      ? 'Kayıt tamamlanamadı. Tekrar deneyin.'
                      : 'Giriş yapılamadı. Tekrar deneyin.',
                ),
        );
      }
    } on FirebaseException catch (error) {
      assert(() {
        debugPrint('Chatmiu Firestore: operation=create-profile code=${error.code}');
        return true;
      }());
      await FirebaseAuth.instance.signOut();
      if (mounted) {
        setState(() {
          registerMode = false;
        });
        showMessage(error.code == 'permission-denied'
            ? 'Hesap oluşturuldu ancak profil yazma izni reddedildi. '
                'İzin sorunu giderildiğinde aynı hesapla giriş yapabilirsiniz.'
            : 'Hesap oluşturuldu ancak profil kaydedilemedi. '
                'Aynı hesapla giriş yaparak profili tamamlayabilirsiniz.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resetPassword() async {
    final email = emailController.text.trim();
    if (email.isEmpty) {
      showMessage('Şifrenizi sıfırlamak için e-posta adresinizi girin.');
      return;
    }

    const confirmation = ChatmiuEnvironment.cloud
        ? 'Hesap varsa şifre sıfırlama bağlantısı e-posta adresinize gönderilir.'
        : 'Hesap varsa bağlantı Auth emülatörü terminalinde gösterilir.';
    setState(() => busy = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) showMessage(confirmation);
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        showMessage(
          error.code == 'user-not-found'
              ? confirmation
              : firebaseAccountErrorMessage(
                  error.code,
                  fallback: 'Şifre sıfırlama isteği tamamlanamadı. Tekrar deneyin.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  InputDecoration fieldStyle(
      String label,
      IconData icon,
      ) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(
        icon,
        color: ChatmiuTheme.accent,
      ),
      filled: true,
      fillColor: ChatmiuTheme.panel,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
      ),
    );
  }
}
