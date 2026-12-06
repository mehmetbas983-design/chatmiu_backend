import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/giris_page.dart';

void main() {
  testWidgets('Yönetici girişi ayrı bir sayfada açılır', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    final link = find.widgetWithText(TextButton, 'Yönetici Girişi');
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();

    expect(find.text('Yönetici e-postası'), findsOneWidget);
    expect(find.text('Yönetici Paneli'), findsNothing);
    await tester.tap(find.text('Panele Giriş Yap'));
    await tester.pumpAndSettle();
    expect(find.text('E-posta adresinizi ve şifrenizi girin.'), findsOneWidget);
  });
}
