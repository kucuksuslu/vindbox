import 'package:flutter/material.dart';
import 'privacy_policy_page.dart';

class WelcomeConsentScreen extends StatelessWidget {
  final VoidCallback onAccept;

  const WelcomeConsentScreen({super.key, required this.onAccept});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFE0EEFF),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 410),
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFE0EEFF), Color(0xFFD6F3EC)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.blueAccent.withOpacity(0.10),
                      blurRadius: 38,
                      spreadRadius: 6,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.88, end: 1.0),
                      duration: const Duration(milliseconds: 650),
                      curve: Curves.easeOutBack,
                      builder: (context, scale, child) {
                        return Transform.scale(
                          scale: scale,
                          child: child,
                        );
                      },
                      child: Image.asset(
                        'assets/logo.png',
                        height: 90,
                        width: 90,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      "Hoşgeldin!",
                      style: TextStyle(
                        fontSize: 29,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF3387F5),
                        letterSpacing: 0.3,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      "Uygulamanın çalışabilmesi için bazı izinler gereklidir:",
                      style: TextStyle(
                        fontSize: 16.5,
                        color: Color(0xFF1A2340),
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    _PermissionInfoTile(
                      icon: Icons.photo_library_rounded,
                      title: "Fotoğraf/Medya Erişimi",
                      desc: "Yedekleme için fotoğraflara ve medyaya erişim izni gereklidir.",
                    ),
                    const SizedBox(height: 8),
                    _PermissionInfoTile(
                      icon: Icons.contacts_rounded,
                      title: "Rehber/Kişiler Erişimi",
                      desc: "Kişileri yedeklemek ve geri yüklemek için erişim izni gereklidir.",
                    ),
                    const SizedBox(height: 8),
                    _PermissionInfoTile(
                      icon: Icons.login_rounded,
                      title: "Google ile Giriş",
                      desc: "Google hesabınız ile hızlı ve güvenli giriş için Google hizmetleri kullanılır.",
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text(
                        "Devam ederek bu izinleri aldığımı ve uygulamanın gizlilik politikasını okuduğumu kabul ediyorum.",
                        style: TextStyle(
                          fontSize: 13.7,
                          color: Colors.black87,
                          fontWeight: FontWeight.w500,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 28),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: const Text("Kabul Ediyorum"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF3387F5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 22),
                        textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        elevation: 2,
                      ),
                      onPressed: () {
                        // Butona tıklandığında mounted kontrolü gerekmiyor çünkü StatelessWidget
                        onAccept();
                      },
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const PrivacyPolicyPage(),
                        ));
                      },
                      child: const Text(
                        "Gizlilik politikasını oku",
                        style: TextStyle(color: Colors.black),
                      ),
                    )
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionInfoTile extends StatelessWidget {
  final IconData icon;
  final String title, desc;
  const _PermissionInfoTile({required this.icon, required this.title, required this.desc});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.blueAccent.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: Colors.blueAccent, size: 28),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: Color(0xFF1A2340),
                  )),
              Text(desc, style: const TextStyle(fontSize: 13.2, color: Colors.black54)),
            ],
          ),
        ),
      ],
    );
  }
}