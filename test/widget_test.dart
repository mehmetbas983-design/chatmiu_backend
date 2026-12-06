import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/giris_page.dart';

void main() {
  testWidgets('Giriş ekranından kayıt formuna geçilir', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    expect(find.text('Chatmiu'), findsOneWidget);
    expect(find.text('Giriş Yap'), findsOneWidget);
    expect(find.text('Şifremi Unuttum'), findsOneWidget);

    final register = find.widgetWithText(OutlinedButton, 'Hesap Oluştur');
    await tester.ensureVisible(register);
    await tester.tap(register);
    await tester.pump();

    expect(find.text('Kullanıcı adı'), findsOneWidget);
    expect(find.text('Kayıt Ol'), findsOneWidget);
    expect(find.text('Şifremi Unuttum'), findsNothing);
  });

  testWidgets('Kayıt formunda tüm alanlar doldurulmalıdır', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));
    final open = find.widgetWithText(OutlinedButton, 'Hesap Oluştur');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final submit = find.text('Kayıt Ol');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Lütfen tüm alanları doldurun.'), findsOneWidget);
  });

  testWidgets('Şifre sıfırlamak için e-posta adresi gerekir', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    final reset = find.text('Şifremi Unuttum');
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pump();

    expect(
      find.text('Şifrenizi sıfırlamak için e-posta adresinizi girin.'),
      findsOneWidget,
    );
  });
}
