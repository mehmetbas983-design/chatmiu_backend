import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import 'chatmiu_environment.dart';
import 'local_emulator.dart';

class MatchService {
  static const Duration _defaultTimeout = Duration(seconds: 45);
  static const Duration _videoTokenTimeout = Duration(seconds: 45);

  static Future<Map<String, dynamic>> request(
      String path,
      Map<String, dynamic> payload,
      ) async {
    final normalizedPath = path.startsWith('/') ? path : '/$path';

    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;

    if (user == null) {
      throw const MatchServiceError(
        'Devam etmek için hesabınızla giriş yapın.',
        code: 'auth-required',
      );
    }

    // test-purchase allowed in cloud for testing before release

    final Uri? origin = !ChatmiuEnvironment.cloud
        ? Uri.http('$localEmulatorHost:8781')
        : (ChatmiuEnvironment.cloudMatchOrigin ?? Uri.parse('https://chatmiu-backend.onrender.com'));

    if (origin == null) {
      throw const MatchServiceError(
        'Eşleşme sunucusu adresi bulunamadı.',
        code: 'missing-origin',
      );
    }

    final basePath = origin.path.endsWith('/')
        ? origin.path.substring(0, origin.path.length - 1)
        : origin.path;
    final targetUri = origin.replace(path: '$basePath$normalizedPath');

    final timeoutDuration = normalizedPath == '/video-token'
        ? _videoTokenTimeout
        : _defaultTimeout;

    final client = http.Client();
    Future<http.Response> send(String idToken) {
      final request = http.Request('POST', targetUri)
        ..followRedirects = false
        ..headers.addAll({
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': 'Bearer $idToken',
        })
        ..body = jsonEncode(payload);
      return client.send(request)
          .then(http.Response.fromStream).timeout(timeoutDuration);
    }

    try {
      var response = await send(await _idToken(user));
      if (response.statusCode == 401 && auth.currentUser?.uid == user.uid) {
        response = await send(await _idToken(user, forceRefresh: true));
      }

      return decodeResponse(
        response.statusCode,
        response.body,
        path: normalizedPath,
      );
    } on http.ClientException {
      throw const MatchServiceError(
        'Eşleşme servisine ulaşılamadı. Bağlantınızı kontrol edin.',
        code: 'network-error',
      );
    } on TimeoutException {
      throw const MatchServiceError(
        'Eşleşme servisi zamanında yanıt vermedi. Tekrar deneyin.',
        code: 'timeout',
      );
    } finally {
      client.close();
    }
  }

  static Future<String> _idToken(User user, {bool forceRefresh = false}) async {
    String? token;
    try {
      token = await user.getIdToken(forceRefresh).timeout(_defaultTimeout);
    } on FirebaseAuthException catch (error) {
      final message = error.message?.toLowerCase() ?? '';
      if (error.code == 'network-request-failed' ||
          message.contains('connection reset')) {
        throw const MatchServiceError(
          'Oturum doğrulanırken bağlantı kesildi. Tekrar deneyin.',
          code: 'network-error',
        );
      }
    }
    if (token != null && token.isNotEmpty) return token;
    throw const MatchServiceError(
      'Oturum doğrulanamadı. Lütfen tekrar giriş yapın.',
      code: 'auth-required',
    );
  }

  static Map<String, dynamic> decodeResponse(
      int status,
      String payload, {
        String? path,
      }) {
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) body = decoded;
    } on FormatException {
      // Gateway responses may be HTML or empty.
    }

    final error = body?['error'];
    final pendingDeletion = path == '/account-deletion-request' &&
        status == 202 && body?['status'] == 'pending';
    if (body != null && error == null && (status == 200 || pendingDeletion)) {
      return body;
    }

    final message = switch ((status, error)) {
      (401, _) => 'Oturum doğrulanamadı. Tekrar giriş yapın.',
      (403 || 503, 'match-service-disabled') => 'Eşleşme hizmeti henüz etkin değil.',
      (403, 'match-access-required') =>
        'Bu hesaba eşleşme erişimi verilmemiş. Yardım ve Destek bölümüne başvurun.',
      (403, 'adult-declaration-required') => 'Devam etmek için yaş beyanınızı tamamlayın.',
      (403, 'phone-verification-required') => 'Devam etmek için telefon numaranızı SMS ile doğrulayın.',
      (403, 'email-verification-required') => 'Önce e-posta adresinizi doğrulayın.',
      (403, 'recent-authentication-required') => 'Güvenlik için yeniden giriş yapıp talebi tekrar gönderin.',
      (_, 'video-not-authorized') => 'Görüntülü görüşme için etkin oda, yaş uygunluğu ve hesap izni gerekir.',
      (_, 'insufficient-coins') when path == '/match' =>
        'Eşleşme başlatmak için jeton yükleyin.',
      (_, 'insufficient-coins') => 'Bu işlem için yeterli jetonunuz yok.',
      (_, 'gender-required') => 'Devam etmek için cinsiyet beyanı gerekir.',
      (_, 'chat-unavailable') => 'Bu kullanıcıyla yeni sohbet açılamıyor.',
      (_, 'invalid-country') => 'Geçerli bir ülke seçin.',
      (403, _) => 'Bu işlem için hesap erişim izni gerekli (HTTP 403).',
      (>= 500, _) => 'Eşleşme servisi işlemi tamamlayamadı. (HTTP $status${error != null ? ': $error' : ''})',
      (_, _) when body == null => 'Sunucudan geçersiz yanıt alındı (HTTP $status).',
      _ => 'İşlem tamamlanamadı (HTTP $status${error != null ? ': $error' : ''}).',
    };
    throw MatchServiceError(
      message,
      code: error is String ? error : null,
      statusCode: status,
    );
  }
}

class MatchServiceError implements Exception {
  const MatchServiceError(
      this.message, {
        this.code,
        this.statusCode,
      });

  final String message;
  final String? code;
  final int? statusCode;

  @override
  String toString() {
    final codePart = code != null ? ' [$code]' : '';
    final statusPart = statusCode != null ? ' (HTTP $statusCode)' : '';
    return 'MatchServiceError$codePart$statusPart: $message';
  }
}
