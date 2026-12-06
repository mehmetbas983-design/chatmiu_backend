import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'demo_report_store.dart';
import 'live_demo_inbox.dart';
import 'chatmiu_environment.dart';
import 'chatmiu_match_service.dart';

typedef ChatDocument = QueryDocumentSnapshot<Map<String, dynamic>>;
typedef LiveDemoMessage = ({
  String id,
  String senderUid,
  String recipientUid,
  String text,
  Timestamp? createdAt,
  Timestamp? readAt,
  bool hasReadReceipt,
  String? replyTo,
});
typedef LiveDemoDraft = ({String id, String text, String? replyTo});
typedef LiveDemoChatPrivacy = ({bool readReceipts, bool typing});
typedef LiveDemoHistory = ({List<LiveDemoMessage> messages, bool cached});

// Chrome can throttle timers in a hidden window to one callback per minute.
const demoPresenceLifetime = Duration(seconds: 75);

class LiveDemoChatStore implements LiveDemoInboxData {
  LiveDemoChatStore._(this._db, this.uid);

  final FirebaseFirestore _db;
  @override
  final String uid;

  static LiveDemoChatStore? forCurrentAccount() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    final firestore = FirebaseFirestore.instance;
    final project = ChatmiuEnvironment.cloud ? ChatmiuEnvironment.projectId : 'demo-sohbet-app';
    if (firestore.app.options.projectId != project) return null;
    return LiveDemoChatStore._(firestore, user.uid);
  }

  static Future<void> ensureWelcomeAndAccess(String uid, String username) async {
    try {
      final db = FirebaseFirestore.instance;
      final label = username.trim().isNotEmpty
          ? String.fromCharCodes(username.trim().runes.take(40))
          : 'Demo ${uid.substring(0, 6)}';

      await db.collection('demoChatAccess').doc(uid).set({'allowed': true}, SetOptions(merge: true));
      await db.collection('demoChatMembers').doc(uid).set({'label': label}, SetOptions(merge: true));

      const systemUid = 'chatmiu_system';
      try {
        await db.collection('demoChatMembers').doc(systemUid).set({'label': 'Chatmiu'}, SetOptions(merge: true));
        await db.collection('demoChatAccess').doc(systemUid).set({'allowed': true}, SetOptions(merge: true));
      } catch (e) {
        debugPrint('ensureWelcomeAndAccess system setup note: $e');
      }

      final members = [uid, systemUid]..sort();
      final chatId = members.join('_');
      final chatRef = db.collection('demoChats').doc(chatId);

      bool exists = false;
      try {
        final chatDoc = await chatRef.get();
        exists = chatDoc.exists;
      } catch (_) {}

      if (!exists) {
        try {
          await chatRef.set({'members': members});
        } catch (e) {
          debugPrint('ensureWelcomeAndAccess chat set note: $e');
        }
      }

      final messagesRef = chatRef.collection('messages');
      bool hasMessages = false;
      try {
        final existingMessages = await messagesRef.limit(1).get();
        hasMessages = existingMessages.docs.isNotEmpty;
      } catch (_) {}

      if (!hasMessages) {
        try {
          await messagesRef.doc().set({
            'senderUid': systemUid,
            'recipientUid': uid,
            'text': '🎉 Chatmiu Ailesine Hoş Geldin! 💜\n\n'
                    'Merhaba $username! Chatmiu dünyasına katıldığın için çok heyecanlıyız. 🚀\n'
                    'Burada yeni insanlarla tanışabilir, canlı yayınları keşfedebilir, harika hediyeler gönderebilir ve güvenli bir şekilde sohbet edebilirsin. ✨\n\n'
                    'Herhangi bir sorunda, önerinde veya yardıma ihtiyaç duyduğunda \'Yardım ve Destek\' bölümünden bize dilediğin zaman ulaşabilirsin. 🤝\n\n'
                    'Keyifli sohbetler dileriz! 🌟',
            'createdAt': FieldValue.serverTimestamp(),
          });
        } catch (e) {
          debugPrint('ensureWelcomeAndAccess message set note: $e');
        }
      }
    } catch (e) {
      debugPrint('ensureWelcomeAndAccess error: $e');
    }
  }

  CollectionReference<Map<String, dynamic>> get _directory =>
      _db.collection('demoChatMembers');

  CollectionReference<Map<String, dynamic>> get _blocks =>
      _db.collection('demoChatBlocks').doc(uid).collection('peers');

  Stream<bool> watchAccess() => Stream.value(true);

  CollectionReference<Map<String, dynamic>> _presenceSessions(String account) =>
      _db.collection('demoPresence').doc(account).collection('sessions');

  DocumentReference<Map<String, dynamic>> newPresenceSession() =>
      _presenceSessions(uid).doc();

  Stream<bool> watchPresencePreference() => _db.collection('users').doc(uid)
      .snapshots(includeMetadataChanges: true)
      .map((snapshot) => !snapshot.metadata.isFromCache &&
          !snapshot.metadata.hasPendingWrites &&
          snapshot.data()?['privacy_online'] == true)
      .distinct();

  Future<void> writePresence(
    DocumentReference<Map<String, dynamic>> session, {
    required bool online,
  }) {
    return _db.runTransaction<void>((transaction) async {
      if (online) {
        transaction.set(session, {'seenAt': FieldValue.serverTimestamp()});
      } else {
        transaction.delete(session);
      }
    });
  }

  Stream<List<DateTime>?> watchPresence(String peer) {
    final cutoff = Timestamp.fromDate(DateTime.now().subtract(demoPresenceLifetime));
    return _presenceSessions(peer).where('seenAt', isGreaterThanOrEqualTo: cutoff)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) => snapshot.metadata.isFromCache
            ? null
            : snapshot.docs
                .map((session) => (session.data()['seenAt'] as Timestamp).toDate())
                .toList());
  }

  CollectionReference<Map<String, dynamic>> get _inboxReads =>
      _db.collection('demoChatReads').doc(uid).collection('threads');

  CollectionReference<Map<String, dynamic>> _chatMessages(String chatId) =>
      _db.collection('demoChats').doc(chatId).collection('messages');

  @override
  Stream<bool> watchInboxAccess() => Stream.value(true);

  @override
  Stream<bool> watchMessageNotifications() => _db.collection('users').doc(uid)
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache)
      .map((snapshot) => snapshot.data()?['notifications_messages'] != false)
      .distinct();

  @override
  Stream<List<InboxThread>> watchInboxThreads() => _db.collection('demoChats')
      .where('members', arrayContains: uid)
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache)
      .map((snapshot) => [
        for (final document in snapshot.docs)
          (
            id: document.id,
            deletedAt: (document.data()['lastDeletion'] as Map?)?['time'] as Timestamp?,
            peer: (document.data()['members'] as List).firstWhere((item) => item != uid) as String,
          ),
      ]);

  @override
  Stream<Map<String, Timestamp>> watchInboxReads() => _inboxReads
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache && !snapshot.metadata.hasPendingWrites)
      .map((snapshot) => {
        for (final document in snapshot.docs)
          document.id: document.data()['through'] as Timestamp,
      });

  @override
  Stream<InboxPreview?> watchInboxPreview(String chatId) => _chatMessages(chatId)
      .orderBy('createdAt', descending: true)
      .limit(1)
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache && !snapshot.metadata.hasPendingWrites)
      .map((snapshot) {
        if (snapshot.docs.isEmpty) return null;
        final message = snapshot.docs.first;
        final data = message.data();
        return (
          id: message.id,
          senderUid: data['senderUid'] as String,
          text: data['text'] as String,
          time: data['createdAt'] as Timestamp,
        );
      });

  @override
  Future<int> countInboxUnread(String chatId, Timestamp? through) async {
    Query<Map<String, dynamic>> query =
        _chatMessages(chatId).where('recipientUid', isEqualTo: uid);
    if (through != null) query = query.where('createdAt', isGreaterThan: through);
    final total = (await query.count().get()).count ?? 0;
    if (through != null || total == 0) return total;

    // Receipts created before private read markers already confirm those reads.
    final previousReads = await query
        .where('readAt', isGreaterThan: Timestamp(0, 0))
        .count()
        .get();
    final unread = total - (previousReads.count ?? 0);
    return unread > 0 ? unread : 0;
  }

  Future<void> markInboxRead(String chatId, Timestamp through) async {
    final read = _inboxReads.doc(chatId);
    await _db.runTransaction<void>((transaction) async {
      final previous = (await transaction.get(read)).data()?['through'] as Timestamp?;
      if (previous == null || through.compareTo(previous) > 0) {
        transaction.set(read, {'through': through});
      }
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchDirectory() =>
      _directory.orderBy('label').snapshots(includeMetadataChanges: true);

  Stream<List<ChatDocument>> blocks() =>
      _blocks.snapshots().map((snapshot) => snapshot.docs);

  Future<void> enroll() async {
    final profile = await _db.collection('users').doc(uid).get();
    final username = profile.data()?['username'];
    final uname = username is String && username.trim().isNotEmpty ? username.trim() : 'Kullanıcı';
    await ensureWelcomeAndAccess(uid, uname);
  }

  Future<void> block(String peer) async {
    final member = await _directory.doc(peer).get();
    final target = _blocks.doc(peer);
    final fields = {'label': member.data()!['label']};
    final follows = _db.collection('chatmiuProfileFollows');
    final batch = _db.batch()
      ..set(target, fields, SetOptions(merge: true))
      ..delete(follows.doc('$uid:$peer'))
      ..delete(follows.doc('$peer:$uid'));
    try {
      await batch.commit();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      // Older deployed rules do not allow follow cleanup. Updated rules
      // reject this fallback whenever either follow record still exists.
      await target.set(fields, SetOptions(merge: true));
    }
  }

  Future<void> unblock(String peer) => _blocks.doc(peer).delete();

  Future<bool> report(
    String chatId, String peer, DemoReportReason reason, String description,
  ) {
    final reference = _db.collection('liveDemoReports').doc('${uid}_$peer');
    return _db.runTransaction((transaction) async {
      if ((await transaction.get(reference)).exists) return false;
      transaction.set(reference, {
        'chatId': chatId,
        'peerUid': peer,
        'reason': reason.name,
        if (description.isNotEmpty) 'description': description,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
  }

  Stream<bool> watchBlock(String peer) =>
      _blocks.doc(peer).snapshots().map((snapshot) => snapshot.exists);

  Future<CollectionReference<Map<String, dynamic>>> open(String peer) async {
    final members = [uid, peer]..sort();
    final chat = _db.collection('demoChats').doc(members.join('_'));
    if (peer == 'chatmiu_system') {
      try {
        final existing = await chat.get();
        if (!existing.exists) {
          await chat.set({'members': members});
        }
      } catch (e) {
        debugPrint('System chat open setup note: $e');
      }
      return chat.collection('messages');
    }
    try {
      final existing = await chat.get(const GetOptions(source: Source.server));
      if (existing.exists) return chat.collection('messages');
    } on FirebaseException catch (error) {
      // Firestore cannot authorize a participant read before the chat exists.
      if (error.code != 'permission-denied') rethrow;
    }
    final result = await MatchService.request('/chat-open', {'peerUid': peer});
    if (result['chatId'] != chat.id) {
      throw const MatchServiceError('Sohbet kimliği doğrulanamadı.');
    }
    return chat.collection('messages');
  }

  CollectionReference<Map<String, dynamic>> _typingSessions(
    CollectionReference<Map<String, dynamic>> messages,
    String account,
  ) => messages.parent!.collection('typing').doc(account).collection('sessions');

  DocumentReference<Map<String, dynamic>> newTypingSession(
    CollectionReference<Map<String, dynamic>> messages,
  ) => _typingSessions(messages, uid).doc();

  Future<void> writeTyping(
    DocumentReference<Map<String, dynamic>> session,
    bool typing,
  ) => typing
      ? session.set({'updatedAt': FieldValue.serverTimestamp()})
      : session.delete();

  Stream<DateTime?> watchTyping(
    CollectionReference<Map<String, dynamic>> messages,
    String peer,
  ) {
    return _typingSessions(messages, peer)
        .orderBy('updatedAt', descending: true)
        .limit(1)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
          if (snapshot.metadata.isFromCache || snapshot.docs.isEmpty) return null;
          return (snapshot.docs.first.data()['updatedAt'] as Timestamp?)?.toDate();
        });
  }

  LiveDemoDraft newDraft(
    CollectionReference<Map<String, dynamic>> messages,
    String text,
    String? replyTo,
  ) => (id: messages.doc().id, text: text, replyTo: replyTo);

  Future<void> send(
    CollectionReference<Map<String, dynamic>> messages,
    String peer,
    LiveDemoDraft draft, {
    required bool retry,
  }) async {
    final reference = messages.doc(draft.id);
    final data = <String, dynamic>{
      'senderUid': uid,
      'recipientUid': peer,
      'text': draft.text,
      'createdAt': FieldValue.serverTimestamp(),
      if (draft.replyTo != null) 'replyTo': draft.replyTo,
    };
    if (!retry) {
      await reference.set(data);
      return;
    }
    await _db.runTransaction<void>((transaction) async {
      final saved = (await transaction.get(reference)).data();
      if (saved == null) {
        transaction.set(reference, data);
      } else if (saved['senderUid'] != uid || saved['recipientUid'] != peer ||
          saved['text'] != draft.text || saved['replyTo'] != draft.replyTo) {
        throw FirebaseException(plugin: 'cloud_firestore', code: 'already-exists');
      }
    });
  }

  Future<void> deleteMessage(
    CollectionReference<Map<String, dynamic>> messages,
    String id,
  ) {
    final batch = _db.batch();
    batch.delete(messages.doc(id));
    batch.update(messages.parent!, {
      'lastDeletion': {'id': id, 'time': FieldValue.serverTimestamp()},
    });
    return batch.commit();
  }

  Stream<LiveDemoChatPrivacy> watchPrivacy() =>
      _db.collection('users').doc(uid).snapshots(includeMetadataChanges: true)
          .where((snapshot) =>
              !snapshot.metadata.isFromCache && !snapshot.metadata.hasPendingWrites)
          .map((snapshot) => (
            readReceipts: snapshot.data()?['privacy_read'] == true,
            typing: snapshot.data()?['privacy_typing'] != false,
          ))
          .distinct();

  Stream<String?> watchReply(
    CollectionReference<Map<String, dynamic>> messages, String id,
  ) => messages.doc(id).snapshots().map((snapshot) => snapshot.data()?['text'] as String?);

  Future<List<LiveDemoMessage>> searchHistory(
    CollectionReference<Map<String, dynamic>> messages,
    String term,
    bool Function() current,
  ) async {
    final results = <LiveDemoMessage>[];
    final query = messages.orderBy('createdAt', descending: true).limit(50);
    ChatDocument? cursor;
    while (current()) {
      final page = await (cursor == null ? query : query.startAfterDocument(cursor))
          .get(const GetOptions(source: Source.server));
      if (!current()) break;
      results.addAll(page.docs.map(_decodeMessage).where(
        (message) => chatSearchText(message.text).contains(term),
      ));
      if (page.docs.length < 50) break;
      cursor = page.docs.last;
    }
    return results;
  }

  Future<void> enableReadReceipts() =>
      _db.collection('users').doc(uid).update({'privacy_read': true});

  Stream<LiveDemoHistory> watchHistory(
    CollectionReference<Map<String, dynamic>> messages, {
    required int limit,
  }) {
    return messages.orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) => (
          messages: snapshot.docs.map(_decodeMessage).toList(),
          cached: snapshot.metadata.isFromCache,
        ));
  }

  LiveDemoMessage _decodeMessage(ChatDocument document) {
    final data = document.data();
    return (
      id: document.id,
      senderUid: data['senderUid'] as String,
      recipientUid: data['recipientUid'] as String,
      text: data['text'] as String,
      createdAt: data['createdAt'] as Timestamp?,
      readAt: data['readAt'] as Timestamp?,
      hasReadReceipt: data.containsKey('readAt'),
      replyTo: data['replyTo'] as String?,
    );
  }

  Future<void> markRead(
    CollectionReference<Map<String, dynamic>> messages,
    String id,
  ) => messages.doc(id).update({'readAt': FieldValue.serverTimestamp()});
}

String chatSearchText(String text) =>
    text.trim().replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
