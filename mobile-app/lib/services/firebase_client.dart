import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import '../firebase_options.dart';
import 'google_desktop_auth_stub.dart'
    if (dart.library.io) 'google_desktop_auth_io.dart';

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

class FirebaseClient {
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

  /// Cross-platform Google Sign-In returning verified Firebase `idToken`, `email`,
  /// `displayName`, and `uid` across Web, Android/iOS, and Windows Desktop.
  static Future<GoogleSignInResult?> signInWithGoogle() async {
    if (kIsWeb) {
      await ensureInitialized();
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile')
        ..setCustomParameters({'prompt': 'select_account'});
      final cred = await FirebaseAuth.instance.signInWithPopup(provider);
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

    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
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

    // Windows Desktop & other dart:io hosts use localhost loopback OAuth helper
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
