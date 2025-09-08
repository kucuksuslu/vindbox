// GENERATED MANUALLY from your google-services.json values.
// If you also target iOS/Web/Desktop, add their options similarly.
// Note: If you encounter issues with Storage, try changing storageBucket to "windbox-4b3b3.appspot.com".

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'This firebase_options.dart currently does not include Web configuration.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _androidOptionsForPackage();
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        throw UnsupportedError(
          'This firebase_options.dart currently provides only Android configuration.',
        );
    }
  }

  // com.example.vindbox
  static const FirebaseOptions androidVindbox = FirebaseOptions(
    apiKey: 'AIzaSyDg85wjHEKCRlLqm8pHpw6G6TGieZSOXhk',
    appId: '1:203681734094:android:485779aca34f8a00cd5f9f',
    messagingSenderId: '203681734094',
    projectId: 'windbox-4b3b3',
    storageBucket: 'windbox-4b3b3.firebasestorage.app',
  );

  // com.example.windbox
  static const FirebaseOptions androidWindbox = FirebaseOptions(
    apiKey: 'AIzaSyDg85wjHEKCRlLqm8pHpw6G6TGieZSOXhk',
    appId: '1:203681734094:android:bf8856a660428892cd5f9f',
    messagingSenderId: '203681734094',
    projectId: 'windbox-4b3b3',
    storageBucket: 'windbox-4b3b3.firebasestorage.app',
  );

  // Package name'e göre doğru config'i döndürür
  static FirebaseOptions _androidOptionsForPackage() {
    // Bu satır Flutter 3.16+ için: flutter run --dart-define=FLUTTER_PACKAGE_NAME=com.example.vindbox
    final packageName = const String.fromEnvironment('FLUTTER_PACKAGE_NAME', defaultValue: '');
    if (packageName == 'com.example.vindbox') {
      return androidVindbox;
    } else if (packageName == 'com.vindbox.app') {
      return androidWindbox;
    }
    // Eğer packageName alınamıyorsa default olarak windbox'u döndür
    return androidWindbox;
  }
}