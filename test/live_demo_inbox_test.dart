import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sohbet_app/live_demo_chat_dates.dart';
import 'package:sohbet_app/live_demo_chat_store.dart';
import 'package:sohbet_app/live_demo_inbox.dart';
import 'package:sohbet_app/live_demo_message_history.dart';

class _InboxData implements LiveDemoInboxData {
  final access = StreamController<bool>(sync: true);
  final settings = StreamController<bool>(sync: true);
  final threads = StreamController<List<InboxThread>>(sync: true);
  final reads = StreamController<Map<String, Timestamp>>(sync: true);
  final previews = <String, StreamController<InboxPreview?>>{};
  final counts = <String, int>{};

  @override
  String get uid => 'self';

  @override
  Stream<bool> watchInboxAccess() => access.stream;

  @override
  Stream<bool> watchMessageNotifications() => settings.stream;

  @override
  Stream<List<InboxThread>> watchInboxThreads() => threads.stream;

  @override
  Stream<Map<String, Timestamp>> watchInboxReads() => reads.stream;

  @override
  Stream<InboxPreview?> watchInboxPreview(String chatId) =>
      previews.putIfAbsent(chatId, () => StreamController(sync: true)).stream;

  @override
  Future<int> countInboxUnread(String chatId, Timestamp? through) async =>
      counts[chatId] ?? 0;

  Future<void> dispose() async {
    await Future.wait([
      access.close(),
      settings.close(),
      threads.close(),
      reads.close(),
      for (final preview in previews.values) preview.close(),
    ]);
  }
}

InboxPreview preview(String id, String sender, DateTime at) => (
  id: id,
  senderUid: sender,
  text: 'Mesaj $id',
  time: Timestamp.fromDate(at),
);

void main() {
  testWidgets('Önizleme, sıralama, sayaç ve yeni mesaj bildirimi güncellenir', (
    tester,
  ) async {
    final data = _InboxData();
    final notifications = <String>[];
    final sounds = <String>[];
    final now = DateTime.utc(2026, 1, 1, 12);
    final inbox = LiveDemoInbox(
      data,
      now: () => now,
      onIncoming: (message) => notifications.add(message.id),
      onIncomingSound: (message) => sounds.add(message.id),
    );
    addTearDown(() async {
      inbox.dispose();
      await data.dispose();
    });

    data.settings.add(true);
    data.access.add(true);
    data.threads.add([(id: 'a', peer: 'deniz', deletedAt: null), (id: 'b', peer: 'ece', deletedAt: null)]);
    data.reads.add({});
    data.counts.addAll({'a': 2, 'b': 1});
    data.previews['a']!.add(preview('old-a', 'deniz', now.subtract(const Duration(days: 1))));
    data.previews['b']!.add(preview('old-b', 'ece', now.subtract(const Duration(hours: 1))));
    await tester.pump();
    expect(inbox.totalUnread, 3);
    expect(inbox.comparePeers('ece', 'deniz'), lessThan(0));
    expect(notifications, isEmpty);
    expect(sounds, isEmpty);

    data.counts['a'] = 3;
    data.previews['a']!.add(preview('new-a', 'deniz', now.add(const Duration(seconds: 1))));
    await tester.pump();
    expect(inbox.previewFor('deniz')?.text, 'Mesaj new-a');
    expect(inbox.comparePeers('deniz', 'ece'), lessThan(0));
    expect(inbox.totalUnread, 4);
    expect(notifications, ['new-a']);

    inbox.activePeer = 'deniz';
    data.previews['a']!.add(preview('new-a2', 'deniz', now.add(const Duration(seconds: 2))));
    await tester.pump();
    expect(notifications, ['new-a']);
    expect(sounds, ['new-a']);

    data.counts['a'] = 0;
    data.reads.add({'a': inbox.previewFor('deniz')!.time});
    await tester.pump();
    expect(inbox.unreadFor('deniz'), 0);
    expect(inbox.totalUnread, 1);

    data.previews['b']!.add(preview('new-b', 'ece', now.add(const Duration(seconds: 3))));
    await tester.pump();
    expect(notifications, ['new-a', 'new-b']);
    expect(sounds, ['new-a', 'new-b']);

    data.settings.add(false);
    data.previews['b']!.add(preview('muted', 'ece', now.add(const Duration(seconds: 4))));
    await tester.pump();
    expect(notifications, ['new-a', 'new-b']);
    expect(sounds, ['new-a', 'new-b']);

    data.access.add(false);
    expect(inbox.totalUnread, 0);
    expect(inbox.previewFor('deniz'), isNull);
  });

  test('Sohbet tarihi yerel günle, saat 24 saat biçimiyle gösterilir', () {
    final now = DateTime(2026, 3, 1, 21, 5);
    expect(chatMessageTime(now), '21:05');
    expect(chatDayLabel(now, now), 'Bugün');
    expect(chatDayLabel(DateTime(2026, 2, 28), now), 'Dün');
    expect(chatDayLabel(DateTime(2026, 2, 26), now), '26.02.2026');
  });

  testWidgets('Okundu paylaşımı kapalıyken geçmiş özel sayacı ilerletir', (tester) async {
    final updates = StreamController<LiveDemoHistory>(sync: true);
    addTearDown(updates.close);
    final read = <Timestamp>[];
    final now = Timestamp.fromDate(DateTime.now());
    var retries = 0;
    var olderLoads = 0;

    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: LiveDemoMessageHistory(
        history: updates.stream,
        uid: 'self',
        readReceipts: false,
        markRead: (_) async => fail('Karşı tarafa okundu kaydı paylaşılmamalı.'),
        markInboxRead: (through) async => read.add(through),
        retry: () => retries++,
        loadOlder: () => olderLoads++,
        limit: 1,
      ),
    )));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    updates.add((cached: false, messages: []));
    await tester.pump();
    expect(find.text('Henüz mesaj yok.'), findsOneWidget);

    updates.add((cached: false, messages: [
      (
        id: 'm',
        senderUid: 'peer',
        recipientUid: 'self',
        text: 'Son mesaj',
        createdAt: now,
        readAt: null,
        hasReadReceipt: false,
        replyTo: null,
      ),
    ]));
    await tester.pump();
    expect(read, [now]);
    expect(find.text('Bugün'), findsOneWidget);
    await tester.tap(find.text('Eski mesajları yükle'));
    expect(olderLoads, 1);

    updates.addError(StateError('offline'));
    await tester.pump();
    await tester.tap(find.text('Tekrar dene'));
    expect(retries, 1);
  });
}
