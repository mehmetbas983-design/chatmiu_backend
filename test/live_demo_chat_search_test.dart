import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/live_demo_chat_search.dart';

void main() {
  testWidgets('Geçmiş araması gönderilen Türkçe sorguyla çalışır', (tester) async {
    final queries = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: LiveDemoChatSearch(search: (term, current) async {
        queries.add(term);
        expect(current(), isTrue);
        return [
          (
            id: 'test',
            senderUid: 'peer',
            recipientUid: 'self',
            text: 'İstanbul buluşması',
            createdAt: null,
            readAt: null,
            hasReadReceipt: false,
            replyTo: null,
          ),
        ];
      }),
    ));

    await tester.enterText(find.byType(TextField), '  İSTANBUL  ');
    expect(queries, isEmpty);
    await tester.tap(find.byTooltip('Ara'));
    await tester.pumpAndSettle();
    expect(queries, ['istanbul']);
    expect(find.text('İstanbul buluşması'), findsOneWidget);
  });
}
