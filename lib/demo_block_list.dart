import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

enum DemoContact {
  deniz('Deniz'),
  ece('Ece'),
  mert('Mert');

  const DemoContact(this.label);

  final String label;
}

abstract class DemoBlockList {
  static DemoBlockList? forCurrentAccount() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    return _FirestoreDemoBlockList(
      FirebaseFirestore.instance.collection('users').doc(user.uid),
    );
  }

  Stream<Set<DemoContact>> watch();

  Future<void> setBlocked(DemoContact contact, {required bool blocked});
}

class _FirestoreDemoBlockList implements DemoBlockList {
  _FirestoreDemoBlockList(this._profile);

  static const _field = 'blockedDemoContactIds';
  final DocumentReference<Map<String, dynamic>> _profile;

  @override
  Stream<Set<DemoContact>> watch() {
    return _profile.snapshots(includeMetadataChanges: true).map((snapshot) {
      // A cached document may not contain a block saved on another device.
      if (snapshot.metadata.isFromCache) return null;
      final ids = snapshot.data()?[_field];
      return {
        for (final contact in DemoContact.values)
          if (ids is List && ids.contains(contact.name)) contact,
      };
    }).where((contacts) => contacts != null).cast<Set<DemoContact>>();
  }

  @override
  Future<void> setBlocked(DemoContact contact, {required bool blocked}) {
    final ids = [contact.name];
    return _profile.set({
      _field: blocked ? FieldValue.arrayUnion(ids) : FieldValue.arrayRemove(ids),
    }, SetOptions(merge: true));
  }
}
