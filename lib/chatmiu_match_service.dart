import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import 'chatmiu_environment.dart';
import 'local_emulator.dart';

class MatchService {
  static const Duration _defaultTimeout = Duration(seconds: 8);
  static const Duration _videoTokenTimeout = Duration(seconds: 12);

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

    final isRealFirebase = auth.app.options.projectId != 'demo-sohbet-app';
    final isCloud = ChatmiuEnvironment.cloud || isRealFirebase;

    if (isCloud && normalizedPath == '/test-purchase') {
      throw const MatchServiceError('Bu ortamda jeton satın alma kapalı.');
    }

    final Uri? origin = isCloud
        ? (ChatmiuEnvironment.cloudMatchOrigin ?? Uri.parse('https://chatmiu-backend.onrender.com'))
        : Uri.http('$localEmulatorHost:8781');

    if (origin == null) {
      throw const MatchServiceError(
        'Eşleşme sunucusu adresi bulunamadı.',
        code: 'missing-origin',
      );
    }

    final String? idToken;
    try {
      idToken = await user.getIdToken().timeout(_defaultTimeout);
    } on FirebaseAuthException {
      throw const MatchServiceError('Oturum doğrulanamadı. Tekrar giriş yapın.');
    } on TimeoutException {
      throw const MatchServiceError('Oturum doğrulaması zamanında yanıt vermedi.');
    }
    if (idToken == null || idToken.isEmpty || auth.currentUser?.uid != user.uid) {
      throw const MatchServiceError('Oturum değişti. Tekrar giriş yapın.');
    }

    final basePath = origin.path.endsWith('/')
        ? origin.path.substring(0, origin.path.length - 1)
        : origin.path;
    final targetUri = origin.replace(path: '$basePath$normalizedPath');

    final timeoutDuration = normalizedPath == '/video-token'
        ? _videoTokenTimeout
        : _defaultTimeout;

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $idToken',
    };

    final client = http.Client();
    try {
      final req = http.Request('POST', targetUri)
        ..followRedirects = false
        ..headers.addAll(headers)
        ..body = jsonEncode(payload);

      final response = await client.send(req)
          .then(http.Response.fromStream).timeout(timeoutDuration);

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
      (_, 'insufficient-coins') => 'Bu işlem için yeterli jetonunuz yok.',
      (_, 'gender-required') => 'Devam etmek için cinsiyet beyanı gerekir.',
      (_, 'chat-unavailable') => 'Bu kullanıcıyla yeni sohbet açılamıyor.',
      (_, 'invalid-country') => 'Geçerli bir ülke seçin.',
      (403, _) => 'Bu işlem için hesap erişim izni gerekli.',
      (>= 500, _) => 'Eşleşme servisi işlemi tamamlayamadı. Tekrar deneyin.',
      (_, _) when body == null => 'Sunucudan geçersiz yanıt alındı.',
      _ => 'İşlem tamamlanamadı. Tekrar deneyin.',
    };
    throw MatchServiceError(message, statusCode: status);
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
