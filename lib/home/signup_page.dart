import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class SignUpPage extends StatefulWidget {
  const SignUpPage({Key? key}) : super(key: key);

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  final usernameController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final phoneController = TextEditingController();
  final tcController = TextEditingController();

  final usernameFocus = FocusNode();
  final emailFocus = FocusNode();
  final passwordFocus = FocusNode();
  final phoneFocus = FocusNode();
  final tcFocus = FocusNode();

  final innerScrollController = ScrollController();

  final usernameKey = GlobalKey();
  final emailKey = GlobalKey();
  final passwordKey = GlobalKey();
  final phoneKey = GlobalKey();
  final tcKey = GlobalKey();

  String? errorMessage;
  bool isLoading = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    usernameFocus.addListener(() {
      if (usernameFocus.hasFocus) scrollToField(usernameKey);
      setState(() {}); // animasyonlu alan için
    });
    emailFocus.addListener(() {
      if (emailFocus.hasFocus) scrollToField(emailKey);
      setState(() {});
    });
    passwordFocus.addListener(() {
      if (passwordFocus.hasFocus) scrollToField(passwordKey);
      setState(() {});
    });
    phoneFocus.addListener(() {
      if (phoneFocus.hasFocus) scrollToField(phoneKey);
      setState(() {});
    });
    tcFocus.addListener(() {
      if (tcFocus.hasFocus) scrollToField(tcKey);
      setState(() {});
    });
  }

  @override
  void dispose() {
    usernameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    phoneController.dispose();
    tcController.dispose();
    usernameFocus.dispose();
    emailFocus.dispose();
    passwordFocus.dispose();
    phoneFocus.dispose();
    tcFocus.dispose();
    innerScrollController.dispose();
    super.dispose();
  }

  Future<void> signUp() async {
    setState(() {
      errorMessage = null;
      isLoading = true;
    });

    try {
      // Username validation: required and max 9 chars
      final rawUsername = usernameController.text.trim();
      if (rawUsername.isEmpty) {
        final msg = 'Kullanıcı adı boş olamaz.';
        setState(() {
          errorMessage = msg;
          isLoading = false;
        });
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        return;
      }
      if (rawUsername.length > 9) {
        final msg = 'Kullanıcı adı en fazla 9 karakter olabilir.';
        setState(() {
          errorMessage = msg;
          isLoading = false;
        });
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        return;
      }

      // Normalized phone (keep + and digits only)
      final rawPhone = phoneController.text.trim();
      final normalizedPhone = rawPhone.isEmpty
          ? ''
          : rawPhone.replaceAll(RegExp(r'[^0-9+]'), '');

      // Eğer telefon girildiyse, aynı telefon numarasıyla daha önce kayıt yapılmış mı kontrol et
      if (normalizedPhone.isNotEmpty) {
        final q = await FirebaseFirestore.instance
            .collection('users')
            .where('phone', isEqualTo: normalizedPhone)
            .limit(1)
            .get();

        if (q.docs.isNotEmpty) {
          // Aynı telefon zaten kayıtlı -> hata göster ve dur
          final msg = 'Bu telefon numarası zaten kayıtlı!';
          setState(() {
            errorMessage = msg;
            isLoading = false;
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
          }
          return;
        }
      }

      final userCredential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: emailController.text.trim(),
        password: passwordController.text,
      );

      await FirebaseFirestore.instance.collection('users').doc(userCredential.user!.uid).set({
        'userId': userCredential.user!.uid,
        'username': rawUsername, // Kullanıcı adı eklendi (validated)
        'email': emailController.text.trim(),
        'phone': normalizedPhone, // normalize edilmiş telefon kaydedildi
        'tc': tcController.text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
        'user_money': 3.0, // eklendi: başlangıç GB / bakiye

      });

      if (!mounted) return;
      Navigator.of(context).pop();
    } on FirebaseAuthException catch (e) {
      setState(() {
        errorMessage = e.message;
      });
    } catch (e) {
      setState(() {
        errorMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  void scrollToField(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
          alignment: 0.1,
        );
      }
    });
  }

  // LOGIN sayfasındakiyle aynı tarz animasyonlu input
  Widget _animatedField({
    required TextEditingController controller,
    required String hint,
    required FocusNode focusNode,
    Key? fieldKey,
    bool obscureText = false,
    VoidCallback? onToggleObscure,
    TextInputType? keyboardType,
    int? maxLength, // added: allow passing maxLength
  }) {
    final focused = focusNode.hasFocus;
    final borderColor = focused ? const Color(0xFF4FB9AE) : Colors.transparent;
    final shadowColor = focused
        ? const Color(0xFF4FB9AE).withOpacity(0.25)
        : Colors.black.withOpacity(0.06);

    return Container(
      key: fieldKey,
      constraints: const BoxConstraints(maxWidth: 260),
      child: AnimatedContainer(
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
          keyboardType: keyboardType,
          maxLength: maxLength, // enforce max length in the field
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
            // hide default counter when maxLength provided to keep UI clean
            counterText: maxLength != null ? '' : null,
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
          onTap: () => scrollToField(fieldKey as GlobalKey),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // login sayfasıyla aynı soft pastel degrade arka plan
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: const BoxDecoration(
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

          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.10), // login ile aynı cam hissi
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SingleChildScrollView(
                  controller: innerScrollController,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Logo'ya hafif giriş animasyonu (login ile aynı)
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * 8), // 8px yukarı kayarak yerleşsin
                            child: child,
                          ),
                        ),
                        child: const Text(
                          'vindbox',
                          style: TextStyle(
                            color: Colors.blueAccent,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.92, end: 1.0),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOutBack,
                        builder: (context, value, child) => Transform.scale(scale: value, child: child),
                        child: Image.asset(
                          'assets/logo.png',
                          height: 140,
                          width: 140,
                        ),
                      ),

                      const SizedBox(height: 20),

                      _animatedField(
                        controller: usernameController,
                        hint: 'Kullanıcı Adı',
                        focusNode: usernameFocus,
                        fieldKey: usernameKey,
                        keyboardType: TextInputType.text,
                        maxLength: 9, // enforce max 9 characters in the field
                      ),
                      const SizedBox(height: 12),

                      _animatedField(
                        controller: emailController,
                        hint: 'Email',
                        focusNode: emailFocus,
                        fieldKey: emailKey,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 12),

                      _animatedField(
                        controller: passwordController,
                        hint: 'Şifre',
                        focusNode: passwordFocus,
                        fieldKey: passwordKey,
                        obscureText: _obscure,
                        onToggleObscure: () => setState(() => _obscure = !_obscure),
                      ),
                      const SizedBox(height: 12),

                      _animatedField(
                        controller: phoneController,
                        hint: 'Telefon Numarası',
                        focusNode: phoneFocus,
                        fieldKey: phoneKey,
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 12),

                      _animatedField(
                        controller: tcController,
                        hint: 'TC Kimlik Numarası',
                        focusNode: tcFocus,
                        fieldKey: tcKey,
                        keyboardType: TextInputType.number,
                      ),

                      const SizedBox(height: 18),

                      _AnimatedPrimaryButton(
                        isLoading: isLoading,
                        label: 'Kayıt Ol',
                        onPressed: isLoading ? null : signUp,
                      ),

                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        child: (errorMessage != null && errorMessage!.isNotEmpty)
                            ? Padding(
                                padding: const EdgeInsets.only(top: 12.0),
                                child: Text(
                                  errorMessage!,
                                  style: const TextStyle(color: Colors.red, fontSize: 13),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),

                      const SizedBox(height: 10),

                      _AnimatedScaleButton(
                        scaleOnPress: 0.97,
                        child: TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text(
                            "Geri Dön",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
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

/// Login sayfasıyla aynı: akışkan degrade arka planlı,
/// basıldığında scale yapan ve yüklenirken içerik değişen birincil buton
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
              final midStop = 0.3 + 0.4 * _ctrl.value; // 0.3..0.7 arası akış

              return Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: [0.0, midStop, 1.0],
                    colors: const [
                      Color(0xFF6DC8FF), // mavi
                      Color(0xFF73A1F9), // morumsu mavi
                      Color(0xFFA8EDDC), // mint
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
                            key: ValueKey('loader'),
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