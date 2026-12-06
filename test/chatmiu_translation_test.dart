import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sohbet_app/chatmiu_translation.dart';

void main() {
  const channel = MethodChannel('chatmiu/translation');
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  testWidgets('Cihaz çevirisi orijinal metni korur ve iki görünüm arasında geçer', (tester) async {
    SharedPreferences.setMockInitialValues({'message-translation.translation-test': 'tr'});
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'translate');
      expect(call.arguments, {'text': 'Good morning', 'target': 'tr'});
      return 'Günaydın';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: TranslatableMessage(uid: 'translation-test', text: 'Good morning'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Günaydın'), findsOneWidget);
    await tester.tap(find.text('Orijinali Gör'));
    await tester.pumpAndSettle();
    expect(find.text('Good morning'), findsOneWidget);
    expect(find.text('Günaydın'), findsNothing);
  });

  testWidgets('Yerel çeviri hatasında orijinal mesaj kalır', (tester) async {
    SharedPreferences.setMockInitialValues({'message-translation.translation-failure': 'tr'});
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'unavailable');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: TranslatableMessage(uid: 'translation-failure', text: 'Good evening'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Good evening'), findsOneWidget);
    expect(find.text('Orijinali Gör'), findsNothing);
  });
}
