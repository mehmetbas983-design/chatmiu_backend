import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ChatmiuNotifications {
  ChatmiuNotifications._internal();
  static final ChatmiuNotifications instance = ChatmiuNotifications._internal();

  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
  final StreamController<String?> _notificationClickController = StreamController<String?>.broadcast();
  bool _initialized = false;

  /// Stream to listen when user taps a notification (emits the notification's payload)
  Stream<String?> get onNotificationClick => _notificationClickController.stream;

  Future<void> initialize() async {
    if (_initialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/chatmiu_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (details) {
        debugPrint('Bildirime tıklandı: ${details.payload}');
        if (details.payload != null) {
          _notificationClickController.add(details.payload);
        }
      },
    );

    // Request Android 13+ permission
    try {
      final androidPlugin = _localNotifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('Bildirim izni istenirken hata: $e');
    }

    _initialized = true;
    _scheduleDailyEngagement();
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_initialized) await initialize();

    const androidDetails = AndroidNotificationDetails(
      'chatmiu_main_channel',
      'Chatmiu Bildirimleri',
      channelDescription: 'Sohbet, eşleşme ve etkinlik bildirimleri',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
    );

    const notificationDetails = NotificationDetails(android: androidDetails);

    try {
      await _localNotifications.show(id, title, body, notificationDetails, payload: payload);
    } catch (e) {
      debugPrint('Bildirim gösterilemedi: $e');
    }
  }

  /// Special smart notification for profile visitors Nudge
  Future<void> showProfileVisitorNotification({int count = 3}) async {
    await showNotification(
      id: 1001,
      title: '👀 Profilini $count kişi inceledi!',
      body: 'Gizli hayranların profilini ziyaret etti. Hemen kimlerin baktığını gör! 🔥',
      payload: 'visitors',
    );
  }

  /// Triggers a test or immediate engagement nudge for profile visitors after 5 seconds
  void triggerImmediateProfileVisitorNudge() {
    Timer(const Duration(seconds: 5), () {
      showProfileVisitorNotification(count: 3);
    });
  }

  void _scheduleDailyEngagement() async {
    try {
      // Bypassed 4-hour cooldown for immediate testing and guaranteed notification delivery
      final messages = [
        (
          title: '👀 Profilini 3 kişi inceledi!',
          body: 'Gizli hayranların profilini ziyaret etti. Hemen kimlerin baktığını gör! 🔥',
          payload: 'visitors',
        ),
        (
          title: '🔥 Profilin bugün çok popüler!',
          body: '3 yeni ziyaretçi profilini inceledi. Detayları görmek için tıkla! ✨',
          payload: 'visitors',
        ),
        (
          title: '💜 Yeni bir eşleşme seni bekliyor!',
          body: 'Seni merak eden biri var. Hemen eşleşmelere göz at! ✨',
          payload: 'match',
        ),
        (
          title: '🚀 Canlı yayınlar başladı!',
          body: 'Popüler yayıncılar canlıda, sohbete katılmak için tıkla! 🌟',
          payload: 'live',
        ),
        (
          title: '✨ Günlük bonus coin\'ini aldın mı?',
          body: 'Ücretsiz coin ödüllerini kaçırma, hemen uygulamaya gir! 💰',
          payload: 'coin',
        ),
        (
          title: '💬 Sana yazan biri var!',
          body: 'Mesaj kutunda okunmamış yeni mesajların var. Hemen oku! 💌',
          payload: 'chat',
        ),
      ];

      messages.shuffle();
      final selected = messages.first;

      // Delay 6 seconds after app startup before showing engagement notification
      Timer(const Duration(seconds: 6), () {
        showNotification(
          id: 999,
          title: selected.title,
          body: selected.body,
          payload: selected.payload,
        );
      });
    } catch (e) {
      debugPrint('Günlük etkileşim bildirimi hatası: $e');
    }
  }
}
