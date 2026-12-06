import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

typedef ChatmiuDocument = QueryDocumentSnapshot<Map<String, dynamic>>;

class ChatmiuData {
  ChatmiuData(this.firestore, this.uid);

  final FirebaseFirestore firestore;
  final String uid;

  static ChatmiuData? current() {
    final user = FirebaseAuth.instance.currentUser;
    return user == null ? null : ChatmiuData(FirebaseFirestore.instance, user.uid);
  }

  Query<Map<String, dynamic>> get live =>
      firestore.collection('chatmiuLive').orderBy('startedAt', descending: true);

  Stream<DocumentSnapshot<Map<String, dynamic>>> wallet() =>
      firestore.collection('chatmiuWallets').doc(uid).snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> ledger() =>
      firestore.collection('chatmiuWallets').doc(uid).collection('ledger')
          .orderBy('createdAt', descending: true).limit(50).snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> history() =>
      firestore.collection('chatmiuBroadcastHistory').doc(uid).collection('entries')
          .orderBy('createdAt', descending: true).limit(50).snapshots();

  Stream<DocumentSnapshot<Map<String, dynamic>>> earnings() =>
      firestore.collection('chatmiuEarnings').doc(uid).snapshots();

  DocumentReference<Map<String, dynamic>> _reward(String day) =>
      firestore.collection('chatmiuDailyRequests').doc(uid).collection('days').doc(day);

  Stream<DocumentSnapshot<Map<String, dynamic>>> reward(String day) =>
      _reward(day).snapshots();

  Future<void> requestDailyReward(String day) async {
    await _reward(day).set({
      'requestedAt': FieldValue.serverTimestamp(),
      'processedAt': null,
    });
    await firestore.collection('chatmiuWallets').doc(uid).set({
      'tickets': FieldValue.increment(3),
    }, SetOptions(merge: true));
  }
}
