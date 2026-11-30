import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../firebase_options.dart';
import 'google_desktop_auth_io.dart';

class GoogleSignInResult {
  final String idToken;
  final String email;
  final String? displayName;
  final String uid;

  const GoogleSignInResult({
    required this.idToken,
    required this.email,
    this.displayName,
    required this.uid,
  });
}

class DesktopFirebaseClient {
  static bool _initialized = false;
  static GoogleSignInResult? _desktopSession;

  static bool get isReady =>
      (_initialized && Firebase.apps.isNotEmpty) || _desktopSession != null;

  static Future<bool> ensureInitialized() async {
    if (_initialized && Firebase.apps.isNotEmpty) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _initialized = Firebase.apps.isNotEmpty;
      return _initialized;
    } catch (_) {
      _initialized = false;
      return false;
    }
  }

  /// Windows Desktop Google Sign-In via localhost loopback OAuth browser flow.
  static Future<GoogleSignInResult?> signInWithGoogle() async {
    final opts = DefaultFirebaseOptions.windows;
    final desktopRes = await signInWithGoogleDesktopLoopback(
      apiKey: opts.apiKey,
      authDomain: opts.authDomain ?? '${opts.projectId}.firebaseapp.com',
      projectId: opts.projectId,
      appId: opts.appId,
    );
    if (desktopRes == null) {
      return null;
    }
    final result = GoogleSignInResult(
      idToken: desktopRes.idToken,
      email: desktopRes.email,
      displayName: desktopRes.displayName,
      uid: desktopRes.uid,
    );
    _desktopSession = result;
    return result;
  }

  static Stream<List<Map<String, dynamic>>>? watchOrgAlerts(String orgId) {
    if (!(_initialized && Firebase.apps.isNotEmpty)) return null;
    try {
      return FirebaseFirestore.instance
          .collection('live_alerts')
          .where('org_id', isEqualTo: orgId)
          .limit(20)
          .snapshots()
          .map((snap) => snap.docs.map((d) => d.data()).toList());
    } catch (_) {
      return null;
    }
  }

  static Future<void> signOut() async {
    _desktopSession = null;
    if (_initialized && Firebase.apps.isNotEmpty) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    }
  }
}
