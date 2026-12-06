import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'chatmiu_environment.dart';

class ChatmiuMessagePush {
  static const _installationKey = 'chatmiu_push_installation';
  static const _accountKey = 'chatmiu_push_account';
  static Future<void> _pending = Future.value();

  static void start() {
    if (!ChatmiuEnvironment.cloud ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    FirebaseAuth.instance.authStateChanges().listen((_) => _schedule());
    FirebaseMessaging.instance.onTokenRefresh.listen(
      (_) => _schedule(),
      onError: (Object _) => debugPrint('Chatmiu push: token refresh failed'),
    );
    AppLifecycleListener(onResume: _schedule);
  }

  static void _schedule() {
    _pending = _pending.then((_) => _sync()).catchError((Object _) {
      debugPrint('Chatmiu push: device registration failed');
    });
  }

  static Future<void> _sync() async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    final messaging = FirebaseMessaging.instance;
    final prefs = await SharedPreferences.getInstance();
    final registeredAccount = prefs.getString(_accountKey);
    if (registeredAccount != null && registeredAccount != user?.uid) {
      await messaging.deleteToken();
      await prefs.remove(_accountKey);
    }
    if (user == null || auth.currentUser?.uid != user.uid) return;

    const channel = AndroidNotificationChannel(
      'chatmiu_messages',
      'Mesajlar',
      description: 'Yeni sohbet mesajları',
      importance: Importance.high,
    );
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    final token = await messaging.getToken();
    final idToken = await user.getIdToken();
    if (token == null || idToken == null || auth.currentUser?.uid != user.uid) {
      return;
    }

    var installation = prefs.getString(_installationKey);
    if (installation == null) {
      final random = Random.secure();
      installation = base64UrlEncode(
        List<int>.generate(24, (_) => random.nextInt(256)),
      );
      await prefs.setString(_installationKey, installation);
    }
    await prefs.setString(_accountKey, user.uid);
    final project = ChatmiuEnvironment.projectId;
    final response = await http.post(
      Uri.https('europe-west3-$project.cloudfunctions.net', '/chatmiuPushDevice'),
      headers: {
        'Authorization': 'Bearer $idToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'installation': installation, 'token': token}),
    ).timeout(const Duration(seconds: 10));
    if (response.statusCode != 204) {
      throw StateError('Push registration returned ${response.statusCode}');
    }
  }
}
