import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class ChatmiuEnvironment {
  static const mode = String.fromEnvironment('CHATMIU_ENV', defaultValue: _apiKey == '' ? 'local' : 'cloud');
  static const cloud = mode == 'cloud';
  static const projectId = String.fromEnvironment('CHATMIU_FIREBASE_PROJECT_ID', defaultValue: 'sohbet-app');
  static const _apiKey = String.fromEnvironment('CHATMIU_FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('CHATMIU_FIREBASE_APP_ID');
  static const _sender = String.fromEnvironment('CHATMIU_FIREBASE_MESSAGING_SENDER_ID');
  static const _authDomain = String.fromEnvironment('CHATMIU_FIREBASE_AUTH_DOMAIN');
  static const _match = String.fromEnvironment('CHATMIU_MATCH_URL', defaultValue: 'https://chatmiu-backend.onrender.com');
  static const _liveKit = String.fromEnvironment('CHATMIU_LIVEKIT_URL', defaultValue: 'wss://chatmiu-backend.onrender.com');

  static FirebaseOptions options() {
    if (mode == 'local') {
      return const FirebaseOptions(
        apiKey: 'demo-api-key', appId: '1:123456789:web:abcdef',
        messagingSenderId: '123456789', projectId: 'demo-sohbet-app',
      );
    }
    if (!cloud || !RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(projectId) ||
        projectId.startsWith('demo-') || [_apiKey, _appId, _sender].any((v) => v.isEmpty) ||
        kIsWeb && _authDomain.isEmpty) {
      throw StateError('Chatmiu Firebase bulut ayarları eksik veya geçersiz.');
    }
    return const FirebaseOptions(
      apiKey: _apiKey, appId: _appId, messagingSenderId: _sender,
      projectId: projectId, authDomain: _authDomain == '' ? null : _authDomain,
    );
  }

  static Uri? secureOrigin(String value, String scheme) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != scheme || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        const {'localhost', '127.0.0.1', '::1', '0.0.0.0', '10.0.2.2'}.contains(uri.host)) {
      return null;
    }
    return uri.replace(path: '');
  }

  static Uri? get cloudMatchOrigin => parseCloudMatchOrigin(_match) ?? Uri.parse('https://chatmiu-backend.onrender.com');

  static Uri? parseCloudMatchOrigin(String value) {
    final endpoint = Uri.tryParse(value);
    if (endpoint == null || endpoint.host == 'trycloudflare.com' ||
        endpoint.host.endsWith('.trycloudflare.com')) {
      return null;
    }
    if (endpoint.path == '/chatmiuMatch' &&
        endpoint.host.endsWith('.cloudfunctions.net')) {
      final origin = secureOrigin(endpoint.replace(path: '').toString(), 'https');
      return origin?.replace(path: endpoint.path);
    }
    return secureOrigin(value, 'https');
  }

  static String? videoServer(Object? value) {
    if (!cloud) return value == 'ws://127.0.0.1:7894' ? value as String : null;
    if (value is! String) return null;
    final expected = secureOrigin(_liveKit, 'wss');
    final actual = secureOrigin(value, 'wss');
    return actual != null && actual == expected ? actual.toString() : null;
  }
}
