String firebaseAccountErrorMessage(String code, {required String fallback}) {
  return switch (code.toLowerCase().replaceAll('_', '-')) {
    'invalid-credential' ||
    'invalid-login-credentials' ||
    'wrong-password' ||
    'user-not-found' => 'E-posta adresi veya şifre yanlış.',
    'invalid-email' => 'Geçerli bir e-posta adresi girin.',
    'weak-password' => 'Şifreniz çok zayıf. En az 6 karakterli bir şifre seçin.',
    'email-already-in-use' =>
      'Bu e-posta adresiyle zaten bir hesap var. Giriş yapmayı deneyin.',
    'network-request-failed' || 'unavailable' || 'deadline-exceeded' =>
      'Bağlantı kurulamadı. Bağlantınızı kontrol edip tekrar deneyin.',
    'too-many-requests' => 'Çok fazla deneme yapıldı. Biraz bekleyip tekrar deneyin.',
    'user-disabled' => 'Bu hesap devre dışı bırakılmış.',
    'user-token-expired' || 'requires-recent-login' =>
      'Bu işlem için yeniden giriş yapın.',
    _ => fallback,
  };
}
