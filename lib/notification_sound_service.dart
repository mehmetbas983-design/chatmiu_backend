import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class NotificationSoundService {
  static const _androidSound = MethodChannel('chatmiu/notification_sound');
  NotificationSoundService._internal();
  static final NotificationSoundService instance = NotificationSoundService._internal();

  AudioPlayer? _player;

  AudioPlayer get _audioPlayer {
    _player ??= AudioPlayer();
    return _player!;
  }

  Future<void> playMessageSound({required bool isChatmiu}) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await _androidSound.invokeMethod<void>('play');
        return;
      }
      if (isChatmiu) {
        // Chatmiu special custom notification sound
        await SystemSound.play(SystemSoundType.alert);
        await Future.delayed(const Duration(milliseconds: 120));
        await SystemSound.play(SystemSoundType.click);
      } else {
        // Standard in-app message notification sound
        await SystemSound.play(SystemSoundType.click);
      }
    } catch (e) {
      debugPrint('Notification sound error: $e');
    }
  }

  void dispose() {
    _player?.dispose();
    _player = null;
  }
}
