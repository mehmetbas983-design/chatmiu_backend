import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'demo_block_list.dart';

enum DemoReportReason {
  spam('Spam'),
  harassment('Taciz'),
  inappropriateContent('Uygunsuz içerik'),
  fakeProfile('Sahte profil'),
  other('Diğer');

  const DemoReportReason(this.label);

  final String label;
}

abstract class DemoReportStore {
  static DemoReportStore? forCurrentAccount() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    final firestore = FirebaseFirestore.instance;
    return _FirestoreDemoReportStore(
      firestore,
      firestore.collection('users').doc(user.uid),
    );
  }

  /// Returns false if this account has already reported the demo contact.
  Future<bool> submit(
    DemoContact contact,
    DemoReportReason reason, {
    required String description,
  });
}

class _FirestoreDemoReportStore implements DemoReportStore {
  _FirestoreDemoReportStore(this._firestore, this._profile);

  static const _field = 'demoReports';
  final FirebaseFirestore _firestore;
  final DocumentReference<Map<String, dynamic>> _profile;

  @override
  Future<bool> submit(
    DemoContact contact,
    DemoReportReason reason, {
    required String description,
  }) {
    return _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(_profile);
      final reports = snapshot.data()?[_field];
      if (reports is Map && reports.containsKey(contact.name)) return false;

      transaction.set(_profile, {
        _field: {
          contact.name: {
            'reason': reason.name,
            if (description.isNotEmpty) 'description': description,
            'createdAt': FieldValue.serverTimestamp(),
          },
        },
      }, SetOptions(merge: true));
      return true;
    });
  }
}
