// Settings + Backup Gallery (updated)
// - Adds "Sil" action in the backup image sheet. Confirms with the user.
// - Calls native method channel 'deleteFromWasabi' and removes the item from the UI on success.
// - Handles admin/all listing keys (when file.name contains owner prefix).
// - Preserves existing download/upload behavior.
// - Adds direct "open" link (small button) and long-press to open presigned URL.

import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _changingPassword = false;
  List<Map<String, dynamic>> _contentCards = [];
  bool _loadingContent = false;

  PermissionStatus? _storagePermissionStatus;
  PermissionStatus? _contactsPermissionStatus;

  @override
  void initState() {
    super.initState();
    _fetchContentCards();
    _checkStoragePermission();
    _checkContactsPermission();
  }

  Future<bool> _androidTargetIsAtLeast33() async {
    try {
      final ver = Platform.operatingSystemVersion;
      if (ver.contains("SDK 33") || ver.contains("Android 13") || ver.contains("API 33")) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _fetchContentCards() async {
    setState(() => _loadingContent = true);
    try {
      final snapshot = await FirebaseFirestore.instance.collection('content').limit(2).get();
      final cards = snapshot.docs.map((d) => d.data()).toList();
      if (!mounted) return;
      setState(() {
        _contentCards = cards;
        _loadingContent = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _contentCards = [];
        _loadingContent = false;
      });
    }
  }

  Future<void> _requestStoragePermission() async {
    if (!Platform.isAndroid) {
      setState(() => _storagePermissionStatus = PermissionStatus.granted);
      return;
    }
    PermissionStatus status = PermissionStatus.denied;
    try {
      if (await _androidTargetIsAtLeast33()) {
        status = await Permission.photos.request();
      } else {
        var result = await Permission.storage.request();
        status = result;
        if (!status.isGranted && await Permission.manageExternalStorage.isDenied) {
          final manageResult = await Permission.manageExternalStorage.request();
          status = manageResult;
        }
      }
    } catch (_) {
      status = PermissionStatus.denied;
    }
    if (!mounted) return;
    setState(() => _storagePermissionStatus = status);
    if (status.isPermanentlyDenied) _showOpenSettingsDialog();
  }

  Future<void> _checkStoragePermission() async {
    PermissionStatus status = PermissionStatus.denied;
    try {
      if (await Permission.photos.isGranted) {
        status = PermissionStatus.granted;
      } else if (await Permission.storage.isGranted) {
        status = PermissionStatus.granted;
      } else if (await Permission.manageExternalStorage.isGranted) {
        status = PermissionStatus.granted;
      } else {
        status = await Permission.storage.status;
        if (!status.isGranted) {
          final photosStatus = await Permission.photos.status;
          if (photosStatus.isGranted) status = photosStatus;
          final manageStatus = await Permission.manageExternalStorage.status;
          if (manageStatus.isGranted) status = manageStatus;
        }
      }
    } catch (_) {
      status = PermissionStatus.denied;
    }
    if (!mounted) return;
    setState(() => _storagePermissionStatus = status);
  }

  Future<void> _requestContactsPermission() async {
    PermissionStatus status = PermissionStatus.denied;
    try {
      status = await Permission.contacts.request();
    } catch (_) {
      status = PermissionStatus.denied;
    }
    if (!mounted) return;
    setState(() => _contactsPermissionStatus = status);
    if (status.isPermanentlyDenied) _showOpenSettingsDialog();
  }

  Future<void> _checkContactsPermission() async {
    PermissionStatus status = PermissionStatus.denied;
    try {
      status = await Permission.contacts.status;
    } catch (_) {
      status = PermissionStatus.denied;
    }
    if (!mounted) return;
    setState(() => _contactsPermissionStatus = status);
  }

  void _showOpenSettingsDialog() {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("İzin gerekli"),
        content: const Text(
          "Uygulamanın fotoğraflara/medyaya veya rehbere erişebilmesi için izin vermeniz gerekiyor. Ayarlara gidip izinleri açabilirsiniz.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text("Kapat")),
          TextButton(
            onPressed: () {
              openAppSettings();
              Navigator.of(ctx).pop();
            },
            child: const Text("Ayarlar'a git"),
          ),
        ],
      ),
    );
  }

  String _storagePermissionLabel() {
    final s = _storagePermissionStatus;
    if (s == null) return "İzin durumu bilinmiyor";
    if (s.isGranted) return "İzin verildi";
    if (s.isDenied) return "İzin reddedildi";
    if (s.isPermanentlyDenied) return "İzin kalıcı olarak reddedildi (Ayarlar gerekli)";
    if (s.isRestricted) return "İzin kısıtlı";
    if (s.isLimited) return "İzin sınırlı";
    return "Bilinmeyen durum";
  }

  Color _storagePermissionColor() {
    final s = _storagePermissionStatus;
    if (s == null) return Colors.grey;
    if (s.isGranted) return Colors.green;
    if (s.isPermanentlyDenied) return Colors.red;
    if (s.isDenied) return Colors.orange;
    return Colors.grey;
  }

  String _contactsPermissionLabel() {
    final s = _contactsPermissionStatus;
    if (s == null) return "İzin durumu bilinmiyor";
    if (s.isGranted) return "İzin verildi";
    if (s.isDenied) return "İzin reddedildi";
    if (s.isPermanentlyDenied) return "İzin kalıcı olarak reddedildi (Ayarlar gerekli)";
    if (s.isRestricted) return "İzin kısıtlı";
    if (s.isLimited) return "İzin sınırlı";
    return "Bilinmeyen durum";
  }

  Color _contactsPermissionColor() {
    final s = _contactsPermissionStatus;
    if (s == null) return Colors.grey;
    if (s.isGranted) return Colors.green;
    if (s.isPermanentlyDenied) return Colors.red;
    if (s.isDenied) return Colors.orange;
    return Colors.grey;
  }

  Future<void> _openBackupGallery(BuildContext context) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => BackupGalleryPage(userId: user.uid)),
    );
  }

  Future<void> _startPasswordChangeFlow() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kullanıcı oturumu bulunamadı.')));
      return;
    }
    final hasPasswordProvider = user.providerData.any((p) => p.providerId == 'password');
    if (!hasPasswordProvider || user.email == null) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Şifre değiştirilemiyor'),
          content: const Text('Hesabınız e-posta/şifre ile oturum açmadığı için burada şifre değişikliği yapamazsınız.'),
          actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Tamam'))],
        ),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _changingPassword = true);

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PasswordChangeDialog(email: user.email!),
    );

    if (!mounted) return;
    setState(() => _changingPassword = false);

    if (result == true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Şifre başarıyla değiştirildi.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    const accentBlue = Color(0xFF3387F5);
    const textDark = Color(0xFF1A2340);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Card(
                  color: _storagePermissionStatus?.isGranted == true ? Colors.green.shade50 : Colors.orange.shade50,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(_storagePermissionStatus?.isGranted == true ? Icons.check_circle : Icons.lock_outline, color: _storagePermissionColor()),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text("Medya/Depolama izni: ${_storagePermissionLabel()}", style: TextStyle(color: textDark.withOpacity(0.85))),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed: _requestStoragePermission,
                              style: ElevatedButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: accentBlue,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                              ),
                              child: const Text("İzin Ver"),
                            ),
                            const SizedBox(width: 6),
                            TextButton(onPressed: openAppSettings, child: const Text("Ayarlar")),
                          ],
                        ),
                        if (_storagePermissionStatus?.isGranted != true)
                          ElevatedButton.icon(
                            icon: const Icon(Icons.lock_open_rounded),
                            label: const Text("İzinleri Aç (Ayarlar)"),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.shade700,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                              minimumSize: const Size.fromHeight(48),
                            ),
                            onPressed: openAppSettings,
                          ),
                        if (_storagePermissionStatus?.isPermanentlyDenied ?? false)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              "Depolama veya fotoğraf izni kalıcı olarak reddedildi. Ayarlardan açmanız gerekir.",
                              style: TextStyle(color: Colors.red.shade600, fontWeight: FontWeight.w500),
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                Card(
                  color: _contactsPermissionStatus?.isGranted == true ? Colors.green.shade50 : Colors.orange.shade50,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(_contactsPermissionStatus?.isGranted == true ? Icons.contacts : Icons.contacts_outlined, color: _contactsPermissionColor()),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text("Rehber izni: ${_contactsPermissionLabel()}", style: TextStyle(color: textDark.withOpacity(0.85))),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed: _requestContactsPermission,
                              style: ElevatedButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: accentBlue,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                              ),
                              child: const Text("İzin Ver"),
                            ),
                            const SizedBox(width: 6),
                            TextButton(onPressed: openAppSettings, child: const Text("Ayarlar")),
                          ],
                        ),
                        if (_contactsPermissionStatus?.isPermanentlyDenied ?? false)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              "Rehber izni kalıcı olarak reddedildi. Ayarlardan açmanız gerekir.",
                              style: TextStyle(color: Colors.red.shade600, fontWeight: FontWeight.w500),
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                _HomeActionButton(
                  color: accentBlue,
                  icon: Icons.backup_rounded,
                  label: "Yedeklenenleri Görüntüle",
                  onPressed: () => _openBackupGallery(context),
                ),
                const SizedBox(height: 8),
                _HomeActionButton(
                  color: Colors.orange.shade600,
                  icon: _changingPassword ? Icons.hourglass_bottom : Icons.lock_reset_rounded,
                  label: _changingPassword ? "İşlem..." : "Şifre Değiştir",
                  loading: _changingPassword,
                  onPressed: _changingPassword ? null : _startPasswordChangeFlow,
                ),
                const SizedBox(height: 12),

                if (_loadingContent)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24.0),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  ..._contentCards.asMap().entries.map((e) => _ContentCardWidget(card: e.value, isLast: e.key == _contentCards.length - 1)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/* ---------- PasswordChangeDialog ---------- */

class PasswordChangeDialog extends StatefulWidget {
  final String email;
  const PasswordChangeDialog({super.key, required this.email});
  @override
  State<PasswordChangeDialog> createState() => _PasswordChangeDialogState();
}

class _PasswordChangeDialogState extends State<PasswordChangeDialog> {
  final TextEditingController _currentController = TextEditingController();
  final TextEditingController _newController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  String? _errorText;
  bool _loading = false;
  bool _sendingReset = false;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _sendPasswordResetEmail() async {
    if (!mounted) return;
    setState(() {
      _sendingReset = true;
      _errorText = null;
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: widget.email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Şifre sıfırlama e-postası gönderildi.')));
      Navigator.of(context).pop(false);
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _errorText = e.message ?? 'Şifre sıfırlama hatası.');
    } catch (e) {
      if (mounted) setState(() => _errorText = 'Beklenmeyen hata: $e');
    } finally {
      if (mounted) setState(() => _sendingReset = false);
    }
  }

  Future<void> _submit() async {
    final current = _currentController.text.trim();
    final newPass = _newController.text.trim();
    final confirm = _confirmController.text.trim();

    if (!mounted) return;
    setState(() => _errorText = null);

    if (current.isEmpty || newPass.isEmpty || confirm.isEmpty) {
      setState(() => _errorText = 'Lütfen tüm alanları doldurun.');
      return;
    }
    if (newPass.length < 6) {
      setState(() => _errorText = 'Yeni şifre en az 6 karakter olmalı.');
      return;
    }
    if (newPass != confirm) {
      setState(() => _errorText = 'Yeni şifre ve onayı eşleşmiyor.');
      return;
    }

    setState(() => _loading = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() => _errorText = 'Kullanıcı oturumu bulunamadı.');
        return;
      }
      final cred = EmailAuthProvider.credential(email: widget.email, password: current);
      await user.reauthenticateWithCredential(cred);
      await user.updatePassword(newPass);
      await user.reload();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FirebaseAuthException catch (e) {
      String msg = 'Bir hata oluştu. Tekrar deneyin.';
      switch (e.code) {
        case 'wrong-password':
          msg = 'Mevcut şifre yanlış.';
          break;
        case 'weak-password':
          msg = 'Yeni şifre çok zayıf.';
          break;
        case 'requires-recent-login':
          msg = 'Güvenlik nedeniyle tekrar oturum açmanız gerekiyor.';
          break;
        case 'network-request-failed':
          msg = 'Ağ hatası. İnternet bağlantınızı kontrol edin.';
          break;
        default:
          if (e.message != null) msg = e.message!;
      }
      if (mounted) setState(() => _errorText = msg);
    } catch (e) {
      if (mounted) setState(() => _errorText = 'Beklenmeyen bir hata oldu: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Şifre Değiştir'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _currentController, obscureText: true, decoration: const InputDecoration(labelText: 'Mevcut Şifre')),
            const SizedBox(height: 8),
            TextField(controller: _newController, obscureText: true, decoration: const InputDecoration(labelText: 'Yeni Şifre')),
            const SizedBox(height: 8),
            TextField(controller: _confirmController, obscureText: true, decoration: const InputDecoration(labelText: 'Yeni Şifre (Tekrar)')),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Text(_errorText!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _sendingReset ? null : _sendPasswordResetEmail,
                child: _sendingReset
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Şifremi Unuttum'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _loading ? null : () => Navigator.of(context).pop(false), child: const Text('İptal')),
        ElevatedButton(
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Değiştir'),
        ),
      ],
    );
  }
}

/* ---------- Content card (Firestore) ---------- */
class _ContentCardWidget extends StatelessWidget {
  final Map<String, dynamic> card;
  final bool isLast;
  const _ContentCardWidget({required this.card, this.isLast = false});

  void _openLink(BuildContext context, String link) async {
    if (link.isNotEmpty) {
      final uri = Uri.tryParse(link);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link açılamadı.')));
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link mevcut değil.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = (card['title'] ?? '').toString();
    final description = (card['description'] ?? '').toString();
    final imageUrl = (card['img'] ?? '').toString();
    final link = (card['link'] ?? '').toString();

    const double radius = 20;
    const double headerHeight = 68;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 10, offset: const Offset(0, 6))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: headerHeight,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF3387F5), Color(0x803387F5)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: Colors.white,
                    child: imageUrl.isNotEmpty
                        ? ClipOval(
                            child: CachedNetworkImage(
                              imageUrl: imageUrl,
                              width: 36,
                              height: 36,
                              fit: BoxFit.cover,
                              errorWidget: (c, u, e) => Icon(Icons.broken_image, color: Colors.grey.shade400),
                            ),
                          )
                        : const Icon(Icons.info_outline, color: Color(0xFF3387F5)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title.isNotEmpty ? title : "Bilgi",
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ),
                  if (link.isNotEmpty)
                    IconButton(onPressed: () => _openLink(context, link), icon: const Icon(Icons.open_in_new, color: Colors.white)),
                ],
              ),
            ),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (imageUrl.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: GestureDetector(
                          onTap: () {
                            // ana resme tıklanınca link varsa aç, yoksa bilgilendir
                            _openLink(context, link);
                          },
                          child: Stack(
                            children: [
                              CachedNetworkImage(
                                imageUrl: imageUrl,
                                height: 160,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                placeholder: (c, u) => Container(
                                  color: Colors.grey.shade100,
                                  child: const Center(child: CircularProgressIndicator()),
                                ),
                                errorWidget: (c, u, e) => Container(
                                  height: 160,
                                  color: Colors.grey.shade100,
                                  child: const Icon(Icons.broken_image, color: Colors.grey, size: 48),
                                ),
                              ),
                              // küçük "aç" ikonu sağ üstte
                              if (link.isNotEmpty)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Material(
                                    color: Colors.black45,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () => _openLink(context, link),
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Icon(Icons.open_in_new, size: 18, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (description.isNotEmpty)
                    Text(description, style: TextStyle(fontSize: 14.5, color: Colors.grey.shade800)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ===================== BACKUP GALLERY PAGE ===================== */

class _BackupFile {
  final String name;
  final String thumbnailUrl;
  final String createdAt;

  _BackupFile({required this.name, required this.thumbnailUrl, required this.createdAt});

  factory _BackupFile.fromJson(Map<dynamic, dynamic> json) {
    final name = (json['name'] ?? json['key'] ?? '').toString();
    final thumb = (json['thumbnailUrl'] ?? json['url'] ?? json['presignedUrl'] ?? json['downloadUrl'] ?? '').toString().trim();
    final raw = json['createdAt'] ?? json['lastModified'] ?? json['mtime'] ?? '';
    String createdAt;
    if (raw is num) {
      final ms = raw < 1000000000000 ? (raw * 1000).toInt() : raw.toInt();
      createdAt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
    } else {
      createdAt = raw.toString();
    }
    return _BackupFile(name: name, thumbnailUrl: thumb, createdAt: createdAt);
  }
}

class BackupGalleryPage extends StatefulWidget {
  final String userId;
  const BackupGalleryPage({super.key, required this.userId});

  @override
  State<BackupGalleryPage> createState() => _BackupGalleryPageState();
}

class _BackupGalleryPageState extends State<BackupGalleryPage> {
  static const _channel = MethodChannel('wasabi_upload');
  static const _listMethod = 'listBackupFiles';
  static const _uploadMethod = 'uploadToWasabi';
  static const _deleteMethod = 'deleteFromWasabi';

  final List<_BackupFile> _files = [];
  bool _loading = false;

  bool _downloadingAll = false;
  bool _cancelDownloadAll = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final resp = await _channel.invokeMethod(_listMethod, {
        'userId': widget.userId,
        'all': true, // TÜM bucket içeriğini getir
      });
      final list = (resp is List) ? resp : <dynamic>[];
      final newFiles = list.map((e) {
        if (e is Map) {
          return _BackupFile.fromJson(Map<dynamic, dynamic>.from(e));
        } else {
          return _BackupFile(name: e.toString(), thumbnailUrl: '', createdAt: '');
        }
      }).toList();
      if (!mounted) return;
      setState(() {
        _files
          ..clear()
          ..addAll(newFiles);
        _loading = false;
      });

      if (kDebugMode && _files.isNotEmpty) {
        final u = _files.first.thumbnailUrl;
        // ignore: avoid_print
        print('First presigned URL: $u');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Listeleme başarısız: $e')));
    }
  }

  Future<void> _downloadImage(_BackupFile file, {void Function(double)? onProgress}) async {
    final permission = await PhotoManager.requestPermissionExtend();
    if (!permission.isAuth) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Galeriye yazma izni gerekli!')));
      return;
    }
    if (file.thumbnailUrl.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geçersiz dosya URL’si.')));
      return;
    }

    try {
      final request = http.Request('GET', Uri.parse(file.thumbnailUrl));
      final response = await http.Client().send(request).timeout(const Duration(seconds: 30));
      final total = response.contentLength ?? 0;
      final bytes = <int>[];
      int received = 0;
      await for (final chunk in response.stream) {
        bytes.addAll(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) onProgress(received / total);
      }
      final result = await PhotoManager.editor.saveImage(
        Uint8List.fromList(bytes),
        filename: file.name.isNotEmpty ? file.name : DateTime.now().millisecondsSinceEpoch.toString(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result != null ? 'Galeriye kaydedildi!' : 'Galeriye kaydetme başarısız!')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İndirme başarısız! $e')));
    }
  }

  Future<void> _downloadAllImages() async {
    setState(() {
      _downloadingAll = true;
      _cancelDownloadAll = false;
    });

    final permission = await PhotoManager.requestPermissionExtend();
    if (!permission.isAuth) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Galeriye yazma izni gerekli!')));
      setState(() => _downloadingAll = false);
      return;
    }

    int success = 0;
    for (final file in List<_BackupFile>.from(_files)) {
      if (_cancelDownloadAll) break;
      if (file.thumbnailUrl.isEmpty) continue;
      try {
        final response = await http.get(Uri.parse(file.thumbnailUrl)).timeout(const Duration(seconds: 25));
        if (response.statusCode == 200) {
          final result = await PhotoManager.editor.saveImage(
            response.bodyBytes,
            filename: file.name.isNotEmpty ? file.name : DateTime.now().millisecondsSinceEpoch.toString(),
          );
          if (result != null) success++;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() => _downloadingAll = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_cancelDownloadAll ? 'Toplu indirme iptal edildi! $success adet kaydedildi.' : '$success adet resim galeriye kaydedildi!'),
      ),
    );
  }

  void _cancelDownloadAllImages() {
    setState(() => _cancelDownloadAll = true);
  }

  Future<void> _uploadFile() async {
    const XTypeGroup typeGroup = XTypeGroup(label: 'images', extensions: ['jpg', 'jpeg', 'png', 'gif', 'webp']);
    final XFile? file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null) return;

    final fileBytes = await file.readAsBytes();
    final fileName = file.name;

    try {
      await _channel.invokeMethod(_uploadMethod, {
        'userId': widget.userId,
        'fileName': fileName,
        'fileBytes': fileBytes,
      });
      await _loadAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Yükleme başarılı!')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yükleme başarısız! $e')));
    }
  }

  String _formatDate(String dateStr) {
    try {
      final dt = DateTime.parse(dateStr).toLocal();
      return DateFormat('dd.MM.yyyy HH:mm').format(dt);
    } catch (_) {
      return dateStr;
    }
  }

  // NEW: delete helper - handles "owner/..." keys returned when admin lists all
  Future<bool> _deleteFileFromWasabi(_BackupFile file) async {
    // file.name may be either "filename.jpg" (normal) or "ownerId/whatever/path.jpg" (when listing all)
    String provided = file.name;
    String targetUserId = widget.userId;
    String targetFileName = provided;

    if (provided.contains('/')) {
      // If string is "ownerId/remaining/path", extract owner and file remainder.
      final parts = provided.split('/');
      if (parts.length >= 2) {
        targetUserId = parts.first;
        targetFileName = parts.sublist(1).join('/');
      }
    }

    try {
      final res = await _channel.invokeMethod(_deleteMethod, {
        'userId': targetUserId,
        'fileName': targetFileName,
      });
      // native returns true on success in current MainActivity implementation
      if (res == true) {
        return true;
      } else {
        return false;
      }
    } on PlatformException catch (e) {
      if (kDebugMode) print('deleteFromWasabi failed: ${e.code} ${e.message}');
      return false;
    } catch (e) {
      if (kDebugMode) print('deleteFromWasabi exception: $e');
      return false;
    }
  }

  // Bottom sheet for a given backup file (now a method so it can call setState)
  void _showImageDownloadSheet(BuildContext context, _BackupFile file) {
    const accentBlue = Color(0xFF3387F5);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        final height = mq.size.height * 0.62;

        return SafeArea(
          top: false,
          bottom: false,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AspectRatio(
                      aspectRatio: 1,
                      child: file.thumbnailUrl.isEmpty
                          ? const Center(child: Icon(Icons.broken_image, size: 48, color: Colors.red))
                          : CachedNetworkImage(
                              imageUrl: file.thumbnailUrl,
                              fit: BoxFit.contain,
                              placeholder: (context, url) => const Center(child: CircularProgressIndicator()),
                              errorWidget: (context, url, error) => const Center(child: Icon(Icons.error, color: Colors.red, size: 48)),
                            ),
                    ),
                    const SizedBox(height: 12),
                    Text(_formatDate(file.createdAt), style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      icon: const Icon(Icons.download_for_offline_rounded),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        backgroundColor: accentBlue,
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _downloadImage(file);
                      },
                      label: const Text('İndir', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      icon: const Icon(Icons.delete_forever_outlined),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        backgroundColor: Colors.red.shade600,
                      ),
                      onPressed: () async {
                        final sure = await showDialog<bool>(
                          context: ctx,
                          builder: (confirmCtx) => AlertDialog(
                            title: const Text('Dosyayı sil'),
                            content: const Text('Bu dosya Wasabi depolamasından kalıcı olarak silinecek. Emin misiniz?'),
                            actions: [
                              TextButton(onPressed: () => Navigator.of(confirmCtx).pop(false), child: const Text('Hayır')),
                              ElevatedButton(onPressed: () => Navigator.of(confirmCtx).pop(true), child: const Text('Evet, Sil')),
                            ],
                          ),
                        );
                        if (sure != true) return;

                        // show a loading indicator while deleting
                        showDialog(
                          context: ctx,
                          barrierDismissible: false,
                          builder: (dctx) => const Center(child: CircularProgressIndicator()),
                        );

                        final success = await _deleteFileFromWasabi(file);

                        Navigator.of(ctx).pop(); // remove the loading dialog

                        if (success) {
                          if (!mounted) return;
                          setState(() {
                            _files.removeWhere((f) => f.name == file.name && f.createdAt == file.createdAt);
                          });
                          Navigator.of(ctx).pop(); // close bottom sheet
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Dosya başarıyla silindi.')));
                        } else {
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Dosya silinemedi.')));
                        }
                      },
                      label: const Text('Sil'),
                    ),
                    const SizedBox(height: 10),
                    // Open in browser button (if available)
                
                     
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const cardColor = Color(0xFFE7ECF3);
    const accentBlue = Color(0xFF3387F5);
    final shadowColor = Colors.black.withOpacity(0.08);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        elevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [accentBlue.withOpacity(0.15), cardColor],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.07), blurRadius: 9, offset: const Offset(0, 4))],
              ),
              padding: const EdgeInsets.all(8),
              child: Image.asset('assets/logo.png', width: 38, height: 38, fit: BoxFit.contain),
            ),
            const SizedBox(width: 12),
            const Text('Yedeklenenler', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24, color: accentBlue, letterSpacing: 0.2)),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Yenile', icon: const Icon(Icons.refresh), onPressed: _loadAll),
          if (_downloadingAll) IconButton(tooltip: "İptal", icon: const Icon(Icons.close), onPressed: _cancelDownloadAllImages),
        ],
      ),
      body: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              ignoring: true,
              child: Center(
                child: Opacity(
                  opacity: 0.12,
                  child: Image.asset('assets/logo.png', width: MediaQuery.of(context).size.width * 0.7, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          if (_files.isEmpty && _loading)
            const Center(child: CircularProgressIndicator())
          else
            RefreshIndicator(
              onRefresh: _loadAll,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                child: GridView.builder(
                  itemCount: _files.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 1,
                    mainAxisSpacing: 14,
                    childAspectRatio: 0.78,
                  ),
                  itemBuilder: (context, index) {
                    final file = _files[index];
                    return GestureDetector(
                      onTap: () => _showImageDownloadSheet(context, file),
                      onLongPress: () async {
                        if (file.thumbnailUrl.isEmpty) return;
                        final uri = Uri.tryParse(file.thumbnailUrl);
                        if (uri != null && await canLaunchUrl(uri)) {
                          await launchUrl(uri, mode: LaunchMode.externalApplication);
                        } else {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link açılamadı.')));
                        }
                      },
                      child: _BackupThumbCard(
                        file: file,
                        accentBlue: accentBlue,
                        shadowColor: shadowColor,
                        formattedDate: DateFormat('dd.MM.yyyy HH:mm').format(
                          DateTime.tryParse(file.createdAt) ?? DateTime.now(),
                        ),
                        onOpen: () async {
                          if (file.thumbnailUrl.isEmpty) {
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geçersiz dosya URL’si.')));
                            return;
                          }
                          final uri = Uri.tryParse(file.thumbnailUrl);
                          if (uri != null && await canLaunchUrl(uri)) {
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          } else {
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link açılamadı.')));
                          }
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          Positioned(
            right: 16,
            bottom: 16,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: (_files.isNotEmpty && !_downloadingAll) ? 1.0 : 0.6,
                  child: IgnorePointer(
                    ignoring: _downloadingAll || _files.isEmpty,
                    child: FloatingActionButton.extended(
                      heroTag: 'downloadAllFab',
                      onPressed: _files.isNotEmpty && !_downloadingAll ? _downloadAllImages : null,
                      label: Text(_downloadingAll ? 'İndiriliyor...' : 'Tümünü indir'),
                      icon: _downloadingAll ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.download_for_offline_rounded),
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _downloadingAll ? 1.0 : 0.0,
                  child: IgnorePointer(
                    ignoring: !_downloadingAll,
                    child: FloatingActionButton(
                      heroTag: 'cancelDownloadFab',
                      onPressed: _downloadingAll ? _cancelDownloadAllImages : null,
                      backgroundColor: Colors.red.shade600,
                      child: const Icon(Icons.close),
                      mini: true,
                      tooltip: 'İndiriyi iptal et',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/* ---------- Thumbnail card ---------- */
class _BackupThumbCard extends StatelessWidget {
  final _BackupFile file;
  final Color accentBlue;
  final Color shadowColor;
  final String formattedDate;
  final Future<void> Function()? onOpen;

  const _BackupThumbCard({
    required this.file,
    required this.accentBlue,
    required this.shadowColor,
    required this.formattedDate,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final hasUrl = file.thumbnailUrl.isNotEmpty;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: const Color(0xFFE7ECF3),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: shadowColor, blurRadius: 12, offset: const Offset(0, 5))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: hasUrl
                      ? CachedNetworkImage(
                          imageUrl: file.thumbnailUrl,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                          errorWidget: (context, url, error) => Center(child: Icon(Icons.broken_image_outlined, color: accentBlue, size: 36)),
                        )
                      : Center(child: Icon(Icons.broken_image_outlined, color: accentBlue, size: 36)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.83),
                    borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20)),
                  ),
                  child: Text(
                    formattedDate,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: accentBlue.withOpacity(0.9), letterSpacing: 0.2),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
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

/* ---------- Common action button ---------- */
class _HomeActionButton extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool small;
  const _HomeActionButton({
    required this.color,
    required this.icon,
    required this.label,
    this.onPressed,
    this.loading = false,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: loading ? 0.85 : 1,
      duration: const Duration(milliseconds: 250),
      child: ElevatedButton.icon(
        icon: loading
            ? SizedBox(
                width: small ? 15 : 20,
                height: small ? 15 : 20,
                child: const CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Icon(icon, size: small ? 17 : 22),
        label: Text(label),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: Size(double.infinity, small ? 32 : 54),
          padding: EdgeInsets.symmetric(horizontal: small ? 10 : 16, vertical: small ? 6 : 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(small ? 24 : 40)),
          textStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: small ? 12.5 : 16.5),
          elevation: small ? 2 : 4,
        ),
        onPressed: onPressed,
      ),
    );
  }
}