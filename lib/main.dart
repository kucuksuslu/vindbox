import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'home/homepage.dart'; // senin WindHomePage dosyan
import 'home/home_page.dart';
import 'firebase_options.dart'; // eğer flutterfire ile oluşturduysan

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform, // eğer yoksa Firebase.initializeApp() kullan
  );

  // Web: oturumun "kalıcı" (local) tutulmasını zorla
  if (kIsWeb) {
    try {
      // import 'package:firebase_auth/firebase_auth.dart' gerekir
      await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    } catch (e) {
      debugPrint('setPersistence hata: $e');
    }
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VindBox',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: const AuthGate(),
    );
  }
}

/// AuthGate: oturumu dinler ve uygun sayfayı döndürür
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        // yüklenme sırasında gösterecek bir şey
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        final user = snapshot.data;
        if (user != null) {
          // Oturum açmış kullanıcı varsa doğrudan ana sayfaya
          return const HomePage();
        } else {
          // Oturum yoksa giriş sayfası
          return const WindHomePage();
        }
      },
    );
  }
}