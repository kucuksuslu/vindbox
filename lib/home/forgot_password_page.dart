import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({Key? key}) : super(key: key);

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final TextEditingController _emailController = TextEditingController();
  bool _isLoading = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _sendResetEmail() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'Lütfen e‑posta girin.');
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Şifre sıfırlama e‑postası gönderildi. Gelen kutunuzu kontrol edin.'),
        ),
      );
      Navigator.of(context).pop();
    } on FirebaseAuthException catch (e) {
      String msg;
      switch (e.code) {
        case 'invalid-email':
          msg = 'Geçersiz e‑posta adresi.';
          break;
        case 'user-not-found':
          msg = 'Bu e‑postayla kayıtlı kullanıcı bulunamadı.';
          break;
        case 'too-many-requests':
          msg = 'Çok fazla talep. Bir süre sonra tekrar deneyin.';
          break;
        default:
          msg = e.message ?? 'Şifre sıfırlama sırasında hata oluştu.';
      }
      setState(() => _error = msg);
    } catch (e) {
      setState(() => _error = 'İstek sırasında hata: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _primaryGradientButton({
    required VoidCallback? onPressed,
    required String label,
    required bool loading,
  }) {
    final borderRadius = BorderRadius.circular(12.0);
    return GestureDetector(
      onTap: (onPressed == null || loading) ? null : onPressed,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: onPressed == null ? 0.6 : 1.0,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF6DC8FF),
                Color(0xFF73A1F9),
                Color(0xFFA8EDDC),
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF73A1F9).withOpacity(0.26),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Center(
            child: loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // extendBodyBehindAppBar allows the gradient to go behind the AppBar
    final topPadding = MediaQuery.of(context).padding.top;
    final totalHeight = MediaQuery.of(context).size.height;
    // We'll make the card fill the remaining height of the screen so there's no black area below.
    final cardHeight = totalHeight - 0;

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Şifremi Unuttum'),
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.black87,
      ),
      body: Stack(
        children: [
          // Full-screen soft pastel gradient background (same as WindHomePage)
          Positioned.fill(
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: [0.0, 0.55, 1.0],
                  colors: [
                    Color(0xFFE0EEFF), // light pastel blue
                    Color(0xFFD6F3EC), // light pastel mint
                    Color(0xFFE8E0FF), // light pastel lavender
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            child: SingleChildScrollView(
              // SingleChildScrollView kept to allow keyboard adjustments on small screens.
              child: SizedBox(
                height: cardHeight+5,
                child: Center(
                  child: Container(
                    // To keep horizontal padding but make vertical full-screen, set height to cardHeight minus top inset
                    height: cardHeight,
                    margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    padding: EdgeInsets.fromLTRB(20, topPadding + 2, 20, 20),
                    decoration: BoxDecoration(
                      // Make the container transparent so the gradient shows through entirely
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      // center content vertically instead of spaceBetween
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Top area: title and description
                        Column(
                          children: const [
                            Text(
                              'E‑posta ile şifre sıfırlama',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                              textAlign: TextAlign.center,
                            ),
                            SizedBox(height: 12),
                            Text(
                              'Kayıtlı olduğunuz e‑posta adresinizi girin. Size şifre sıfırlama bağlantısı gönderilecektir.',
                              style: TextStyle(fontSize: 13, color: Colors.black87),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),

                        const SizedBox(height: 2),

                        // Middle: input field
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.06),
                                blurRadius: 12,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: TextField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              hintText: 'E‑posta adresi',
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 14),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide:
                                    BorderSide(color: Colors.white.withOpacity(0.6)),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                    color: const Color(0xFF4FB9AE), width: 1.6),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8.0),
                            child: Text(_error!, style: const TextStyle(color: Colors.red)),
                          ),

                        const SizedBox(height: 20),

                        // Bottom: primary button and back button
                        SizedBox(
                          width: double.infinity,
                          child: _primaryGradientButton(
                            onPressed: _isLoading ? null : _sendResetEmail,
                            label: 'Şifre Sıfırlama E‑postası Gönder',
                            loading: _isLoading,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              side: BorderSide(color: Colors.grey.shade300),
                              foregroundColor: Colors.black87,
                            ),
                            child: const Text(
                              'Geri',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}