

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;











class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for ios - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macos - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBh0kIA4UXz1XcwE7hE4AjErWnIQzsj41s',
    appId: '1:790997825941:web:34995688ebb7f402e5de9c',
    messagingSenderId: '790997825941',
    projectId: 'jnnce-785af',
    authDomain: 'jnnce-785af.firebaseapp.com',
    storageBucket: 'jnnce-785af.firebasestorage.app',
    measurementId: 'G-P3GCZ85Y1P',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyB-70Cj4VFUMQtE8UvqNw1fdv1R3isxb78',
    appId: '1:790997825941:android:e5d8174038cffb24e5de9c',
    messagingSenderId: '790997825941',
    projectId: 'jnnce-785af',
    storageBucket: 'jnnce-785af.firebasestorage.app',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyBh0kIA4UXz1XcwE7hE4AjErWnIQzsj41s',
    appId: '1:790997825941:web:9ccd3b966877fc0ce5de9c',
    messagingSenderId: '790997825941',
    projectId: 'jnnce-785af',
    authDomain: 'jnnce-785af.firebaseapp.com',
    storageBucket: 'jnnce-785af.firebasestorage.app',
    measurementId: 'G-V8S3TLYC7J',
  );
}
