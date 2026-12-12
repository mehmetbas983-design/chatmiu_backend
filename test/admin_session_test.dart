import 'package:firebase_auth/firebase_auth.dart';
// ignore: depend_on_referenced_packages, implementation_imports
import 'package:firebase_auth_platform_interface/src/pigeon/messages.pigeon.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sohbet_app/admin_firebase_session.dart';

class _DemoFirebaseHost extends MockFirebaseApp {
  final initialized = <String>[];

  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [];

  @override
  Future<CoreInitializeResponse> initializeApp(
    String appName,
    CoreFirebaseOptions options,
  ) async {
    initialized.add(appName);
    return CoreInitializeResponse(
      name: appName,
      options: options,
      pluginConstants: {},
    );
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('Yönetici ve normal oturumlar aynı süreçte tekrar açılıp kapanır', () async {
    const adminAppName = 'sohbet-admin';
    const adminEmail = 'admin@example.invalid';
    const normalEmail = 'test@example.invalid';
    const password = 'SentetikDemoSifre1';
    final host = _DemoFirebaseHost();
    TestFirebaseCoreHostApi.setUp(host);
    addTearDown(() => TestFirebaseCoreHostApi.setUp(null));

    final signedIn = <String, String>{};
    final emulatorConfigured = <String>[];

    void mock(
      String api,
      String method,
      List<Object?> Function(List<Object?> arguments) reply,
    ) {
      final channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.firebase_auth_platform_interface.$api.$method',
        FirebaseAuthHostApi.pigeonChannelCodec,
      );
      binding.defaultBinaryMessenger.setMockDecodedMessageHandler(
        channel,
        (message) async => reply(message! as List<Object?>),
      );
      addTearDown(() {
        binding.defaultBinaryMessenger.setMockDecodedMessageHandler(channel, null);
      });
    }

    const authApi = 'FirebaseAuthHostApi';
    mock(authApi, 'useEmulator', (args) {
      emulatorConfigured.add((args.first! as AuthPigeonFirebaseApp).appName);
      expect(args[1], anyOf('127.0.0.1', '10.0.2.2', '192.168.1.103'));
      expect(args[2], 9099);
      return [null];
    });
    mock(authApi, 'signInWithEmailAndPassword', (args) {
      final app = (args.first! as AuthPigeonFirebaseApp).appName;
      final email = args[1]! as String;
      signedIn[app] = email;
      return [
        InternalUserCredential(
          user: InternalUserDetails(
            userInfo: InternalUserInfo(
              uid: email,
              email: email,
              isAnonymous: false,
              isEmailVerified: false,
            ),
            providerData: [],
          ),
        ),
      ];
    });
    mock('FirebaseAuthUserHostApi', 'getIdToken', (args) {
      final app = (args.first! as AuthPigeonFirebaseApp).appName;
      expect(args[1], true);
      return [
        InternalIdTokenResult(claims: {'admin': signedIn[app] == adminEmail}),
      ];
    });
    mock(authApi, 'signOut', (args) {
      signedIn.remove((args.first! as AuthPigeonFirebaseApp).appName);
      return [null];
    });

    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'demo-api-key',
        appId: '1:123456789:web:abcdef',
        messagingSenderId: '123456789',
        projectId: 'demo-sohbet-app',
      ),
    );
    final primary = FirebaseAuth.instance;
    final first = await AdminFirebaseSession.getInstance();
    expect(first.auth, isNot(same(primary)));

    for (var cycle = 0; cycle < 3; cycle++) {
      final admin = await AdminFirebaseSession.getInstance();
      expect(admin, same(first));
      expect(await admin.signIn(adminEmail, password), isTrue);
      expect(primary.currentUser, isNull);
      await admin.signOut();
      expect(admin.auth.currentUser, isNull);
      expect(Firebase.app(adminAppName).options.projectId, 'demo-sohbet-app');

      await primary.signInWithEmailAndPassword(
        email: normalEmail,
        password: password,
      );
      expect(primary.currentUser?.email, normalEmail);
      expect(admin.auth.currentUser, isNull);
      expect(await admin.signIn(normalEmail, password), isFalse);
      await admin.signOut();
      expect(primary.currentUser?.email, normalEmail);
      await primary.signOut();
    }

    expect(signedIn, isEmpty);
    expect(host.initialized.where((name) => name == adminAppName), hasLength(1));
    expect(emulatorConfigured, [adminAppName]);
  });
}
