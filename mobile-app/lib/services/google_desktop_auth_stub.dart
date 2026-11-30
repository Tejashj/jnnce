class DesktopGoogleAuthResult {
  final String idToken;
  final String email;
  final String? displayName;
  final String uid;

  const DesktopGoogleAuthResult({
    required this.idToken,
    required this.email,
    this.displayName,
    required this.uid,
  });
}

Future<DesktopGoogleAuthResult?> signInWithGoogleDesktopLoopback({
  required String apiKey,
  required String authDomain,
  required String projectId,
  required String appId,
}) {
  throw UnsupportedError('Desktop loopback Google Sign-In is only available on dart:io platforms.');
}
