import 'package:flutter/material.dart';

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Gizlilik Politikası", style: TextStyle(color: Colors.white)),
        backgroundColor: const Color(0xFF3387F5),
        iconTheme: const IconThemeData(
          color: Colors.white, // Geri tuşunun rengi
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text(
                "VindBox Gizlilik Politikası",
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold, color: Color(0xFF3387F5)),
              ),
              SizedBox(height: 18),
              Text(
                "Bu uygulama kişisel verilerinizi korumayı taahhüt eder. "
                "Toplanan bilgiler yalnızca uygulamanın işlevleri için kullanılır ve 3. şahıslarla paylaşılmaz.\n\n"
                "• Kişisel bilgileriniz (e-posta, rehber, fotoğraflar) sadece yedekleme ve geri yükleme amaçlı kullanılır.\n"
                "• Verileriniz güvenli şekilde saklanır ve şifrelenir.\n"
                "• Google ile girişte sadece ad, mail ve profil bilgileri alınır.\n"
                "• Yasal zorunluluk olmadıkça bilgileriniz paylaşılmaz.\n\n",
                style: TextStyle(fontSize: 16.5, color: Colors.black87),
              ),
              SizedBox(height: 16),
              Text(
                "Bu politikayı kabul ederek uygulamayı kullanmaya başlayabilirsiniz.",
                style: TextStyle(fontSize: 15, color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
  }
}