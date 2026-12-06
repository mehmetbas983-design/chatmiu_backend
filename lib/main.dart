
import 'dart:async';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kDebugMode, kIsWeb, kReleaseMode;
import 'package:material_ui/material_ui.dart';

import 'chatmiu_brand.dart';
import 'chatmiu_decorations.dart';
import 'chatmiu_coin_icon.dart';
import 'chatmiu_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'profile_page.dart' as profile;
import 'chat_page.dart' as chat;
import 'match_page.dart' as match;
import 'discover_page.dart' as discover;
import 'giris_page.dart' as login;
import 'demo_presence.dart';
import 'live_demo_chat_store.dart';
import 'live_demo_inbox.dart';
import 'local_emulator.dart';
import 'chatmiu_environment.dart';
import 'adult_declaration.dart';
import 'chatmiu_message_push.dart';
import 'chatmiu_notifications.dart';
import 'notification_sound_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chatmiu_data.dart';
import 'profile_visitors_page.dart' as profile_visitors;
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(ChatmiuNotifications.instance.initialize());
  final missingAndroidConfig = !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !const bool.hasEnvironment('CHATMIU_ENV');
  runApp(SohbetApp(
    initialization: missingAndroidConfig ? null : _initializeFirebase(),
    missingAndroidConfig: missingAndroidConfig,
  ));
}

Future<void> _initializeFirebase() async {
  if (kReleaseMode && !ChatmiuEnvironment.cloud) {
    throw StateError('Yayımlanan Chatmiu sürümü bulut yapılandırması gerektirir.');
  }
  if (ChatmiuEnvironment.cloud &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android) {
    final app = await Firebase.initializeApp();
    if (app.options.projectId != ChatmiuEnvironment.projectId) {
      throw StateError('Android Firebase projesi bulut ayarlarıyla eşleşmiyor.');
    }
  } else {
    await Firebase.initializeApp(options: ChatmiuEnvironment.options());
  }
  if (!ChatmiuEnvironment.cloud) {
    final emulatorHost = localEmulatorHost;
    await FirebaseAuth.instance.useAuthEmulator(emulatorHost, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(emulatorHost, 8081);
  }
  ChatmiuMessagePush.start();
  if (kDebugMode) {
    final emulatorStatus = ChatmiuEnvironment.cloud ? 'off' : 'on';
    debugPrint('Chatmiu Firebase: mode=${ChatmiuEnvironment.mode}, '
        'project=${Firebase.app().options.projectId}, '
        'authEmulator=$emulatorStatus, firestoreEmulator=$emulatorStatus');
  }
}

class SohbetApp extends StatelessWidget {
  const SohbetApp({
    super.key,
    this.initialization,
    this.missingAndroidConfig = false,
  });

  final Future<void>? initialization;
  final bool missingAndroidConfig;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      restorationScopeId: 'chatmiu_root',
      theme: ChatmiuTheme.dark(),
      home: missingAndroidConfig
          ? const Scaffold(
              body: Center(
                child: Text('Android için Chatmiu Android Cloud yapılandırmasını seçin.'),
              ),
            )
          : FutureBuilder<void>(
              future: initialization,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Scaffold(
                    body: Center(
                      child: Text('Chatmiu bağlantı yapılandırması kontrol edilmeli.'),
                    ),
                  );
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const ChatmiuSplash();
                }
                return const _RestoreSession();
              },
            ),
    );
  }
}

class _RestoreSession extends StatefulWidget {
  const _RestoreSession();

  @override
  State<_RestoreSession> createState() => _RestoreSessionState();
}

class _RestoreSessionState extends State<_RestoreSession> {
  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      return AdultDeclarationGate(
        key: ValueKey(user.uid),
        user: user,
        child: const MainPage(),
        onExit: () => setState(() {}),
      );
    }

    return FutureBuilder<User?>(
      future: FirebaseAuth.instance.authStateChanges().first,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const ChatmiuSplash();
        }
        final authUser = snapshot.data;
        if (authUser == null) return const login.LoginPage();
        return AdultDeclarationGate(
          key: ValueKey(authUser.uid),
          user: authUser,
          child: const MainPage(),
          onExit: () => setState(() {}),
        );
      },
    );
  }
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int selectedIndex = 1;
  bool _suspensionShown = false;
  late final _moderation = _watchModeration();
  late final _live = LiveDemoChatStore.forCurrentAccount();
  LiveDemoInbox? _inbox;
  StreamSubscription<String?>? _notificationSubscription;

  @override
  void initState() {
    super.initState();
    _checkDailyReward();
    _notificationSubscription = ChatmiuNotifications.instance.onNotificationClick.listen((payload) {
      if (!mounted) return;
      if (payload == 'visitors') {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => profile_visitors.ProfileVisitorsPage(uid: uid),
            ),
          );
        }
      }
    });
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>>? _watchModeration() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid == null
        ? null
        : FirebaseFirestore.instance
            .collection('accountModeration')
            .doc(uid)
            .snapshots(includeMetadataChanges: true);
  }

  Future<void> _checkDailyReward() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final day = (DateTime.now().toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay).toString();
      final prefs = await SharedPreferences.getInstance();
      final lastShown = prefs.getInt('last_daily_reward_popup_day') ?? 0;

      if (lastShown.toString() == day) return;

      final data = ChatmiuData.current();
      if (data == null) return;

      final doc = await data.firestore.collection('chatmiuDailyRequests').doc(user.uid).collection('days').doc(day).get();

      if (!mounted) return;

      await prefs.setInt('last_daily_reward_popup_day', int.parse(day));

      if (!doc.exists) {
        Future.delayed(const Duration(milliseconds: 1000), () {
          if (!mounted) return;
          showDialog<void>(
            context: context,
            builder: (_) => _DailyRewardDialog(data: data),
          );
        });
      }
    } catch (e) {
      debugPrint('Daily reward auto check error: $e');
    }
  }

  final Set<int> _openedTabs = {1};

  List<Widget> get pages => [
    _openedTabs.contains(0) ? const discover.DiscoverPage() : const SizedBox.shrink(),
    match.MatchPage(visible: selectedIndex == 1),
    chat.ChatPage(inbox: _inbox),
    _openedTabs.contains(3) ? const profile.ProfilePage() : const SizedBox.shrink(),
  ];

  final titles = [
    'Keşfet',
    'Eşleşme',
    'Sohbetler',
    'Hesabım',
  ];

  @override
  Widget build(BuildContext context) {
    final moderation = _moderation;
    if (moderation == null) return _home();

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: moderation,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _accessMessage('Hesabın erişim durumu kontrol edilemedi.');
        }
        final document = snapshot.data;
        final state = document?.data();
        if (state?['suspended'] == true) {
          if (!_suspensionShown) {
            _suspensionShown = true;
            _inbox?.dispose();
            _inbox = null;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _suspensionShown) {
                Navigator.of(this.context).popUntil((route) => route.isFirst);
              }
            });
          }
          return _accessMessage('Bu hesap askıya alındı.');
        }
        if (document == null || document.metadata.isFromCache) {
          return const ChatmiuSplash();
        }
        _suspensionShown = false;
        return _home(warning: state?['lastAction'] == 'warning');
      },
    );
  }

  Widget _accessMessage(String message) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message),
            TextButton(
              onPressed: () async {
                await FirebaseAuth.instance.signOut();
                if (!mounted) return;
                Navigator.of(context).pushAndRemoveUntil<void>(
                  MaterialPageRoute(builder: (_) => const login.LoginPage()),
                  (_) => false,
                );
              },
              child: const Text('Çıkış Yap'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _notificationSubscription?.cancel();
    _inbox?.dispose();
    super.dispose();
  }

  void _playIncomingSound(InboxPreview message) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted || _suspensionShown ||
        lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }
    unawaited(NotificationSoundService.instance.playMessageSound(
      isChatmiu: message.senderUid == 'chatmiu_system',
    ));
  }

  void _showIncoming(InboxPreview message) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted || _suspensionShown ||
        lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }

    final preview = String.fromCharCodes(message.text.runes.take(72));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Yeni mesaj\n$preview'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _chatIcon(IconData icon) {
    final inbox = _inbox;
    if (inbox == null) return Icon(icon);
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) => Badge.count(
        count: inbox.totalUnread,
        backgroundColor: const Color(0xFF942074),
        textColor: Colors.white,
        isLabelVisible: inbox.totalUnread > 0,
        child: Icon(icon),
      ),
    );
  }

  Widget _home({bool warning = false}) {
    if (_live case final live?) {
      _inbox ??= LiveDemoInbox(
        live,
        onIncoming: _showIncoming,
        onIncomingSound: _playIncomingSound,
      );
    }
    return DemoPresencePublisher(child: _homeScaffold(warning: warning));
  }

  Widget _homeScaffold({required bool warning}) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ChatmiuTheme.background,
        title: Text(
          titles[selectedIndex],
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          if (selectedIndex == 1) const ChatmiuRewardActions(),
          if (selectedIndex == 0) const discover.DiscoverMenu(),
          IconButton(
            icon: const Icon(Icons.notifications_none),
            onPressed: () {
              final unread = _inbox?.totalUnread ?? 0;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(unread == 0
                    ? 'Yeni bildirim yok.'
                    : '$unread okunmamış mesajınız var.')),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (warning)
            const ListTile(
              leading: Icon(Icons.warning_amber),
              title: Text('Bu hesaba yönetici uyarısı verildi.'),
            ),
          Expanded(
            child: IndexedStack(index: selectedIndex, children: pages),
          ),
        ],
      ),
      bottomNavigationBar: ChatmiuNavigationShell(
        child: NavigationBar(
            selectedIndex: selectedIndex,
            onDestinationSelected: (index) {
              setState(() {
                _openedTabs.add(index);
                selectedIndex = index;
              });
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: ChatmiuSelectedIcon(child: Icon(Icons.explore)),
                label: 'Keşfet',
              ),
              const NavigationDestination(
                icon: Icon(Icons.shuffle),
                selectedIcon: ChatmiuSelectedIcon(child: Icon(Icons.shuffle)),
                label: 'Eşleşme',
              ),
              NavigationDestination(
                icon: _chatIcon(Icons.chat_bubble_outline),
                selectedIcon: ChatmiuSelectedIcon(child: _chatIcon(Icons.chat_bubble)),
                label: 'Sohbet',
              ),
              const NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: ChatmiuSelectedIcon(child: Icon(Icons.person)),
                label: 'Hesabım',
              ),
            ],
        ),
      ),
    );
  }
}

class ChatPage extends StatelessWidget {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    final names = ['Deniz', 'Ece', 'Mert'];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const TextField(
          decoration: InputDecoration(
            hintText: 'Sohbet ara...',
            prefixIcon: Icon(Icons.search),
            filled: true,
            fillColor: ChatmiuTheme.panel,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.all(
                Radius.circular(20),
              ),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 20),
        for (final name in names)
          Card(
            color: ChatmiuTheme.panel,
            child: ListTile(
              contentPadding: const EdgeInsets.all(12),
              leading: const CircleAvatar(
                radius: 26,
                backgroundColor: ChatmiuTheme.elevatedPanel,
                child: Icon(Icons.person),
              ),
              title: Text(name),
              subtitle: const Text('Örnek sohbet'),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
      ],
    );
  }
}

class MatchPage extends StatelessWidget {
  const MatchPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 150,
            height: 150,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [
                  ChatmiuTheme.accent,
                  Color(0xFF6035A8),
                ],
              ),
            ),
            child: const Icon(
              Icons.shuffle,
              size: 75,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 30),
          const Text(
            'Yeni bir sohbet',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          const Text('Eşleşme deneme ekranı'),
          const SizedBox(height: 30),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF942074),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(
                horizontal: 45,
                vertical: 18,
              ),
            ),
            onPressed: () {
              showDialog(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Deneme modu'),
                  content: const Text(
                    'Eşleşme arayüzü çalışıyor. '
                        'Gerçek kullanıcı bağlantısı henüz yok.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Tamam'),
                    ),
                  ],
                ),
              );
            },
            child: const Text('Eşleşmeyi Başlat'),
          ),
        ],
      ),
    );
  }
}

class DiscoverPage extends StatelessWidget {
  const DiscoverPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.explore,
            size: 90,
            color: ChatmiuTheme.accent,
          ),
          SizedBox(height: 20),
          Text(
            'Keşfet',
            style: TextStyle(fontSize: 28),
          ),
          SizedBox(height: 10),
          Text('Bu bölümü daha sonra geliştireceğiz.'),
        ],
      ),
    );
  }
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const CircleAvatar(
          radius: 50,
          backgroundColor: Color(0xFF7045A5),
          child: Icon(Icons.person, size: 60),
        ),
        const SizedBox(height: 15),
        const Center(
          child: Text(
            'Kullanıcı Adı',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 25),
        Card(
          color: const Color(0xFF35234F),
          child: const ListTile(
            leading: ChatmiuCoinIcon(size: 38),
            title: Text('Jeton Bakiyesi'),
            subtitle: Text('Deneme bakiyesi'),
            trailing: Text(
              '0',
              style: TextStyle(fontSize: 24),
            ),
          ),
        ),
        const SizedBox(height: 15),
        menuItem(Icons.edit, 'Profili Düzenle'),
        menuItem(Icons.workspace_premium, 'VIP Üyelik'),
        menuItem(Icons.settings, 'Ayarlar'),
        menuItem(Icons.shield_outlined, 'Gizlilik ve Güvenlik'),
        menuItem(Icons.block, 'Engellenen Kullanıcılar'),
        menuItem(Icons.support_agent, 'Yardım ve Destek'),
        menuItem(Icons.logout, 'Çıkış Yap'),
      ],
    );
  }

  Widget menuItem(IconData icon, String title) {
    return Card(
      color: const Color(0xFF241C40),
      child: ListTile(
        leading: Icon(icon, color: ChatmiuTheme.accent),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

class _DailyRewardDialog extends StatefulWidget {
  const _DailyRewardDialog({required this.data});
  final ChatmiuData data;

  @override
  State<_DailyRewardDialog> createState() => _DailyRewardDialogState();
}

class _DailyRewardDialogState extends State<_DailyRewardDialog> {
  bool _saving = false;
  bool _claimed = false;

  int _day() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  Future<void> _claim() async {
    if (_saving || _claimed) return;
    setState(() => _saving = true);
    try {
      await widget.data.requestDailyReward(_day().toString());
      setState(() => _claimed = true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('🎉 Günlük ödülünüz cüzdanınıza eklendi! 5 Coin kazandınız.')),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ödül alınamadı. Tekrar deneyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: ChatmiuTheme.panel,
      title: const Row(
        children: [
          Text('🎁 ', style: TextStyle(fontSize: 24)),
          Text('Günlük Giriş Ödülü', style: TextStyle(color: Colors.white, fontSize: 18)),
        ],
      ),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bugünkü giriş ödülünüz hazır! 🚀\n\nHer gün 3 Ücretsiz Bilet ve Bonus Coin kazanın!',
            style: TextStyle(color: ChatmiuTheme.muted, fontSize: 14),
          ),
          SizedBox(height: 16),
          Row(
            children: [
              Text('🎟️', style: TextStyle(fontSize: 22)),
              SizedBox(width: 8),
              Text('3 Ücretsiz Bilet', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          SizedBox(height: 8),
          Row(
            children: [
              ChatmiuCoinIcon(size: 24),
              SizedBox(width: 8),
              Text('+20 / +40 Bonus Coin', style: TextStyle(color: Color(0xFFFFDE9F), fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Daha Sonra', style: TextStyle(color: ChatmiuTheme.muted)),
        ),
        FilledButton(
          onPressed: _saving || _claimed ? null : _claim,
          child: Text(_claimed ? 'Alındı' : 'Ödülü Al'),
        ),
      ],
    );
  }
}
