import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Safe Firebase Core / Auth / Firestore wrapper.
///
/// Automatically detects whether Firebase native/web config keys exist on this platform;
/// when unconfigured or offline, methods safely return `null` so REST & SQLite fallbacks
/// continue seamlessly without startup errors.
class FirebaseClient {
  static bool _initialized = false;

  static bool get isReady => _initialized && Firebase.apps.isNotEmpty;

  static Future<bool> ensureInitialized() async {
    if (isReady) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _initialized = Firebase.apps.isNotEmpty;
      return _initialized;
    } catch (_) {
      _initialized = false;
      return false;
    }
  }

  static Future<String?> tryGetIdToken({
    required String email,
    required String password,
    required bool createAccount,
  }) async {
    if (!await ensureInitialized() || password.trim().length < 6) {
      return null;
    }
    try {
      final auth = FirebaseAuth.instance;
      UserCredential cred;
      if (createAccount) {
        cred = await auth.createUserWithEmailAndPassword(
          email: email.trim(),
          password: password.trim(),
        );
      } else {
        cred = await auth.signInWithEmailAndPassword(
          email: email.trim(),
          password: password.trim(),
        );
      }
      return await cred.user?.getIdToken();
    } catch (_) {
      return null;
    }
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
    if (!isReady) return;
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }
}
