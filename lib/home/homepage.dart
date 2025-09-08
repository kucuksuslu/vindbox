import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'signup_page.dart';
import 'home_page.dart';
import 'welcome_consent.dart';
import 'forgot_password_page.dart';
import 'welcome_slide_screen.dart';

class WindHomePage extends StatefulWidget {
  const WindHomePage({Key? key}) : super(key: key);

  @override
  State<WindHomePage> createState() => _WindHomePageState();
}

class _WindHomePageState extends State<WindHomePage> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

  String? errorMessage;
  bool isLoading = false;
  bool _obscure = true;

  bool _consentAccepted = false;
  bool _consentChecked = false;
  bool _showConsentScreen = false; // Slaytlar bittiğinde onay sayfasına geçiş için

  // Uygulamanın her ekranında aynı arka planı vermek için yardımcı sarmalayıcı
  static const BoxDecoration _appBackground = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: [0.0, 0.55, 1.0],
      colors: [
        Color(0xFFE0EEFF),
        Color(0xFFD6F3EC),
        Color(0xFFE8E0FF),
      ],
    ),
  );

  Widget _withBackground(Widget child) {
    return Container(
      decoration: _appBackground,
      child: child,
    );
  }

  @override
  void initState() {
    super.initState();
    _emailFocus.addListener(() {
      if (mounted) setState(() {});
    });
    _passwordFocus.addListener(() {
      if (mounted) setState(() {});
    });

    _checkConsent();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        final opts = Firebase.app().options;
        final apiKey = opts.apiKey;
        final maskedKey = (apiKey.length > 8)
            ? '${apiKey.substring(0, 6)}...${apiKey.substring(apiKey.length - 4)}'
            : apiKey;
        debugPrint(
            'AUTH-DEBUG → projectId=${opts.projectId}, appId=${opts.appId}, apiKey=$maskedKey, isWeb=$kIsWeb, platform=$defaultTargetPlatform');
      } catch (e) {
        debugPrint('AUTH-DEBUG → Firebase app options okunamadı: $e');
      }
    });
  }

  Future<void> _checkConsent() async {
    final prefs = await SharedPreferences.getInstance();
    final accepted = prefs.getBool('vindbox_consent_accepted') ?? false;
    if (!mounted) return;
    setState(() {
      _consentAccepted = accepted;
      _consentChecked = true;
      _showConsentScreen = false; // her açılışta slaytlardan başla
    });
  }

  Future<void> _acceptConsent() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('vindbox_consent_accepted', true);
    if (!mounted) return;
    setState(() {
      _consentAccepted = true;
      _showConsentScreen = false;
    });
  }

  @override
  void dispose() {
    _emailFocus.dispose();
    _passwordFocus.dispose();
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> signInWithEmail() async {
    if (!mounted) return;
    setState(() {
      errorMessage = null;
      isLoading = true;
    });

    final email = emailController.text.trim();
    final password = passwordController.text;

    debugPrint(
        'AUTH-DEBUG → Direct signIn attempt email="$email", codeUnits=${email.codeUnits}');

    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      debugPrint(
          'AUTH-DEBUG → signIn success uid=${cred.user?.uid}, providers=${cred.user?.providerData.map((p) => p.providerId).toList()}');

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomePage()),
      );
    } on FirebaseAuthException catch (e) {
      debugPrint(
          'AUTH-DEBUG → signIn error code=${e.code}, message=${e.message}');
      if (!mounted) return;
      String msg;
      switch (e.code) {
        case 'user-not-found':
          msg = 'Bu e‑postayla kayıtlı kullanıcı yok.';
          break;
        case 'wrong-password':
        case 'invalid-credential':
          msg = 'E‑posta veya şifre hatalı.';
          break;
        case 'user-disabled':
          msg = 'Hesap devre dışı bırakılmış.';
          break;
        case 'invalid-email':
          msg = 'Geçersiz e‑posta adresi.';
          break;
        case 'too-many-requests':
          msg = 'Çok fazla deneme. Birkaç dakika sonra tekrar deneyin.';
          break;
        case 'operation-not-allowed':
          msg = 'Email/Password yöntemi devre dışı. Konsoldan etkinleştirin.';
          break;
        default:
          msg = '${e.code}: ${e.message ?? ''}';
      }
      setState(() => errorMessage = msg);
    } catch (e) {
      debugPrint('AUTH-DEBUG → signIn generic error: $e');
      if (!mounted) return;
      setState(() => errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> signInWithGoogle() async {
    if (!mounted) return;
    setState(() {
      errorMessage = null;
      isLoading = true;
    });
    try {
      if (kIsWeb) {
        final provider = GoogleAuthProvider()..addScope('email');
        await FirebaseAuth.instance.signInWithPopup(provider);
      } else {
        const webClientId =
            '203681734094-7p5toakjtofa1jmermd6jqkaj7cetq0c.apps.googleusercontent.com';

        final googleSignIn = GoogleSignIn(
          scopes: const ['email'],
          serverClientId: webClientId,
        );

        await googleSignIn.disconnect().catchError((_) {});
        await googleSignIn.signOut();

        final GoogleSignInAccount? user = await googleSignIn.signIn();
        if (user == null) {
          if (mounted) {
            setState(() => errorMessage = 'Google ile giriş iptal edildi.');
          }
          return;
        }

        final auth = await user.authentication;

        debugPrint(
            'AUTH-DEBUG → GoogleSignIn tokens: idToken null=${auth.idToken == null}, accessToken null=${auth.accessToken == null}');

        if (auth.idToken == null && auth.accessToken == null) {
          if (mounted) {
            setState(() => errorMessage = 'Google kimlik bilgisi alınamadı.');
          }
          return;
        }

        final cred = GoogleAuthProvider.credential(
          idToken: auth.idToken,
          accessToken: auth.accessToken,
        );
        await FirebaseAuth.instance.signInWithCredential(cred);
      }

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomePage()),
      );
    } on FirebaseAuthException catch (e) {
      debugPrint(
          'AUTH-DEBUG → Google sign-in exception: code=${e.code}, message=${e.message}');
      if (mounted) {
        setState(() {
          errorMessage = '${e.code}: ${e.message}';
        });
      }
    } catch (e) {
      debugPrint('AUTH-DEBUG → Google sign-in generic error: $e');
      if (mounted) {
        setState(() {
          errorMessage = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  void goToSignUp() {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 800),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const SignUpPage(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curvedAnimation = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curvedAnimation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.95, end: 1.0).animate(curvedAnimation),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Widget _animatedField({
    required TextEditingController controller,
    required String hint,
    required FocusNode focusNode,
    bool obscureText = false,
    VoidCallback? onToggleObscure,
  }) {
    final bool focused = focusNode.hasFocus;
    final borderColor = focused ? const Color(0xFF4FB9AE) : Colors.transparent;
    final shadowColor =
        focused ? const Color(0xFF4FB9AE).withOpacity(0.25) : Colors.black.withOpacity(0.06);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            blurRadius: focused ? 24 : 10,
            spreadRadius: focused ? 2 : 0,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        obscureText: obscureText,
        decoration: InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: Colors.white.withOpacity(0.9),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.white.withOpacity(0.6)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: borderColor, width: 1.6),
          ),
          suffixIcon: onToggleObscure == null
              ? null
              : IconButton(
                  onPressed: onToggleObscure,
                  splashRadius: 20,
                  icon: Icon(
                    obscureText ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                    color: focused ? const Color(0xFF4FB9AE) : Colors.black54,
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // İlk açılışta izin kontrolü bitene kadar bekle
    if (!_consentChecked) {
      return _withBackground(
        const Scaffold(
          backgroundColor: Colors.transparent,
          body: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    // İzin henüz verilmediyse, önce slaytları göster; bittiğinde onay sayfasına geç
    if (!_consentAccepted && !_showConsentScreen) {
      return _withBackground(
        Scaffold(
          backgroundColor: Colors.transparent,
          body: WelcomeSlideScreen(
            onAccept: () {
              if (!mounted) return;
              setState(() {
                _showConsentScreen = true;
              });
            },
          ),
        ),
      );
    }

    if (!_consentAccepted && _showConsentScreen) {
      return _withBackground(
        Scaffold(
          backgroundColor: Colors.transparent,
          body: WelcomeConsentScreen(onAccept: _acceptConsent),
        ),
      );
    }

    // Geri kalan: login/ana sayfa
    return _withBackground(
      Scaffold(
        backgroundColor: Colors.transparent, // Arkaplan her zaman gradient
        body: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 100),
                Container(
                  padding: const EdgeInsets.all(32),
                  margin: const EdgeInsets.symmetric(horizontal: 32),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Başlık animasyonu
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * 8),
                            child: child,
                          ),
                        ),
                        child: const Text(
                          'VindBox',
                          style: TextStyle(
                            color: Colors.blueAccent,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Logo
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.92, end: 1.0),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOutBack,
                        builder: (context, value, child) {
                          return Transform.scale(scale: value, child: child);
                        },
                        child: Image.asset(
                          'assets/logo.png',
                          height: 140,
                          width: 140,
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Email alanı
                      _animatedField(
                        controller: emailController,
                        hint: 'Email',
                        focusNode: _emailFocus,
                      ),
                      const SizedBox(height: 16),

                      // Şifre alanı
                      _animatedField(
                        controller: passwordController,
                        hint: 'Şifre',
                        focusNode: _passwordFocus,
                        obscureText: _obscure,
                        onToggleObscure: () => setState(() => _obscure = !_obscure),
                      ),
                      const SizedBox(height: 24),

                      // Giriş yap
                      _AnimatedPrimaryButton(
                        isLoading: isLoading,
                        label: 'Giriş Yap',
                        onPressed: isLoading ? null : signInWithEmail,
                      ),

                      const SizedBox(height: 16),

                      // Hata mesajı
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        child: (errorMessage != null && errorMessage!.isNotEmpty)
                            ? Padding(
                                padding: const EdgeInsets.only(top: 16.0),
                                child: Text(
                                  errorMessage!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),

                      const SizedBox(height: 15),

                      // Şifremi Unuttum
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const ForgotPasswordPage()),
                          );
                        },
                        child: const Text(
                          'Şifremi Unuttum?',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            shadows: [
                              Shadow(
                                color: Colors.black26,
                                offset: Offset(0, 1),
                                blurRadius: 2,
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Kayıt Ol
                      TextButton(
                        onPressed: goToSignUp,
                        child: const Text(
                          "Üyeliğim yok, Kayıt Ol",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            shadows: [
                              Shadow(
                                color: Colors.black26,
                                offset: Offset(0, 1),
                                blurRadius: 2,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Basıldığında ölçeklenen sarmalayıcı (ikincil butonlar için)
class _AnimatedScaleButton extends StatefulWidget {
  final Widget child;
  final double scaleOnPress;

  const _AnimatedScaleButton({
    required this.child,
    this.scaleOnPress = 0.98,
  });

  @override
  State<_AnimatedScaleButton> createState() => _AnimatedScaleButtonState();
}

class _AnimatedScaleButtonState extends State<_AnimatedScaleButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.scaleOnPress : 1.0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Akışkan degrade arka planlı, basıldığında scale yapan ve
/// yüklenirken içerik değişen birincil buton
class _AnimatedPrimaryButton extends StatefulWidget {
  final bool isLoading;
  final String label;
  final VoidCallback? onPressed;

  const _AnimatedPrimaryButton({
    required this.isLoading,
    required this.label,
    required this.onPressed,
  });

  @override
  State<_AnimatedPrimaryButton> createState() => _AnimatedPrimaryButtonState();
}

class _AnimatedPrimaryButtonState extends State<_AnimatedPrimaryButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (widget.isLoading || widget.onPressed == null) return;
    widget.onPressed!.call();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        _handleTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: (_pressed || widget.isLoading) ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: widget.onPressed == null ? 0.6 : 1.0,
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final midStop = 0.3 + 0.4 * _ctrl.value;

              return Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: [0.0, midStop, 1.0],
                    colors: const [
                      Color(0xFF6DC8FF),
                      Color(0xFF73A1F9),
                      Color(0xFFA8EDDC),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF73A1F9).withOpacity(0.35),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: widget.isLoading
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : Text(
                            widget.label,
                            key: const ValueKey('label'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              letterSpacing: 0.2,
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}