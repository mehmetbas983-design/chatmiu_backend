import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/chat_page.dart';
import 'package:sohbet_app/demo_block_list.dart';
import 'package:sohbet_app/demo_contact_profile_page.dart';
import 'package:sohbet_app/demo_report_store.dart';

class _TestBlockList implements DemoBlockList {
  @override
  Stream<Set<DemoContact>> watch() => Stream.value({});

  @override
  Future<void> setBlocked(DemoContact contact, {required bool blocked}) async {}
}

class _TestReportStore implements DemoReportStore {
  final reports = <DemoContact, (DemoReportReason, String)>{};

  @override
  Future<bool> submit(
    DemoContact contact,
    DemoReportReason reason, {
    required String description,
  }) async {
    if (reports.containsKey(contact)) return false;
    reports[contact] = (reason, description);
    return true;
  }
}

Future<void> chooseReason(WidgetTester tester, DemoReportReason reason) async {
  await tester.tap(find.byType(DropdownButtonFormField<DemoReportReason>));
  await tester.pumpAndSettle();
  for (final item in DemoReportReason.values) {
    expect(find.text(item.label), findsWidgets);
  }
  await tester.tap(find.text(reason.label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Sohbetten rapor kaydedilir ve profilden tekrar gönderilemez', (
    tester,
  ) async {
    final store = _TestReportStore();
    await tester.pumpWidget(
      MaterialApp(
        home: MessagePage(
          contact: DemoContact.deniz,
          blockList: _TestBlockList(),
          reportStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Diğer Seçenekler'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Raporla'));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(FilledButton, 'Gönder');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await chooseReason(tester, DemoReportReason.harassment);
    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '  Örnek açıklama  ',
    );
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Şikâyetiniz kaydedildi.'), findsOneWidget);
    expect(store.reports[DemoContact.deniz],
        (DemoReportReason.harassment, 'Örnek açıklama'));

    await tester.tap(find.byTooltip('Diğer Seçenekler'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profili Görüntüle'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Raporla'));
    await tester.pumpAndSettle();
    await chooseReason(tester, DemoReportReason.spam);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Bu kullanıcıyı daha önce raporladınız.'), findsOneWidget);
    expect(store.reports[DemoContact.deniz],
        (DemoReportReason.harassment, 'Örnek açıklama'));
  });

  testWidgets('Profil raporunda açıklama isteğe bağlıdır', (tester) async {
    final store = _TestReportStore();
    await tester.pumpWidget(
      MaterialApp(
        home: DemoContactProfilePage(
          contact: DemoContact.ece,
          blockList: _TestBlockList(),
          reportStore: store,
        ),
      ),
    );

    await tester.tap(find.widgetWithText(OutlinedButton, 'Raporla'));
    await tester.pumpAndSettle();
    await chooseReason(tester, DemoReportReason.fakeProfile);
    await tester.tap(find.widgetWithText(FilledButton, 'Gönder'));
    await tester.pumpAndSettle();
    expect(find.text('Şikâyetiniz kaydedildi.'), findsOneWidget);
    expect(store.reports[DemoContact.ece], (DemoReportReason.fakeProfile, ''));
  });
}
