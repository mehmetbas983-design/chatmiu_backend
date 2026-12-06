import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/live_demo_chat_store.dart';
import 'package:sohbet_app/live_demo_message_history.dart';

LiveDemoHistory history({bool cached = false, Timestamp? readAt}) => (
  cached: cached,
  messages: [
    (
      id: 'test-message',
      senderUid: 'sender',
      recipientUid: 'recipient',
      text: 'Örnek mesaj',
      createdAt: Timestamp.fromMillisecondsSinceEpoch(1000),
      readAt: readAt,
      hasReadReceipt: readAt != null,
      replyTo: null,
    ),
  ],
);

void main() {
  testWidgets('Yanıt alıntısı ve mesaj işlemleri görünür', (tester) async {
    final updates = StreamController<LiveDemoHistory>();
    addTearDown(updates.close);
    final initial = history();
    final original = initial.messages.single;
    final actions = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: LiveDemoMessageHistory(
        history: updates.stream,
        uid: 'sender',
        readReceipts: false,
        markRead: (_) async {},
        watchReply: (_) => Stream<String?>.value(null),
        onMessageActions: (message) => actions.add(message.id),
      ),
    )));

    const replyId = 'reply';
    updates.add((cached: false, messages: [
      (
        id: replyId,
        senderUid: original.recipientUid,
        recipientUid: original.senderUid,
        text: 'Örnek yanıt',
        createdAt: Timestamp.fromMillisecondsSinceEpoch(2000),
        readAt: null,
        hasReadReceipt: false,
        replyTo: original.id,
      ),
      original,
    ]));
    await tester.pump();
    final reply = find.byKey(const ValueKey(replyId));
    expect(find.descendant(of: reply, matching: find.text(original.text)), findsOneWidget);
    await tester.tap(find.descendant(of: reply, matching: find.byTooltip('Mesaj işlemleri')));
    expect(actions, [replyId]);
  });

  testWidgets('Alıcının okundu kaydı gönderen ekranını yenilemeden günceller', (
    tester,
  ) async {
    final stream = StreamController<LiveDemoHistory>.broadcast();
    final consent = ValueNotifier(false);
    var receipts = 0;
    addTearDown(stream.close);
    addTearDown(consent.dispose);

    const senderKey = ValueKey('sender-history');
    final senderStatus = find.descendant(
      of: find.byKey(senderKey),
      matching: find.textContaining(' • Okunmadı'),
    );
    final senderRead = find.descendant(
      of: find.byKey(senderKey),
      matching: find.textContaining(' • Okundu'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: LiveDemoMessageHistory(
                  key: senderKey,
                  uid: 'sender',
                  history: stream.stream,
                  readReceipts: true,
                  markRead: (_) async => fail('Gönderen okundu kaydı yazamaz.'),
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: consent,
                  builder: (context, allowed, _) => LiveDemoMessageHistory(
                    uid: 'recipient',
                    history: stream.stream,
                    readReceipts: allowed,
                    markRead: (id) async {
                      expect(id, 'test-message');
                      receipts++;
                      stream.add(history(
                        readAt: Timestamp.fromMillisecondsSinceEpoch(2000),
                      ));
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    stream.add(history());
    await tester.pumpAndSettle();
    expect(senderStatus, findsOneWidget);
    expect(senderRead, findsNothing);
    expect(receipts, 0);

    stream.add(history(cached: true));
    await tester.pumpAndSettle();
    consent.value = true;
    await tester.pumpAndSettle();
    expect(receipts, 0);

    stream.add(history());
    await tester.pumpAndSettle();
    expect(receipts, 1);
    expect(senderStatus, findsNothing);
    expect(senderRead, findsOneWidget);
  });
}
