import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
// Reuse the Firebase SDK's in-process test host without adding a dependency.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/main.dart';

const _captureMatch = bool.fromEnvironment('CHATMIU_CAPTURE_MATCH');
const _screen = ValueKey<String>('chatmiu-screen-capture');

Future<void> openMainPage(WidgetTester tester, {bool capture = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = capture ? const Size(430, 860) : const Size(900, 1200);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  if (capture) {
    await tester.runAsync(() async {
      final fontDir = Directory(r'C:\Windows\Fonts');
      final data = await File('${fontDir.path}/segoeui.ttf').readAsBytes();
      await (FontLoader('ChatmiuPreview')..addFont(Future.value(data.buffer.asByteData()))).load();
      final icons = await File(
        r'C:\src\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
      ).readAsBytes();
      await (FontLoader('MaterialIcons')..addFont(Future.value(icons.buffer.asByteData()))).load();
    });
  }
  await tester.pumpWidget(capture
      ? RepaintBoundary(
          key: _screen,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: Brightness.dark,
              useMaterial3: true,
              scaffoldBackgroundColor: const Color(0xFF110D23),
              colorSchemeSeed: const Color(0xFFB78AFF),
              fontFamily: 'ChatmiuPreview',
            ),
            home: const MainPage(),
          ),
        )
      : const MaterialApp(home: MainPage()));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> goBack(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  testWidgets('Uygulama oturum yokken giriş ekranını açar', (tester) async {
    await tester.pumpWidget(const SohbetApp());
    await tester.pumpAndSettle();

    expect(find.text('Giriş Yap'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sohbet araması ve mesaj ekranı çalışır', (tester) async {
    await openMainPage(tester);

    final search = find.byType(TextField);
    await tester.enterText(search, 'den');
    await tester.pump();
    expect(find.text('Ece'), findsNothing);
    await tapAndSettle(tester, find.text('Deniz'));

    await tester.enterText(find.byType(TextField), 'Widget test mesajı');
    await tapAndSettle(tester, find.byIcon(Icons.send_rounded));
    expect(find.text('Widget test mesajı'), findsOneWidget);

    await goBack(tester);
    expect(find.text('Sohbetler'), findsOneWidget);
  });

  testWidgets('Eşleşme tarifesi, coin paketi ve Keşfet menüsünü açar', (
    tester,
  ) async {
    await openMainPage(tester, capture: _captureMatch);
    await tester.tap(find.text('Eşleşme').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Eşleşmeyi Başlat'), findsOneWidget);
    final button = tester.widget<Material>(find.byKey(const ValueKey('round-match-button')));
    expect(button.shape, isA<CircleBorder>());
    expect(find.text('Eşleşme: 5 coin'), findsOneWidget);
    expect(find.text('Görüşme: 20 coin/dakika'), findsOneWidget);
    if (_captureMatch) {
      await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final output = File('build/chatmiu-eslesme.png');
          await output.parent.create(recursive: true);
          await output.writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    await tester.tap(find.text('Türkiye'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Ülke ara'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'almanya');
    await tester.pump();
    await tester.tap(find.text('Almanya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Eşleşme: 15 coin'), findsOneWidget);

    await tester.tap(find.text('Coin bakiyesi'));
    await tester.pumpAndSettle();
    expect(find.text('Coin Satın Al'), findsOneWidget);
    expect(find.text('₺29,99'), findsOneWidget);
    await tapAndSettle(tester, find.text('100 coin'));
    expect(find.text('Test ödemesini onayla'), findsOneWidget);
    await tapAndSettle(tester, find.text('Vazgeç'));
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.byTooltip('Coin Satın Al'));
    await tester.pumpAndSettle();
    expect(find.text('1500 coin'), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tapAndSettle(tester, find.text('Keşfet').last);
    await tapAndSettle(tester, find.byTooltip('Keşfet menüsü'));
    expect(find.text('Canlı Yayın Aç'), findsOneWidget);
    expect(find.text('Coinlerim'), findsOneWidget);
    expect(find.text('Ödüllerim'), findsOneWidget);
    expect(find.text('Kazançlarım'), findsOneWidget);
    expect(find.text('Yayın Geçmişim'), findsOneWidget);
  });

  testWidgets('Hesabım profil, gizlilik ve bildirim ekranlarını açar', (
    tester,
  ) async {
    await openMainPage(tester);
    await tapAndSettle(tester, find.text('Hesabım').last);

    await tapAndSettle(tester, find.text('Profili Düzenle'));
    expect(find.byType(TextField), findsNWidgets(2));
    await goBack(tester);

    for (final entry in {
      'Gizlilik ve Güvenlik': 'Gizli Profil',
      'Bildirimler': 'Mesaj Bildirimleri',
      'Engellenen Kullanıcılar': 'Engellenen Kullanıcılar',
    }.entries) {
      final tile = find.widgetWithText(ListTile, entry.key);
      await tester.scrollUntilVisible(tile, 180);
      await tapAndSettle(tester, tile);
      expect(find.text(entry.value), findsOneWidget);
      await goBack(tester);
    }
  });

  testWidgets('Ayarlar tüm alt ekranları ve yardım sayfalarını açar', (
    tester,
  ) async {
    await openMainPage(tester);
    await tapAndSettle(tester, find.text('Hesabım').last);
    await tapAndSettle(tester, find.widgetWithText(ListTile, 'Ayarlar'));

    for (final entry in {
      'Bildirimler': 'Duyurular',
      'Gizlilik': 'Okundu Bilgisi',
      'Engellenen Kullanıcılar': 'Engellenen Kullanıcılar',
    }.entries) {
      await tapAndSettle(tester, find.widgetWithText(ListTile, entry.key));
      expect(find.text(entry.value), findsOneWidget);
      if (find.byType(SwitchListTile).evaluate().isNotEmpty) {
        await tapAndSettle(
          tester,
          find.widgetWithText(SwitchListTile, entry.value),
        );
      }
      await goBack(tester);
    }

    await tapAndSettle(tester, find.widgetWithText(ListTile, 'Yardım ve Destek'));
    for (final label in [
      'Sıkça Sorulan Sorular',
      'Canlı Destek',
      'Sorun Bildir',
      'Güvenlik Merkezi',
    ]) {
      await tapAndSettle(tester, find.widgetWithText(ListTile, label));
      expect(find.widgetWithText(AppBar, label), findsOneWidget);
      await goBack(tester);
    }
  });
}
