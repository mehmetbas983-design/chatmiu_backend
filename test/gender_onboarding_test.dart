import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/gender_onboarding.dart';

Widget app({
  Object? savedGender,
  required Future<void> Function(DeclaredGender) save,
}) => MaterialApp(home: GenderOnboarding(
  savedGender: savedGender,
  save: save,
  onExit: () async {},
  child: const Scaffold(body: Text('Ana ekran')),
));

void main() {
  for (final (gender, title) in [
    (DeclaredGender.male, 'Erkek'),
    (DeclaredGender.female, 'Kadın'),
  ]) {
    testWidgets('$title seçimi yalnız onaydan sonra kaydedilir ve tekrar sorulmaz', (tester) async {
      String? persisted;
      final write = Completer<void>();
      Future<void> save(DeclaredGender selected) async {
        await write.future;
        persisted = selected.name;
      }

      await tester.pumpWidget(app(save: save));
      expect(find.text('Cinsiyetini Seç'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      expect(find.text('Ana ekran'), findsNothing);

      await tester.tap(find.text(title));
      await tester.pump();
      expect(persisted, isNull);
      await tester.tap(find.text('Devam Et'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Ana ekran'), findsNothing);

      write.complete();
      await tester.pumpAndSettle();
      expect(persisted, gender.name);
      expect(find.text('Ana ekran'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app(savedGender: persisted, save: save));
      expect(find.text('Cinsiyetini Seç'), findsNothing);
      expect(find.text('Ana ekran'), findsOneWidget);
    });
  }

  testWidgets('Başarısız kayıtta ekran açık kalır ve aynı seçim yeniden denenir', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(app(save: (_) async {
      if (++attempts == 1) throw StateError('offline');
    }));
    await tester.tap(find.text('Erkek'));
    await tester.pump();
    await tester.tap(find.text('Devam Et'));
    await tester.pumpAndSettle();
    expect(find.textContaining('kaydedilemedi'), findsOneWidget);
    expect(find.text('Ana ekran'), findsNothing);
    await tester.tap(find.text('Devam Et'));
    await tester.pumpAndSettle();
    expect(find.text('Ana ekran'), findsOneWidget);
  });

  testWidgets('Android geri işlemi seçim adımını kapatamaz', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => GenderOnboarding(
            savedGender: null,
            save: (_) async {},
            onExit: () async {},
            child: const Scaffold(body: Text('Ana ekran')),
          ),
        )),
        child: const Text('Kayıt tamamlandı'),
      ),
    ))));
    await tester.tap(find.text('Kayıt tamamlandı'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Cinsiyetini Seç'), findsOneWidget);
    expect(find.text('Ana ekran'), findsNothing);
  });
}
