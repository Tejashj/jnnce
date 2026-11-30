import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';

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
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final localOrigin = 'http://localhost:${server.port}';
  final completer = Completer<DesktopGoogleAuthResult?>();

  late final StreamSubscription<HttpRequest> sub;
  sub = server.listen((HttpRequest request) async {
    final path = request.uri.path;

    if (request.method == 'GET' && (path == '/' || path == '/index.html')) {
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.html;
      request.response.write(_buildLoopbackAuthHtml(
        apiKey: apiKey,
        authDomain: authDomain,
        projectId: projectId,
        appId: appId,
        localOrigin: localOrigin,
      ));
      await request.response.close();
      return;
    }

    if (request.method == 'POST' && path == '/callback') {
      try {
        final rawBody = await utf8.decoder.bind(request).join();
        final data = Map<String, dynamic>.from(jsonDecode(rawBody) as Map);
        var idToken = data['idToken']?.toString().trim() ?? '';
        var email = data['email']?.toString().trim() ?? '';
        var displayName = data['displayName']?.toString();
        var uid = data['uid']?.toString().trim() ?? '';

        // If caller forwarded a raw Google OAuth id_token, exchange via Identity Toolkit
        final googleIdToken = data['googleIdToken']?.toString().trim() ?? '';
        if (idToken.isEmpty && googleIdToken.isNotEmpty) {
          final exchanged = await _exchangeGoogleIdTokenViaIdentityToolkit(
            apiKey: apiKey,
            googleIdToken: googleIdToken,
            requestUri: localOrigin,
          );
          idToken = exchanged.idToken;
          email = exchanged.email;
          displayName = exchanged.displayName;
          uid = exchanged.uid;
        }

        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'ok': true}));
        await request.response.close();

        if (!completer.isCompleted) {
          if (idToken.isEmpty) {
            completer.completeError(
              StateError('Google Sign-In did not return a Firebase ID token.'),
            );
          } else {
            completer.complete(
              DesktopGoogleAuthResult(
                idToken: idToken,
                email: email,
                displayName: displayName,
                uid: uid,
              ),
            );
          }
        }
      } catch (e) {
        request.response.statusCode = HttpStatus.badRequest;
        request.response.write(jsonEncode({'ok': false, 'error': e.toString()}));
        await request.response.close();
        if (!completer.isCompleted) {
          completer.completeError(e);
        }
      }
      return;
    }

    if (request.method == 'POST' && path == '/cancel') {
      request.response.statusCode = HttpStatus.ok;
      request.response.write('{"cancelled":true}');
      await request.response.close();
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  });

  try {
    final launched = await launchUrl(
      Uri.parse('$localOrigin/'),
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      throw StateError('Unable to launch system browser for Google Sign-In.');
    }
    return await completer.future.timeout(
      const Duration(minutes: 3),
      onTimeout: () => throw TimeoutException('Google Sign-In timed out waiting for browser completion.'),
    );
  } finally {
    await sub.cancel();
    await server.close(force: true);
  }
}

Future<DesktopGoogleAuthResult> _exchangeGoogleIdTokenViaIdentityToolkit({
  required String apiKey,
  required String googleIdToken,
  required String requestUri,
}) async {
  final dio = Dio();
  final resp = await dio.post(
    'https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=$apiKey',
    data: {
      'postBody': 'id_token=$googleIdToken&providerId=google.com',
      'requestUri': requestUri,
      'returnIdpCredential': true,
      'returnSecureToken': true,
    },
  );
  final data = Map<String, dynamic>.from(resp.data as Map);
  return DesktopGoogleAuthResult(
    idToken: data['idToken']?.toString() ?? '',
    email: data['email']?.toString() ?? '',
    displayName: data['displayName']?.toString() ?? data['fullName']?.toString(),
    uid: data['localId']?.toString() ?? '',
  );
}

String _buildLoopbackAuthHtml({
  required String apiKey,
  required String authDomain,
  required String projectId,
  required String appId,
  required String localOrigin,
}) {
  final cfgJson = jsonEncode({
    'apiKey': apiKey,
    'authDomain': authDomain,
    'projectId': projectId,
    'appId': appId,
  });
  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>PharmaLead AI — Google Sign-In</title>
  <style>
    body { margin: 0; background: #06090f; color: #e2e8f0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100vh; }
    .card { width: 420px; background: #0d131e; border: 1px solid #1f2a3c; border-radius: 16px; padding: 28px; box-shadow: 0 20px 50px rgba(0,0,0,0.45); text-align: center; }
    h1 { font-size: 20px; margin: 0 0 8px; }
    p { font-size: 13px; color: #94a3b8; margin: 0 0 22px; line-height: 1.5; }
    button { width: 100%; padding: 12px 16px; border-radius: 10px; border: 0; font-size: 14px; font-weight: 700; cursor: pointer; background: #14b8a6; color: #041014; }
    button:disabled { opacity: 0.6; cursor: default; }
    .cancel { margin-top: 10px; background: transparent; border: 1px solid #334155; color: #94a3b8; }
    .status { margin-top: 16px; font-size: 12px; color: #5eead4; min-height: 18px; }
    .err { color: #fda4af; }
  </style>
  <script src="https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js"></script>
  <script src="https://www.gstatic.com/firebasejs/10.14.1/firebase-auth-compat.js"></script>
</head>
<body>
  <div class="card">
    <h1>PharmaLead AI Workspace</h1>
    <p>Authenticate with your Google account to return securely to the Windows Desktop app.</p>
    <button id="signinBtn" onclick="startGoogleSignIn()">Continue with Google</button>
    <button class="cancel" onclick="cancelSignIn()">Cancel</button>
    <div id="status" class="status"></div>
  </div>
  <script>
    const firebaseConfig = $cfgJson;
    firebase.initializeApp(firebaseConfig);
    const auth = firebase.auth();

    async function completeWithUser(user) {
      const idToken = await user.getIdToken();
      await fetch('$localOrigin/callback', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          idToken,
          email: user.email || '',
          displayName: user.displayName || '',
          uid: user.uid || ''
        })
      });
      document.getElementById('status').textContent = 'Signed in as ' + (user.email || 'Google user') + '. You can close this tab and return to PharmaLead AI.';
      document.getElementById('signinBtn').style.display = 'none';
    }

    async function startGoogleSignIn() {
      const btn = document.getElementById('signinBtn');
      const status = document.getElementById('status');
      btn.disabled = true;
      status.className = 'status';
      status.textContent = 'Opening Google Sign-In...';
      try {
        const provider = new firebase.auth.GoogleAuthProvider();
        provider.addScope('email');
        provider.addScope('profile');
        provider.setCustomParameters({ prompt: 'select_account' });
        const result = await auth.signInWithPopup(provider);
        await completeWithUser(result.user);
      } catch (err) {
        btn.disabled = false;
        status.className = 'status err';
        status.textContent = (err && err.message) ? err.message : 'Google Sign-In failed. Click Continue with Google to retry.';
      }
    }

    async function cancelSignIn() {
      await fetch('$localOrigin/cancel', { method: 'POST' });
      window.close();
    }

    // Handle direct OAuth hash fragments if redirected with id_token
    window.addEventListener('load', async () => {
      if (window.location.hash && window.location.hash.includes('id_token=')) {
        const params = new URLSearchParams(window.location.hash.substring(1));
        const googleIdToken = params.get('id_token');
        if (googleIdToken) {
          await fetch('$localOrigin/callback', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ googleIdToken })
          });
          document.getElementById('status').textContent = 'Google token verified. Return to PharmaLead AI.';
        }
      }
    });
  </script>
</body>
</html>''';
}
