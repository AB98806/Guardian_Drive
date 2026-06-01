import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) throw UnsupportedError('Web nie jest skonfigurowany');
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError('Ta platforma nie jest wspierana');
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyD1PzleiPjfm8TuTIhCgTi_YwgGPWfypRM',
    appId: '1:599990480221:android:2202acd8bbd8412193ccb4',
    messagingSenderId: '599990480221',
    projectId: 'guardiandrive-60a3a',
    storageBucket: 'guardiandrive-60a3a.firebasestorage.app',
  );
}