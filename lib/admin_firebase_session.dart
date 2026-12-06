import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'local_emulator.dart';

class AdminFirebaseSession {
  AdminFirebaseSession._(this.auth, this.firestore);

  static Future<AdminFirebaseSession>? _initialization;

  final FirebaseAuth auth;
  final FirebaseFirestore firestore;

  static Future<AdminFirebaseSession> getInstance() async {
    final initialization = _initialization ??= _configure();
    try {
      return await initialization;
    } catch (_) {
      if (identical(_initialization, initialization)) _initialization = null;
      rethrow;
    }
  }

  static Future<AdminFirebaseSession> _configure() async {
    final options = Firebase.app().options;
    if (options.projectId != 'demo-sohbet-app') {
      throw FirebaseException(plugin: 'firebase_auth', code: 'admin-local-only');
    }

    // FlutterFire caches services by app name. Keep this app alive when signing out.
    final app = await Firebase.initializeApp(name: 'sohbet-admin', options: options);
    final auth = FirebaseAuth.instanceFor(app: app);
    final firestore = FirebaseFirestore.instanceFor(app: app);
    firestore.settings = const Settings(persistenceEnabled: false);
    firestore.useFirestoreEmulator(localEmulatorHost, 8081);
    await auth.useAuthEmulator(localEmulatorHost, 9099);
    if (kIsWeb) await auth.setPersistence(Persistence.NONE);
    return AdminFirebaseSession._(auth, firestore);
  }

  Future<bool> signIn(String email, String password) async {
    final credential = await auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    final token = await credential.user?.getIdTokenResult(true);
    return token?.claims?['admin'] == true;
  }

  Future<void> signOut() => auth.signOut();
}
