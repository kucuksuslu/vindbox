// (updated) HomePage with smaller AppBar for a more compact top area
import 'dart:convert';
import 'dart:io' show File;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // Clipboard için
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart'; // <-- added
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'homepage.dart';
import 'neon_snake_border.dart';
import '../pages/main_page.dart';
import '../pages/storage_page.dart';
import '../pages/app_page.dart';
import '../pages/settings_page.dart';
import '../pages/contacts_page.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../pages/password_prompt.dart'; // adjust path as needed
import 'dart:async'; // StreamSubscription için gerekli!

class AppPalette {
  static const red100 = Color(0xFFFFCDD2);
  static const red400 = Color(0xFFEF5350);
  static const red600 = Color(0xFFE53935);
  static const grey200 = Color(0xFFEEEEEE);
  static const grey300 = Color(0xFFE0E0E0);
  static const grey400 = Color(0xFFBDBDBD);
  static const grey600 = Color(0xFF757575);
  static const accentBlue = Color(0xFF3387F5);
  static const shimmerBase = grey300;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const String cloudName = "ddee2vtaf";
  static const String unsignedPreset = "bariscel3";

  int _selectedIndex = 0;
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  void initializeNotifications() {
    const AndroidInitializationSettings initializationSettingsAndroid = AndroidInitializationSettings('notlogo');
    final InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      // iOS ekleyebilirsin
    );
    flutterLocalNotificationsPlugin.initialize(initializationSettings);
  }

  // Bildirim Göster
  void showLocalNotification(String title, String body) {
    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails('default_channel', 'Genel', importance: Importance.max, priority: Priority.high);
    const NotificationDetails platformChannelSpecifics = NotificationDetails(android: androidPlatformChannelSpecifics);
    flutterLocalNotificationsPlugin.show(0, title, body, platformChannelSpecifics);
  }

  final List<Widget> _pages = const [
    MainPage(),
    StoragePage(),
    ContactsPage(),
    AppPage(),
    SettingsPage(),
  ];

  final List<String> _titles = const [
    "Ana Sayfa",
    "Depolama",
    "Rehber",
    "Güvenli Alan",
    "Ayarlar",
  ];

  String? _userId;
  String? _displayName;
  String? _photoUrl;
  String? _username;
  String? _email;
  bool _loadingUser = true;
  String? _userLoadError;

  bool _uploadingPhoto = false;
  String? _uploadError;

  late final Stream<User?> _authStream;
  StreamSubscription<String?>? _tokenRefreshSub; // to cancel on dispose

  @override
  void initState() {
    super.initState();

    // Listen auth changes
    _authStream = FirebaseAuth.instance.authStateChanges();
    _authStream.listen((u) {
      if (u != null) {
        debugPrint("[AUTH STREAM] User changed -> uid=${u.uid}");
        _loadCurrentUser(forceReloadAuth: false);
        // EKLENDİ: user_money alanı ekle
      } else {
        debugPrint("[AUTH STREAM] User signed out");
        setState(() {
          _userId = null;
          _displayName = null;
          _photoUrl = null;
          _username = null;
          _email = null;
        });
      }
    });

    // Listen token refresh globally and update user's doc when it changes
    _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
      try {
        final current = FirebaseAuth.instance.currentUser;
        if (current != null && newToken != null && newToken.isNotEmpty) {
          await FirebaseFirestore.instance.collection('users').doc(current.uid).set({
            'fcmToken': newToken,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          debugPrint("[FCM] onTokenRefresh: saved new token for uid=${current.uid}");
        } else {
          debugPrint("[FCM] onTokenRefresh: no current user or empty token");
        }
      } catch (e, st) {
        debugPrint("[FCM][ERROR] saving refreshed token: $e\n$st");
      }
    }, onError: (e) {
      debugPrint("[FCM][ERROR] onTokenRefresh stream error: $e");
    });

    // Optionally handle incoming foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final title = message.notification?.title ?? "Bildirim";
      final body = message.notification?.body ?? "";
      showLocalNotification(title, body); // yukarıda sistem bildirimi açılır!
    });

    _loadCurrentUser();
  }

   

  @override
  void dispose() {
    _tokenRefreshSub?.cancel();
    super.dispose();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> _createInitialUserDoc(User au) async {
    final ref = FirebaseFirestore.instance.collection('users').doc(au.uid);
    final now = FieldValue.serverTimestamp();
    await ref.set({
      'userId': au.uid,
      'displayName': au.displayName,
      'photoUrl': null,
      'createdAt': now,
      'updatedAt': now,
      'email': au.email,
      'username': null,
      'user_money': 3, // Kayıt ilk oluşuyorsa user_money eklensin!
    }, SetOptions(merge: true));
    debugPrint("[USER] Created new doc for uid=${au.uid}");
    return await ref.get();
  }

  // Save current FCM token to user's Firestore doc (merge=true)
  Future<void> _saveFcmTokenToUserDoc(String uid) async {
    try {
      // Request permission on iOS (harmless on Android)
      try {
        await FirebaseMessaging.instance.requestPermission();
      } catch (_) {}

      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'fcmToken': token,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        debugPrint("[FCM] Token kaydedildi: $token for uid=$uid");
      } else {
        debugPrint("[FCM] Token alınamadı (null/empty) for uid=$uid");
      }
    } catch (e, st) {
      debugPrint("[FCM][ERROR] _saveFcmTokenToUserDoc: $e\n$st");
    }
  }

  Future<void> _loadCurrentUser({bool forceReloadAuth = true}) async {
    setState(() {
      _loadingUser = true;
      _userLoadError = null;
    });

    try {
      if (forceReloadAuth) {
        await FirebaseAuth.instance.currentUser?.reload();
      }
      final authUser = FirebaseAuth.instance.currentUser;
      if (authUser == null) {
        setState(() {
          _userLoadError = "Oturum bulunamadı";
          _loadingUser = false;
        });
        return;
      }

      debugPrint("========== LOAD USER START ==========");
      debugPrint("AUTH UID=${authUser.uid}");
      debugPrint("AUTH USER EMAIL=${authUser.email}");
      for (final p in authUser.providerData) {
        debugPrint("PROVIDER id=${p.providerId} email=${p.email} displayName=${p.displayName} pUID=${p.uid}");
      }

      final usersCol = FirebaseFirestore.instance.collection('users');
      final directRef = usersCol.doc(authUser.uid);
      DocumentSnapshot<Map<String, dynamic>>? snap = await directRef.get();

      if (!snap.exists) {
        final q = await usersCol.where('userId', isEqualTo: authUser.uid).limit(1).get();
        if (q.docs.isNotEmpty) {
          snap = q.docs.first;
          debugPrint("[USER] Found by userId field fallback docId=${snap.id}");
        } else {
          snap = await _createInitialUserDoc(authUser);
        }
      } else {
        debugPrint("[USER] Found direct docId=${snap.id}");
      }

      Map<String, dynamic> data = snap.data() ?? {};
      debugPrint("[USER] DOC BEFORE PATCH: $data");

      // Field name varyasyonları
      final possibleEmailKeys = ['email', 'Email', 'EMAIL', 'eMail'];
      String? docEmail;
      for (final k in possibleEmailKeys) {
        final v = data[k];
        if (v is String && v.trim().isNotEmpty) {
          docEmail = v.trim();
          if (k != 'email') {
            await directRef.set({'email': docEmail}, SetOptions(merge: true));
            debugPrint("[USER] Normalized email key $k -> email");
          }
          break;
        }
      }

      final authEmail = authUser.email;
      final providerEmails = authUser.providerData
          .map((p) => p.email)
          .whereType<String>()
          .where((e) => e.trim().isNotEmpty)
          .toList();

      debugPrint("providerEmails=$providerEmails");

      String? resolvedEmail = docEmail ?? authEmail ?? (providerEmails.isNotEmpty ? providerEmails.first : null);
      bool wrote = false;

      if (docEmail == null && resolvedEmail != null) {
        await directRef.set({'email': resolvedEmail, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
        wrote = true;
        debugPrint("[USER] Email field patched with $resolvedEmail");
      }

      if (wrote) {
        final refreshed = await directRef.get();
        data = refreshed.data() ?? data;
      }

      final displayNameCandidate =
          (data['username'] as String?) ??
          authUser.displayName ??
          resolvedEmail ??
          authUser.uid;

      final resolvedPhoto = data['photoUrl'] as String?;
      final resolvedUsername = data['username'] as String?;

      debugPrint("RESOLVED displayName=$displayNameCandidate");
      debugPrint("RESOLVED email=$resolvedEmail");
      debugPrint("RESOLVED photoUrl=$resolvedPhoto");
      debugPrint("RESOLVED username=$resolvedUsername");
      debugPrint("========== LOAD USER END ==========");

      // Save FCM token for this user now (ensures token present in users doc)
      await _saveFcmTokenToUserDoc(authUser.uid);

      if (!mounted) return;
      setState(() {
        _userId = authUser.uid;
        _displayName = displayNameCandidate;
        _photoUrl = resolvedPhoto;
        _username = resolvedUsername;
        _email = resolvedEmail;
        _loadingUser = false;
      });
    } catch (e, st) {
      debugPrint("[USER][ERROR] $e\n$st");
      if (!mounted) return;
      setState(() {
        _userLoadError = "Kullanıcı alınırken hata: $e";
        _loadingUser = false;
      });
    }
  }

  Future<void> _pickAndUploadImage() async {
    setState(() {
      _uploadError = null;
    });
    try {
      final authUser = FirebaseAuth.instance.currentUser;
      if (authUser == null) {
        setState(() => _uploadError = "Önce oturum açın.");
        return;
      }

      final ref = FirebaseFirestore.instance.collection('users').doc(authUser.uid);
      if (!(await ref.get()).exists) {
        await _createInitialUserDoc(authUser);
      }

      final picker = ImagePicker();
      final XFile? picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        imageQuality: 82,
      );
      if (picked == null) return;

      setState(() => _uploadingPhoto = true);

      final uri = Uri.parse('https://api.cloudinary.com/v1_1/$cloudName/image/upload');
      final request = http.MultipartRequest('POST', uri)
        ..fields['upload_preset'] = unsignedPreset;

      if (kIsWeb) {
        final bytes = await picked.readAsBytes();
        request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: picked.name));
      } else {
        request.files.add(await http.MultipartFile.fromPath('file', picked.path));
      }

      final streamedResponse = await request.send();
      final status = streamedResponse.statusCode;
      final responseBody = await streamedResponse.stream.bytesToString();
      debugPrint("Cloudinary upload status=$status body=$responseBody");

      if (status != 200 && status != 201) {
        setState(() {
          _uploadError = "Yükleme hatası ($status): ${_extractErrorMessage(responseBody)}";
          _uploadingPhoto = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_uploadError ?? "Yükleme hatası")),
          );
        }
        return;
      }

      final jsonResp = json.decode(responseBody) as Map<String, dynamic>;
      final secureUrl = jsonResp['secure_url'] as String?;
      if (secureUrl == null) {
        setState(() {
          _uploadError = "Cloudinary yanıtında secure_url yok.";
          _uploadingPhoto = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Cloudinary yanıtında secure_url yok.")),
          );
        }
        return;
      }

      await ref.set({
        'photoUrl': secureUrl,
        'updatedAt': FieldValue.serverTimestamp(),
        'userId': authUser.uid,
        if (authUser.email != null) 'email': authUser.email,
      }, SetOptions(merge: true));

      setState(() {
        _photoUrl = secureUrl;
        _uploadingPhoto = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Profil fotoğrafı güncellendi.")),
        );
      }
    } catch (e, st) {
      debugPrint("upload error: $e\n$st");
      setState(() {
        _uploadError = "Yükleme sırasında hata: $e";
        _uploadingPhoto = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_uploadError ?? "Yükleme hatası")),
        );
      }
    }
  }

  String _extractErrorMessage(String raw) {
    try {
      final map = json.decode(raw);
      if (map is Map && map['error'] is Map && map['error']['message'] is String) {
        return map['error']['message'] as String;
      }
    } catch (_) {}
    return raw;
  }

  void _debugUserState() {
    debugPrint("===== DEBUG USER STATE =====");
    debugPrint("_userId=$_userId _displayName=$_displayName _email=$_email _photoUrl=$_photoUrl _username=$_username");
    debugPrint("_loadingUser=$_loadingUser _userLoadError=$_userLoadError _uploadError=$_uploadError");
    debugPrint("============================");
  }

  Future<void> _signOut() async {
    // Optionally remove stored fcmToken on sign out
    try {
      final current = FirebaseAuth.instance.currentUser;
      if (current != null) {
        await FirebaseFirestore.instance.collection('users').doc(current.uid).set({
          'fcmToken': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        debugPrint("[FCM] Removed token for uid=${current.uid} on signOut");
      }
    } catch (e, st) {
      debugPrint("[FCM][ERROR] removing token on signOut: $e\n$st");
    }

    await FirebaseAuth.instance.signOut();
    // Çıkış yaptıktan sonra WindHomePage'a yönlendir
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const WindHomePage()),
        (route) => false,
      );
    }
  }

  // Yeni: kullanıcı adını düzenleme modal bottom sheet ile (güvenli controller lifecycle)
  Future<void> _editUsername() async {
    final uid = _userId;
    if (uid == null) return;

    // show a dedicated StatefulWidget sheet that owns its controller
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return _UsernameEditSheet(
          initialValue: _username,
          uid: uid,
        );
      },
    );

    // result is new username or null
    if (result == null) return;
    if (!mounted) return;

    setState(() {
      _username = result;
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Kullanıcı adı güncellendi.")));
  }

  Future<void> showStylishAboutDialog(
    BuildContext context, {
    String title = 'Vindbox',
    String version = '1.0.0',
    String description = 'Kısa bir açıklama...',
  }) {
    // Local neon gradients so this widget is self-contained
    const LinearGradient neonGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF6121FF), Color(0xFFFD1DFF)],
    );
    const LinearGradient purpleGradient = LinearGradient(
      colors: [Color(0xFF8B5FF8), Color(0xFF6121FF)],
    );

    return showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              color: Colors.white,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top neon header
                  Container(
                    height: 96,
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: const BoxDecoration(
                      gradient: neonGradient,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0,6))],
                          ),
                          child: CircleAvatar(
                            backgroundColor: Colors.white,
                            child: Container(
                              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: neonGradient),
                              child: const CircleAvatar(
                                backgroundColor: Colors.white,
                                // use Icons.security which is broadly available
                                child: Icon(Icons.security, color: Color(0xFF4A00E0), size: 28),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              Text(
                                description,
                                style: TextStyle(color: Colors.white.withOpacity(0.92), fontSize: 13),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Text("v $version", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),

                  // Compact content area
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("Kısa Bilgi", style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        const Text(
                          "Vindbox; gizlilik, gizli dosya yönetimi ve uygulama kısıtlama özellikleri sunar. "
                          "Kolay yükleme, güvenli saklama ve zaman bazlı erişim kontrolü sağlar.",
                          style: TextStyle(color: Colors.black87),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _chip(purpleGradient, Icons.lock, "Gizli Dosyalar"),
                            _chip(neonGradient, Icons.timer, "Zaman Kısıtlaması"),
                            _chip(neonGradient, Icons.cloud_upload, "Bulut Yedekleme"),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  // Actions
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: version));
                              if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Versiyon kopyalandı")));
                            },
                            icon: const Icon(Icons.copy, color: Color(0xFF4A00E0)),
                            label: const Text("Versiyonu Kopyala", style: TextStyle(color: Color(0xFF4A00E0))),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFEEE8FF)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              backgroundColor: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4A00E0),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            child: Text("Kapat", style: TextStyle(color: Colors.white)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Small chip widget used inside the about dialog.
  /// Placed here so you won't get undefined reference errors.
  Widget _chip(Gradient gradient, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0,3))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: gradient),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // Reduced toolbar height for a more compact header
        toolbarHeight: 48, // <- reduced from 56 to 48
        elevation: 0,
        centerTitle: false,
        titleSpacing: 4, // tightened spacing
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/logo.png',
              height: 28, // <- reduced from 40 to 28 to make the top image smaller
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 8),
            Text(
              _titles[_selectedIndex],
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16, // slightly smaller font to match the compact header
                color: AppPalette.accentBlue,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: "Yenile",
            icon: const Icon(Icons.refresh, size: 18), // slightly smaller icon
            padding: const EdgeInsets.symmetric(horizontal: 6),
            onPressed: () {
              _debugUserState();
              _loadCurrentUser(forceReloadAuth: true);
            },
          ),

          // Compact PopupMenuButton (smaller avatar + tighter padding)
          PopupMenuButton<String>(
            tooltip: "Kullanıcı menüsü",
            offset: const Offset(0, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            color: Colors.white,
            elevation: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF6121FF), Color(0xFFFD1DFF)],
                ),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.10), blurRadius: 8, offset: Offset(0,4))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // smaller avatar for compact bar
                  Container(
                    width: 28, // reduced from 32
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(colors: [Color(0xFF34E89E), Color(0xFF00C29A)]),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.10), blurRadius: 4, offset: Offset(0,2))],
                    ),
                    child: const CircleAvatar(
                      backgroundColor: Colors.white,
                      radius: 12, // reduced radius
                      child: Icon(Icons.person, color: Color(0xFF4A00E0), size: 14), // smaller icon
                    ),
                  ),
                  const SizedBox(width: 8),
                  // username text (shorter)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: Text(
                      _displayName ?? "Kullanıcı",
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 18),
                ],
              ),
            ),
            onSelected: (val) async {
              switch (val) {
                case 'edit_username':
                  await _editUsername();
                  break;
                case 'copy_uid':
                  if (_userId != null) {
                    await Clipboard.setData(ClipboardData(text: _userId!));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("UID kopyalandı")));
                    }
                  }
                  break;
                case 'about':
                  await showStylishAboutDialog(context, title: "Vindbox", version: "1.0.0", description: "Tanıtım");
                  break;
                case 'sign_out':
                  await _signOut();
                  break;
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem<String>(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(colors: [Color(0xFF6121FF), Color(0xFFFD1DFF)]),
                            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.10), blurRadius: 6, offset: Offset(0,3))],
                          ),
                          child: const CircleAvatar(
                            radius: 18,
                            backgroundColor: Colors.white,
                            child: Icon(Icons.person, color: Color(0xFF4A00E0)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_displayName ?? "Kullanıcı Adı", style: const TextStyle(fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Text(_userId ?? "UID yok", style: const TextStyle(color: Colors.black54, fontSize: 12), overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem<String>(
                value: 'edit_username',
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(colors: [Color(0xFFFFA726), Color(0xFFFF7043)]),
                      ),
                      child: const Icon(Icons.edit, color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: 10),
                    const Text("Kullanıcı adını düzenle"),
                  ],
                ),
              ),
             
              PopupMenuItem<String>(
                value: 'about',
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(colors: [Color(0xFF8B5FF8), Color(0xFF6121FF)]),
                      ),
                      child: const Icon(Icons.info_outline, color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: 10),
                    const Text("Hakkında"),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem<String>(
                value: 'sign_out',
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFFF5A5F),
                        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.10), blurRadius: 6, offset: Offset(0,3))],
                      ),
                      child: const Icon(Icons.logout, color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: 10),
                    const Text("Çıkış yap", style: TextStyle(color: Color(0xFFD32F2F), fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(
        children: [
          // --- SADECE ARKAPLAN LOGO ---
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.49, // Solukluk için istediğin değeri gir (0.0 - 1.0 arası)
                child: Image.asset(
                  'assets/logo.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          // --- NORMAL İÇERİK ---
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: UserProfileCard(
                  loading: _loadingUser,
                  userLoadError: _userLoadError,
                  uploadingPhoto: _uploadingPhoto,
                  uploadError: _uploadError,
                  userId: _userId,
                  displayName: _displayName,
                  photoUrl: _photoUrl,
                  username: _username,
                  accentColor: AppPalette.accentBlue,
                  onChangePhoto: _pickAndUploadImage,
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: _selectedIndex,
                  children: _pages,
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  Widget _buildBottomNav() {
    final uid = _userId;
    final Stream<DocumentSnapshot<Map<String, dynamic>>> stream = (uid == null)
      ? const Stream<DocumentSnapshot<Map<String, dynamic>>>.empty()
      : FirebaseFirestore.instance.collection('contacts_backup').doc(uid).snapshots();

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        int contactsCount = 0;
        final data = snapshot.data?.data();
        if (data != null) {
          final list = data['contacts'];
          if (list is List) contactsCount = list.length;
        }

        // Define per-item accent colors: 1=pink, 2=purple, 3=orange, 4=blue, 5=green
        const Color pink = Color(0xFFFF4DA6);
        const Color purple = Color(0xFF8B5FF8);
        const Color orange = Color(0xFFFFA726);
        const Color blue = Color(0xFF3387F5);
        const Color green = Color(0xFF34C759);

        // Use icon + label items with framed icons and labels below icons
        return BottomNavigationBar(
          items: [
            BottomNavigationBarItem(
              icon: _FramedIcon(
                selected: _selectedIndex == 0,
                color: pink,
                child: const Icon(Icons.home_rounded, size: 20),
              ),
              label: 'Anasayfa',
              tooltip: 'Ana Sayfa',
            ),
            BottomNavigationBarItem(
              icon: _FramedIcon(
                selected: _selectedIndex == 1,
                color: orange,
                child: const Icon(Icons.folder_rounded, size: 20),
              ),
              label: 'Depolama',
              tooltip: 'Depolama',
            ),
            BottomNavigationBarItem(
              icon: _FramedIcon(
                selected: _selectedIndex == 2,
                color: green,
                child: _BadgeIcon(
                  icon: Icons.contacts_rounded,
                  count: contactsCount,
                  showWhenZero: false,
                ),
              ),
              label: 'Rehber',
              tooltip: 'Rehber',
            ),
            BottomNavigationBarItem(
              icon: _FramedIcon(
                selected: _selectedIndex == 3,
                color: purple,
                child: const Icon(Icons.apps_rounded, size: 20),
              ),
              label: 'Secret',
              tooltip: 'Secret',
            ),
            BottomNavigationBarItem(
              icon: _FramedIcon(
                selected: _selectedIndex == 4,
                color: blue,
                child: const Icon(Icons.settings_rounded, size: 20),
              ),
              label: 'Ayarlar',
              tooltip: 'Ayarlar',
            ),
          ],
          currentIndex: _selectedIndex,
          type: BottomNavigationBarType.fixed,
          // show labels under icons
          showSelectedLabels: true,
          showUnselectedLabels: true,
          selectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 12),
          // keep colors for ripple / semantics (we handle icon colors inside _FramedIcon)
          selectedItemColor: AppPalette.accentBlue,
          unselectedItemColor: Colors.black,
          onTap: (index) async {
            if (index == 3) { // AppPage index
              final authUser = FirebaseAuth.instance.currentUser;
              if (authUser == null) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Önce oturum açın.")));
                return;
              }
              final secretsRef = FirebaseFirestore.instance.collection('secrets').doc(authUser.uid);
              final snap = await secretsRef.get();
              final hasPassword = snap.exists && snap.data()?['password'] != null;

              bool success = false;
              await showDialog(
                context: context,
                barrierDismissible: false,
                builder: (ctx) => PasswordPrompt(
                  isSetting: !hasPassword,
                  onCancel: () => Navigator.of(ctx).pop(),
                  onSubmit: (password) async {
                    if (!hasPassword) {
                      await secretsRef.set({
                        'userId': authUser.uid,
                        'password': password
                      }, SetOptions(merge: true));
                      success = true;
                      Navigator.of(ctx).pop();
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Parola kaydedildi.")));
                    } else {
                      if (password == snap.data()?['password']) {
                        success = true;
                        Navigator.of(ctx).pop();
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Parola yanlış!")));
                      }
                    }
                  },
                ),
              );
              if (success) setState(() => _selectedIndex = index);
            } else {
              setState(() => _selectedIndex = index);
            }
          },
        );
      },
    );
  }
}

// Framed icon widget: draws a thin rounded rectangle/border around the child icon.
// Selected state highlights the border and lightly fills background.
// Now accepts a custom color so each nav item can have its own accent.
class _FramedIcon extends StatelessWidget {
  final Widget child;
  final bool selected;
  final double padding;
  final Color color;
  const _FramedIcon({
    required this.child,
    required this.selected,
    required this.color,
    this.padding = 8.0,
  });

  @override
  Widget build(BuildContext context) {
    // Always use the provided color for the border so every item shows its color.
    // When selected, make the border slightly thicker and add a subtle fill.
    final borderColor = color;
    final borderWidth = selected ? 1.8 : 1.0;
    final background = selected ? color.withOpacity(0.10) : Colors.transparent;
    // Icon color: slightly muted when not selected but still using the item color.
    final iconColor = selected ? color : color.withOpacity(0.72);

    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: IconTheme(
        data: IconThemeData(color: iconColor, size: 20),
        child: child,
      ),
    );
  }
}

// Basit rozet ikonu
class _BadgeIcon extends StatelessWidget {
  const _BadgeIcon({
    required this.icon,
    required this.count,
    this.showWhenZero = true,
  });

  final IconData icon;
  final int count;
  final bool showWhenZero;

  @override
  Widget build(BuildContext context) {
    final showBadge = count > 0 || (showWhenZero && count == 0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        if (showBadge)
          Positioned(
            right: -6,
            top: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: count > 0 ? Colors.redAccent : Colors.grey.shade400,
                borderRadius: BorderRadius.circular(10),
              ),
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              child: Text(
                count > 99 ? '99+' : '$count',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}

// Separate StatefulWidget for the sheet so controller lifecycle is tied to it.
class _UsernameEditSheet extends StatefulWidget {
  final String? initialValue;
  final String uid;
  const _UsernameEditSheet({required this.initialValue, required this.uid});

  @override
  State<_UsernameEditSheet> createState() => _UsernameEditSheetState();
}

class _UsernameEditSheetState extends State<_UsernameEditSheet> {
  late final TextEditingController _controller;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue ?? "");
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      setState(() => _errorText = "Kullanıcı adı boş olamaz.");
      return;
    }
    if (raw.length < 3) {
      setState(() => _errorText = "En az 3 karakter girin.");
      return;
    }
    if (raw.length > 30) {
      setState(() => _errorText = "Maksimum 30 karakter.");
      return;
    }
    final valid = RegExp(r'^[a-zA-Z0-9._-]+$');
    if (!valid.hasMatch(raw)) {
      setState(() => _errorText = "Sadece harfler, rakamlar, . _ - kullanılabilir.");
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      await FirebaseFirestore.instance.collection('users').doc(widget.uid).set({
        'username': raw,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) Navigator.of(context).pop(raw);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = "Kaydetme hatası: $e";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Use viewInsets to avoid keyboard overflow
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 12),
            const Text("Kullanıcı adını düzenle", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 30,
              decoration: InputDecoration(
                labelText: "Kullanıcı adı",
                border: const OutlineInputBorder(),
                counterText: "",
                hintText: "örn. baris33",
                errorText: _errorText,
              ),
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: const Text("İptal"),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPalette.accentBlue,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)) : const Text("Kaydet"),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class UserProfileCard extends StatelessWidget {
  const UserProfileCard({
    super.key,
    required this.loading,
    required this.userLoadError,
    required this.uploadingPhoto,
    required this.uploadError,
    required this.userId,
    required this.displayName,
    required this.photoUrl,
    required this.username,
    required this.accentColor,
    required this.onChangePhoto,
  });

  final bool loading;
  final String? userLoadError;
  final bool uploadingPhoto;
  final String? uploadError;
  final String? userId;
  final String? displayName;
  final String? photoUrl;
  final String? username;
  final Color accentColor;
  final VoidCallback onChangePhoto;

  @override
  Widget build(BuildContext context) {
    final usernameLabel = (username == null || username!.isEmpty) ? "(kullanıcı adı yok)" : username!;
    return Card(
      elevation: 2,
      shadowColor: Colors.black12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
        child: Row(
          children: [
            _buildAvatar(),
          
            Expanded(child: _buildInfo(usernameLabel)),
           
            _buildActionButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar() {
    if (loading) {
      return const CircleAvatar(
        radius: 30,
        backgroundColor: AppPalette.grey200,
        child: SizedBox(
          width: 10,
          height: 10,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (userLoadError != null) {
      return const CircleAvatar(
        radius: 30,
        backgroundColor: AppPalette.red100,
        child: Icon(Icons.error_outline, color: AppPalette.red600),
      );
    }
    return GestureDetector(
      onTap: uploadingPhoto ? null : onChangePhoto,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppPalette.grey300,
            backgroundImage: photoUrl != null ? NetworkImage(photoUrl!) : null,
            child: photoUrl == null
                ? const Icon(Icons.person, size: 34, color: AppPalette.grey600)
                : null,
          ),
          if (uploadingPhoto)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.45),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          if (!uploadingPhoto)
            Positioned(
              bottom: -4,
              right: -4,
              child: Container(
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                padding: const EdgeInsets.all(4),
                child: const Icon(Icons.edit, size: 14, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfo(String usernameLabel) {
    if (loading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          _ShimmerBox(width: 120),
          SizedBox(height: 6),
          _ShimmerBox(width: 160),
        ],
      );
    }
    if (userLoadError != null) {
      return Text(
        "Kullanıcı bilgisi alınamadı\n$userLoadError",
        style: const TextStyle(
          fontSize: 12,
          color: AppPalette.red400,
          height: 1.3,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          " $usernameLabel",
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
            color: AppPalette.accentBlue,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        if (uploadError != null) ...[
          const SizedBox(height: 6),
          Text(
            uploadError!,
            style: const TextStyle(
              fontSize: 11,
              color: AppPalette.red400,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

Widget _buildActionButton() {
  if (loading) return const SizedBox();

  final elevated = ElevatedButton.icon(
    onPressed: uploadingPhoto ? null : onChangePhoto,
    icon: Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: Colors.white, // circle background for the icon
        shape: BoxShape.circle,
        border: Border.all(color: accentColor, width: 1.2),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 4, offset: const Offset(0,2)),
        ],
      ),
      child: Icon(
        Icons.camera_alt_rounded,
        size: 14,
        color: accentColor,
      ),
    ),
    label: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0),
      child: Text(
        photoUrl == null ? "Yükle" : "Değiştir",
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    style: ElevatedButton.styleFrom(
      elevation: 0,
      backgroundColor: Colors.white, // button fill color
      foregroundColor: Colors.black,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(40),
        side: BorderSide(color: accentColor.withOpacity(0.95), width: 1.6),
      ),
    ),
  );

  // Wrap the button with NeonSnakeBorder. The border's cornerRadius should match the button's.
  return NeonSnakeBorder(
    colors: const [Color(0xFF34E89E), Color(0xFF00C29A)],
    strokeWidth: 3.0,
    cornerRadius: 40.0,
    headFraction: 0.14,
    segmentFraction: 0.06,
    headThickness: 6.0,
    duration: const Duration(seconds: 3),
    child: elevated,
  );
}
}

class _ShimmerBox extends StatelessWidget {
  const _ShimmerBox({required this.width});
  final double width;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 14,
      decoration: BoxDecoration(
        color: AppPalette.shimmerBase,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}