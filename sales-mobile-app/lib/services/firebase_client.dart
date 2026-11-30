import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../firebase_options.dart';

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

class MobileFirebaseClient {
  static bool _initialized = false;

  static bool get isReady => _initialized && Firebase.apps.isNotEmpty;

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

  /// Mobile-native Google Sign-In returning verified Firebase ID token, email, and UID.
  static Future<GoogleSignInResult?> signInWithGoogle() async {
    await ensureInitialized();
    final provider = GoogleAuthProvider()
      ..addScope('email')
      ..addScope('profile')
      ..setCustomParameters({'prompt': 'select_account'});
    final cred = await FirebaseAuth.instance.signInWithProvider(provider);
    final user = cred.user;
    final token = await user?.getIdToken();
    if (user == null || token == null || token.isEmpty) {
      throw StateError('Google sign-in returned an empty Firebase ID token.');
    }
    return GoogleSignInResult(
      idToken: token,
      email: user.email ?? '',
      displayName: user.displayName,
      uid: user.uid,
    );
  }

  static Stream<List<Map<String, dynamic>>>? watchOrgAlerts(String orgId) {
    if (!isReady) return null;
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
    if (isReady) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    }
  }
}
