// Full file with a small enhancement: a "Yukarı Git" button added in the "Gizli Dosya Bölümü"
// that scrolls to the top section (header). When that top section is visible the button
// appears as a fixed/sticky button at the top-right. Uses ScrollController + GlobalKey
// + Scrollable.ensureVisible for smooth scrolling.

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_selector/file_selector.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Shared neon gradient used for cards and accents
const LinearGradient neonGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [
    Color(0xFF6121FF),
    Color(0xFFFD1DFF),
  ],
);

const LinearGradient orangeGradient = LinearGradient(colors: [Color(0xFFFFA726), Color(0xFFFF7043)]);
const LinearGradient greenGradient = LinearGradient(colors: [Color(0xFF00C29A), Color(0xFF34E89E)]);
const LinearGradient purpleGradient = LinearGradient(colors: [Color(0xFF8B5FF8), Color(0xFF6121FF)]);

class AppPage extends StatefulWidget {
  const AppPage({super.key});

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> with RouteAware {
  bool _showOverlay = false;
  int _overlayCountdown = 3;
  Timer? _countdownTimer;

  final List<Map<String, String>> _apps = [
    {'name': 'Instagram', 'pkg': 'com.instagram.android'},
    {'name': 'WhatsApp', 'pkg': 'com.whatsapp'},
  ];
  String _selectedAppPkg = 'com.instagram.android';

  DateTime? overlayStart;
  DateTime? overlayEnd;

  List<Map<String, dynamic>> _secretFiles = [];
  bool _secretFilesLoading = false;

  static const MethodChannel _wasabiChannel = MethodChannel("wasabi_upload");
  static const MethodChannel _secretImageChannel = MethodChannel("secret_image_channel");

  RouteObserver<ModalRoute> routeObserver = RouteObserver<ModalRoute>();

  // NEW: Scroll controller and key to support scrolling & sticky button
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _topSectionKey = GlobalKey();
  bool _isTopSectionVisible = false;

  void _debugLog(String label, dynamic value) {
    debugPrint("[$label]: $value");
  }

  @override
  void initState() {
    super.initState();
    _debugLog("initState", "Started");
    _loadOverlayTimesForApp(_selectedAppPkg);
    _loadSecretFiles();

    // listen scroll to detect when the top section becomes visible
    _scrollController.addListener(_onScroll);
    // measure visibility after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _debugLog("didChangeDependencies", "RouteObserver subscribed");
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    _debugLog("dispose", "RouteObserver unsubscribed and Timer cancelled");
    _countdownTimer?.cancel();
    routeObserver.unsubscribe(this);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Determine whether the top section (header) is visible near top of viewport.
    try {
      final ctx = _topSectionKey.currentContext;
      if (ctx == null) {
        if (_isTopSectionVisible) setState(() => _isTopSectionVisible = false);
        return;
      }
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) {
        if (_isTopSectionVisible) setState(() => _isTopSectionVisible = false);
        return;
      }
      final pos = box.localToGlobal(Offset.zero);
      // Consider visible if its top is within 0..80 logical pixels (near top)
      final visible = pos.dy >= 0 && pos.dy <= 80;
      if (visible != _isTopSectionVisible) setState(() => _isTopSectionVisible = visible);
    } catch (_) {
      // ignore measurement errors
    }
  }

  Future<void> _saveOverlayTimesForApp(String blockedPkg) async {
    final user = FirebaseAuth.instance.currentUser;
    _debugLog("_saveOverlayTimesForApp user", user?.uid);
    if (user == null || overlayStart == null || overlayEnd == null) {
      _debugLog("_saveOverlayTimesForApp", "missing data, not saving");
      return;
    }
    await FirebaseFirestore.instance
        .collection('overlayConfig')
        .doc(user.uid)
        .collection('apps')
        .doc(blockedPkg)
        .set({
      'overlayStart': overlayStart!.millisecondsSinceEpoch,
      'overlayEnd': overlayEnd!.millisecondsSinceEpoch,
    });
    _debugLog("_saveOverlayTimesForApp", "Saved for $blockedPkg");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("${_apps.firstWhere((a) => a['pkg'] == blockedPkg)['name']} için overlay saatleri kaydedildi!"))
      );
    }
  }

  Future<void> _loadOverlayTimesForApp(String blockedPkg) async {
    final user = FirebaseAuth.instance.currentUser;
    _debugLog("_loadOverlayTimesForApp user", user?.uid);
    if (user == null) return;
    final doc = await FirebaseFirestore.instance
        .collection('overlayConfig')
        .doc(user.uid)
        .collection('apps')
        .doc(blockedPkg)
        .get();
    _debugLog("_loadOverlayTimesForApp doc.exists", doc.exists);
    if (doc.exists) {
      setState(() {
        overlayStart = DateTime.fromMillisecondsSinceEpoch(doc['overlayStart']);
        overlayEnd = DateTime.fromMillisecondsSinceEpoch(doc['overlayEnd']);
      });
      _debugLog("Overlay times loaded", "Start: $overlayStart, End: $overlayEnd");
    } else {
      setState(() {
        overlayStart = null;
        overlayEnd = null;
      });
      _debugLog("Overlay times loaded", "No times found");
    }
  }

  Future<void> _uploadSecretFile() async {
    final user = FirebaseAuth.instance.currentUser;
    _debugLog("_uploadSecretFile user", user?.uid);
    if (user == null) return;

    const XTypeGroup typeGroup = XTypeGroup(
      label: 'dosyalar',
      extensions: [
        'jpg', 'jpeg', 'png', 'pdf', 'docx', 'txt', 'zip', 'mp4', 'xlsx', 'pptx', 'csv'
      ],
    );
    final XFile? file = await openFile(acceptedTypeGroups: [typeGroup]);
    _debugLog("_uploadSecretFile file", file?.path);
    if (file == null) return;

    String filePath = file.path;
    String userId = user.uid;

    try {
      // Pass userId and folder/subPath separately (do NOT pass "userId/gizli" as a single document id)
      final uploadedUrl = await _wasabiChannel.invokeMethod<String>(
        "uploadToWasabi",
        {
          "filePath": filePath,
          "userId": userId,
          "folder": "gizli", // native side should use this to put file under userId/gizli bucket path
        },
      );
      _debugLog("_uploadSecretFile uploadedUrl", uploadedUrl);

      await FirebaseFirestore.instance
          .collection('secrets')
          .doc(userId)
          .collection('gizli')
          .add({
        'name': file.name,
        'uploadedAt': DateTime.now().toIso8601String(),
        'wasabiUrl': uploadedUrl ?? "",
        'extension': file.name.split('.').last.toLowerCase(),
        'localPath': filePath,
      });

      _debugLog("_uploadSecretFile firestore add", "Success");
      _loadSecretFiles();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gizli dosya başarıyla Wasabi\'ye kaydedildi!')),
      );
    } catch (e) {
      _debugLog("_uploadSecretFile error", e.toString());
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Yükleme hatası: $e')),
      );
    }
  }

  Future<void> _loadSecretFiles() async {
    setState(() {
      _secretFilesLoading = true;
    });
    final user = FirebaseAuth.instance.currentUser;
    _debugLog("_loadSecretFiles user", user?.uid);
    if (user == null) return;
    final snap = await FirebaseFirestore.instance
        .collection('secrets')
        .doc(user.uid)
        .collection('gizli')
        .orderBy('uploadedAt', descending: true)
        .get();
    _debugLog("_loadSecretFiles snap.docs.length", snap.docs.length);
    setState(() {
      _secretFiles = snap.docs.map((doc) => doc.data()).toList();
      _secretFilesLoading = false;
    });
  }

  Future<void> _deleteSecretFile(Map<String, dynamic> fileData) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final fileName = fileData['name'] ?? "";

    final docIdSnap = await FirebaseFirestore.instance
        .collection('secrets')
        .doc(user.uid)
        .collection('gizli')
        .where('name', isEqualTo: fileName)
        .get();

    if (docIdSnap.docs.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Firestoredan dosya bulunamadı!')),
      );
      return;
    }
    final docId = docIdSnap.docs.first.id;

    try {
      // Pass userId and folder separately to native method
      await _wasabiChannel.invokeMethod('deleteFromWasabi', {
        "userId": user.uid,
        "folder": "gizli",
        "fileName": fileName,
      });

      await FirebaseFirestore.instance
          .collection('secrets')
          .doc(user.uid)
          .collection('gizli')
          .doc(docId)
          .delete();

      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$fileName başarıyla silindi!')),
      );
      _loadSecretFiles();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Silme hatası: $e')),
      );
    }
  }

  // Replaced Accessibility settings with Usage Access settings opener
  Future<void> _openUsageAccessSettings() async {
    _debugLog("_openUsageAccessSettings", "Launching usage access settings");
    const intent = AndroidIntent(
      action: 'android.settings.USAGE_ACCESS_SETTINGS',
    );
    await intent.launch();
  }

  Future<void> _requestOverlayPermission() async {
    _debugLog("_requestOverlayPermission", "Launching overlay permission intent");
    try {
      // Get the real package name at runtime
      final info = await PackageInfo.fromPlatform();
      final pkg = info.packageName;
      _debugLog("_requestOverlayPermission pkg", pkg);

      // Preferred: direct overlay settings for this package
      final intent = AndroidIntent(
        action: 'android.settings.action.MANAGE_OVERLAY_PERMISSION',
        data: 'package:$pkg',
      );
      await intent.launch();
    } catch (e, st) {
      debugPrint('_requestOverlayPermission error: $e\n$st');

      // Fallback 1: try opening application details (safe on most devices)
      try {
        final info = await PackageInfo.fromPlatform();
        final pkg = info.packageName;
        final appDetails = AndroidIntent(
          action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
          data: 'package:$pkg',
        );
        await appDetails.launch();
        return;
      } catch (e2, st2) {
        debugPrint('_requestOverlayPermission fallback appDetails error: $e2\n$st2');
      }

      // Fallback 2: try opening general overlay settings (no package)
      try {
        const fallback = AndroidIntent(
          action: 'android.settings.action.MANAGE_OVERLAY_PERMISSION',
        );
        await fallback.launch();
      } catch (e3) {
        debugPrint('_requestOverlayPermission final fallback error: $e3');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Overlay izin ekranı açılamadı. Lütfen ayarlar üzerinden manuel etkinleştirin.')),
          );
        }
      }
    }
  }

  void _triggerOverlayThenOpen(Function openApp) {
    final now = DateTime.now();
    _debugLog("_triggerOverlayThenOpen now", now);
    if (overlayStart != null && overlayEnd != null &&
        now.isAfter(overlayStart!) && now.isBefore(overlayEnd!)) {
      setState(() {
        _showOverlay = true;
        _overlayCountdown = 3;
      });
      _debugLog("_triggerOverlayThenOpen", "Overlay shown, countdown started");
      _countdownTimer?.cancel();
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() {
          _overlayCountdown--;
          if (_overlayCountdown <= 0) {
            _showOverlay = false;
            timer.cancel();
            openApp();
            _debugLog("_triggerOverlayThenOpen", "Overlay ended, app opened");
          }
        });
      });
    } else {
      _debugLog("_triggerOverlayThenOpen", "No overlay needed, app opened");
      openApp();
    }
  }

  void _removeOverlay() {
    _debugLog("_removeOverlay", "Overlay manually removed");
    setState(() {
      _showOverlay = false;
    });
    _countdownTimer?.cancel();
  }

  Future<void> _openInstagramApp() async {
    const instagramSchemeAndroid = 'instagram://user?username=instagram';
    const instagramPackageAndroid = 'com.instagram.android';
    _debugLog("_openInstagramApp", "Intent for Instagram prepared");
    _triggerOverlayThenOpen(() async {
      const intent = AndroidIntent(
        action: 'action_view',
        data: instagramSchemeAndroid,
        package: instagramPackageAndroid,
      );
      await intent.launch();
    });
  }

  Future<void> _openWhatsAppApp() async {
    const whatsappSchemeAndroid = 'whatsapp://send';
    const whatsappPackageAndroid = 'com.whatsapp';
    _debugLog("_openWhatsAppApp", "Intent for WhatsApp prepared");
    _triggerOverlayThenOpen(() async {
      const intent = AndroidIntent(
        action: 'action_view',
        data: whatsappSchemeAndroid,
        package: whatsappPackageAndroid,
      );
      await intent.launch();
    });
  }

  Future<void> _pickOverlayStart() async {
    _debugLog("_pickOverlayStart", "Overlay start pick dialog");
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: overlayStart ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: overlayStart != null
          ? TimeOfDay.fromDateTime(overlayStart!)
          : TimeOfDay.now(),
    );
    if (pickedTime == null) return;
    setState(() {
      overlayStart = DateTime(
          pickedDate.year, pickedDate.month, pickedDate.day, pickedTime.hour, pickedTime.minute);
    });
    _debugLog("_pickOverlayStart picked", overlayStart);
    await _saveOverlayTimesForApp(_selectedAppPkg);
  }

  Future<void> _pickOverlayEnd() async {
    _debugLog("_pickOverlayEnd", "Overlay end pick dialog");
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: overlayEnd ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: overlayEnd != null
          ? TimeOfDay.fromDateTime(overlayEnd!)
          : TimeOfDay.now(),
    );
    if (pickedTime == null) return;
    setState(() {
      overlayEnd = DateTime(
          pickedDate.year, pickedDate.month, pickedDate.day, pickedTime.hour, pickedTime.minute);
    });
    _debugLog("_pickOverlayEnd picked", overlayEnd);
    await _saveOverlayTimesForApp(_selectedAppPkg);
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return "Seçilmedi";
    return "${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
  }

  Future<void> _showLocalImageViewer(String localPath, String name) async {
    try {
      final bytes = await _secretImageChannel.invokeMethod<Uint8List>('getSecretImageBytes', {"localPath": localPath});
      if (bytes != null && bytes.isNotEmpty) {
        showDialog(
          context: context,
          builder: (_) => Dialog(
            backgroundColor: Colors.black,
            insetPadding: const EdgeInsets.all(0),
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Stack(
                children: [
                  Center(child: InteractiveViewer(child: Image.memory(bytes))),
                  Positioned(
                    right: 12,
                    top: 24,
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white, size: 32),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    bottom: 24,
                    right: 16,
                    child: Text(
                      name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      } else {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Resim dosyası boş!')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Resim okunamadı: $e')));
    }
  }

  void _showImageViewer(String url, String name) {
    _debugLog("_showImageViewer", "Showing image dialog for $name at $url");
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(0),
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) =>
                        const Icon(Icons.broken_image, color: Colors.red, size: 64),
                  ),
                ),
              ),
              Positioned(
                right: 12,
                top: 24,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 32),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              Positioned(
                left: 16,
                bottom: 24,
                right: 16,
                child: Text(
                  name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showVideoViewer(String url, String name) {
    showDialog(
      context: context,
      builder: (_) => _VideoDialog(url: url, name: name),
    );
  }

  Future<String?> _getSignedUrl(String fileName) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    return await _wasabiChannel.invokeMethod<String>(
      "getSignedUrl",
      {"userId": user.uid, "fileName": fileName}
    );
  }

  void _showPdfDialog(String fileName, String name) async {
    _debugLog("_showPdfDialog", "Getting signed url for $fileName");
    final url = await _getSignedUrl(fileName);
    if (url == null || url.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PDF için signed URL alınamadı!')),
      );
      return;
    }
    _debugLog("_showPdfDialog", "Signed url: $url");

    String? localPath;
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF indirilemedi veya dosya boş!')),
        );
        return;
      }

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(response.bodyBytes);

      if (!file.existsSync() || file.lengthSync() == 0) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF dosyası kaydedilemedi veya dosya boş!')),
        );
        return;
      }

      localPath = file.path;
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF indirme/kaydetme hatası: $e')),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: localPath != null
                  ? SizedBox(
                      height: 400,
                      child: PDFView(
                        filePath: localPath,
                        enableSwipe: true,
                        swipeHorizontal: false,
                        autoSpacing: true,
                        pageFling: true,
                        onError: (error) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('PDF gösterilemedi: $error')),
                          );
                        },
                        onPageError: (page, error) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('PDF sayfa hatası: $error')),
                          );
                        },
                      ),
                    )
                  : const Center(
                      child: Text(
                        "PDF dosyası burada görüntülenemiyor",
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
            ),
            Positioned(
              right: 12,
              top: 24,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 32),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            Positioned(
              left: 12,
              top: 24,
              child: IconButton(
                icon: const Icon(Icons.download, color: Colors.white, size: 32),
                onPressed: () async {
                  try {
                    final downloads = await getApplicationDocumentsDirectory();
                    final file = File('${downloads.path}/$fileName');
                    final response = await http.get(Uri.parse(url));
                    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('PDF indirilemedi veya dosya boş!')),
                      );
                      return;
                    }
                    await file.writeAsBytes(response.bodyBytes);
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('$name indirildi!')),
                    );
                  } catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('İndirme hatası: $e')),
                    );
                  }
                },
              ),
            ),
            Positioned(
              left: 16,
              bottom: 24,
              right: 16,
              child: Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showOtherFileDialog(String name, String ext) {
    _debugLog("_showOtherFileDialog", "Showing other file dialog for $name ($ext)");
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Dosya Aç"),
        content: Text("$name dosyası bu uygulamada görüntülenemiyor. Dosya türü: $ext"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Kapat"))
        ],
      ),
    );
  }

  Icon _fileIcon(String ext) {
    switch (ext) {
      case 'pdf': return const Icon(Icons.picture_as_pdf, color: Colors.red, size: 38);
      case 'docx':
      case 'txt': return const Icon(Icons.description, color: Colors.blue, size: 38);
      case 'zip': return const Icon(Icons.archive, color: Colors.orange, size: 38);
      case 'mp4': return const Icon(Icons.video_file, color: Colors.green, size: 38);
      case 'xlsx': return const Icon(Icons.table_chart, color: Colors.green, size: 38);
      case 'pptx': return const Icon(Icons.slideshow, color: Colors.purple, size: 38);
      case 'csv': return const Icon(Icons.list, color: Colors.teal, size: 38);
      default: return const Icon(Icons.insert_drive_file, color: Colors.grey, size: 38);
    }
  }

  @override
  Widget build(BuildContext context) {
    _debugLog("build", "Widget tree rebuild");
    final shadowColor = Colors.black.withOpacity(0.10);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      body: Stack(
        children: [
          SafeArea(
            child: SingleChildScrollView(
              controller: _scrollController, // attach controller
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
              child: Column(
                children: [
                  // Header - neon style (target for "yukarı git")
                  // Overlay configuration card
                  NeonCard(
                    key: _topSectionKey,
                    dateText: '',
                    title: "Uygulama Kısıtlama",
                    subtitle: "Seçtiğiniz aralıkta uygulamaya tıklayınca overlay gösterilecek.",
                    icon: Icons.block_rounded,
                    topGradient: purpleGradient,
                    shadowColor: shadowColor,
                    bottomHeight: 150,
                    rightAction: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DropdownButton<String>(
                          value: _selectedAppPkg,
                          items: _apps
                              .map((app) => DropdownMenuItem(
                                    value: app['pkg'],
                                    child: Text(app['name']!, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  ))
                              .toList(),
                          onChanged: (val) {
                            _debugLog("DropdownButton onChanged", val);
                            if (val != null) {
                              setState(() {
                                _selectedAppPkg = val;
                              });
                              _loadOverlayTimesForApp(val);
                            }
                          },
                          dropdownColor: Colors.white,
                        ),
                        FilledButton(
                          onPressed: _pickOverlayStart,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF4A00E0),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                            elevation: 2,
                          ),
                          child: const Text("Başlangıç Seç"),
                        ),
                        FilledButton(
                          onPressed: _pickOverlayEnd,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF4A00E0),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                            elevation: 2,
                          ),
                          child: const Text("Bitiş Seç"),
                        ),
                      ],
                    ),
                    onTap: null,
                  ),
                  const SizedBox(height: 14),
                  // Small details row (dates and toggles)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Card(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: Colors.black, width: 1.5), // <-- siyah kenarlık
                          ),
                          elevation: 4,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text("Seçili Saat Aralığı", style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 6),
                                Text("Başlangıç: ${_formatDateTime(overlayStart)}"),
                                Text("Bitiş: ${_formatDateTime(overlayEnd)}"),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(width: 12),

                      // Group buttons into a Column so they layout vertically and don't overflow the Row
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ElevatedButton(
                            onPressed: _openUsageAccessSettings,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              backgroundColor: const Color(0xFF00BFA5),
                              foregroundColor: Colors.white,
                            ),
                            child: const Text("Kullanım Erişimi Aç"),
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            icon: const Icon(Icons.layers),
                            label: const Text("Overlay İzni İste"),
                            onPressed: _requestOverlayPermission,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF4A00E0),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                              elevation: 2,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  // Secrets section - neon card + grid
                  NeonCard(
                    dateText: '',
                    title: "Gizli Dosya Bölümü",
                    subtitle: "Gizli dosyalarınızı burada kaydedin ve yönetin.",
                    icon: Icons.lock_outline,
                    topGradient: neonGradient,
                    shadowColor: shadowColor,
                    bottomHeight: 100,
                    // NEW: rightAction includes both upload and "Yukarı Git" button
                    rightAction: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.upload_file),
                          label: const Text("Gizli Kaydet"),
                          onPressed: _uploadSecretFile,
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF6C00FF),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                            elevation: 2,
                          ),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.arrow_upward),
                          label: const Text("Yukarı Git"),
                          onPressed: () async {
                            // Scroll to the top section using ensureVisible
                            final ctx = _topSectionKey.currentContext;
                            if (ctx != null) {
                              await Scrollable.ensureVisible(ctx,
                                  duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
                              // after arriving, update state via _onScroll
                              _onScroll();
                            } else {
                              // Fallback: animate to the top of scroll
                              await _scrollController.animateTo(0,
                                  duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF333333),
                            side: BorderSide(color: Colors.grey.shade300),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  _secretFilesLoading
                      ? const Center(child: CircularProgressIndicator())
                      : _secretFiles.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.symmetric(vertical: 32),
                              child: Text("Henüz gizli dosya yok.", style: TextStyle(color: Colors.black54)),
                            )
                          : SizedBox(
                              height: 520,
                              child: GridView.builder(
                                itemCount: _secretFiles.length,
                                physics: const AlwaysScrollableScrollPhysics(),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 12,
                                  crossAxisSpacing: 12,
                                  childAspectRatio: 0.56,
                                ),
                                itemBuilder: (context, index) {
                                  final f = _secretFiles[index];
                                  final url = f['wasabiUrl'] ?? "";
                                  final name = f['name'] ?? "";
                                  String ext = (f['extension'] ?? "").toString().toLowerCase();
                                  if (ext.isEmpty && name.contains('.')) {
                                    ext = name.split('.').last.toLowerCase();
                                  }
                                  final localPath = f['localPath'] ?? "";
                                  final isImage = url.isNotEmpty && (ext == 'jpg' || ext == 'jpeg' || ext == 'png');
                                  final isLocalImage = localPath.isNotEmpty && (ext == 'jpg' || ext == 'jpeg' || ext == 'png');
                                  final isPdf = ext == 'pdf';
                                  final isVideo = url.isNotEmpty && ext == 'mp4';
                                  return GestureDetector(
                                    onTap: () {
                                      if (isLocalImage) {
                                        _showLocalImageViewer(localPath, name);
                                      } else if (isImage && url.isNotEmpty) {
                                        _showImageViewer(url, name);
                                      } else if (isPdf && name.isNotEmpty) {
                                        _showPdfDialog(name, name);
                                      } else if (isVideo && url.isNotEmpty) {
                                        _showVideoViewer(url, name);
                                      } else {
                                        _showOtherFileDialog(name, ext);
                                      }
                                    },
                                    child: Material(
                                      elevation: 6,
                                      borderRadius: BorderRadius.circular(12),
                                      child: Column(
                                        children: [
                                          Expanded(
                                            child: ClipRRect(
                                              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                              child: isLocalImage
                                                  ? FutureBuilder<Uint8List?>(
                                                      future: _secretImageChannel.invokeMethod<Uint8List>('getSecretImageBytes', {"localPath": localPath}),
                                                      builder: (context, snapshot) {
                                                        if (snapshot.connectionState == ConnectionState.done && snapshot.hasData && snapshot.data != null) {
                                                          return Image.memory(snapshot.data!, fit: BoxFit.cover, width: double.infinity);
                                                        }
                                                        if (snapshot.hasError) {
                                                          return const Center(child: Icon(Icons.broken_image, color: Colors.red));
                                                        }
                                                        return const Center(child: CircularProgressIndicator());
                                                      },
                                                    )
                                                  : isImage
                                                      ? Image.network(url, fit: BoxFit.cover, width: double.infinity, errorBuilder: (c,e,s) => const Center(child: Icon(Icons.broken_image, color: Colors.red)))
                                                      : isVideo
                                                          ? Center(child: Icon(Icons.video_library, color: Colors.green.shade700, size: 48))
                                                          : Center(child: _fileIcon(ext)),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.all(8.0),
                                            child: Column(
                                              children: [
                                                Text(name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis, maxLines: 2),
                                                const SizedBox(height: 6),
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: ElevatedButton.icon(
                                                        icon: const Icon(Icons.delete, size: 14),
                                                        label: const Text("Sil", style: TextStyle(fontSize: 12)),
                                                        style: ElevatedButton.styleFrom(
                                                          backgroundColor: Colors.black,
                                                          foregroundColor: Colors.white,
                                                          padding: const EdgeInsets.symmetric(vertical: 8),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                        ),
                                                        onPressed: () => _deleteSecretFile(f),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),

                  const SizedBox(height: 28),
                ],
              ),
            ),
          ),

          // STICKY BUTTON: show when top section is in view
          if (_isTopSectionVisible)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              right: 12,
              child: Material(
                color: Colors.transparent,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    elevation: 6,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  ),
                  onPressed: () async {
                    // Toggle: if visible, pressing will scroll a little down to reveal content below header
                    // Here we scroll down 120 pixels so user can see area below header
                    await _scrollController.animateTo(120,
                        duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
                  },
                  icon: const Icon(Icons.keyboard_arrow_down, color: Colors.black54),
                  label: const Text("Aşağı"),
                ),
              ),
            ),

          if (_showOverlay)
            Positioned.fill(
              child: Container(
                color: Colors.black.withOpacity(0.76),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.info_outline, color: Colors.white, size: 56),
                      const SizedBox(height: 16),
                      Text(
                        "Bu saat aralığında uygulama kapalı!\n${_formatDateTime(overlayStart)} - ${_formatDateTime(overlayEnd)}",
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 32),
                      Text(
                        "Kapanıyor: $_overlayCountdown",
                        style: const TextStyle(color: Colors.redAccent, fontSize: 36, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: _removeOverlay,
                        child: const Text("Overlay'i Kaldır"),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- Video Dialog (unchanged logic mostly) ----------------

class _VideoDialog extends StatefulWidget {
  final String url;
  final String name;
  const _VideoDialog({required this.url, required this.name});
  @override
  State<_VideoDialog> createState() => _VideoDialogState();
}

class _VideoDialogState extends State<_VideoDialog> {
  late VideoPlayerController _controller;
  bool _loading = true;
  bool _showSizeWarning = false;

  @override
  void initState() {
    super.initState();
    debugPrint("VideoPlayer URL: ${widget.url}");
    _controller = VideoPlayerController.network(widget.url)
      ..initialize().then((_) {
        setState(() {
          _loading = false;
        });
        _controller.play();
      }).catchError((e) {
        setState(() {
          _loading = false;
          _showSizeWarning = true;
        });
      });
    _controller.addListener(() {
      if (_controller.value.hasError) {
        setState(() {
          _loading = false;
          _showSizeWarning = true;
        });
        debugPrint("Video Player Error: ${_controller.value.errorDescription}");
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _saveVideoToGallery() async {
    try {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Galeri erişim izni verilmedi!')));
        return;
      }

      final safeName = widget.name.replaceAll(RegExp(r'[^\w\-.]'), '_');
      final dir = await getTemporaryDirectory();
      final filePath = '${dir.path}/$safeName';
      final response = await http.get(Uri.parse(widget.url));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        final file = File(filePath);
        await file.writeAsBytes(response.bodyBytes);
        final asset = await PhotoManager.editor.saveVideo(file, title: safeName);
        if (mounted) {
          if (asset != null) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Video galeriye kaydedildi!')));
          } else {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Video galeriye kaydedilemedi!')));
          }
        }
      } else {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Video indirilemedi veya dosya boş!')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İndirme/Kaydetme hatası: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(16),
      child: Stack(
        children: [
          Center(
            child: _showSizeWarning
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Video boyutu çok büyük, gösterilemiyor.\nİndirebilirsin!',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.download),
                        label: const Text("Videoyu Galeriye Kaydet"),
                        onPressed: _saveVideoToGallery,
                      ),
                    ]
                  )
                : _loading
                    ? const CircularProgressIndicator()
                    : AspectRatio(
                        aspectRatio: _controller.value.aspectRatio,
                        child: VideoPlayer(_controller),
                      ),
          ),
          Positioned(
            right: 12,
            top: 24,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 32),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          Positioned(
            left: 16,
            bottom: 24,
            right: 16,
            child: Text(
              widget.name,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- NeonCard widget used for modern cards ----------------

class NeonCard extends StatelessWidget {
  final String dateText;
  final String title;
  final String subtitle;
  final IconData icon;
  final Gradient? topGradient;
  final Color shadowColor;
  final double borderRadius;
  final double topBandHeight;
  final double avatarRadius;
  final double bottomHeight;
  final Widget? rightAction;
  final VoidCallback? onTap;

  const NeonCard({
    Key? key,
    this.dateText = '',
    required this.title,
    this.subtitle = '',
    required this.icon,
    this.topGradient,
    this.shadowColor = const Color(0x0f000000),
    this.borderRadius = 24,
    this.topBandHeight = 56,
    this.avatarRadius = 28,
    this.bottomHeight = 100,
    this.rightAction,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final double leftPadding = avatarRadius * 2 + 18;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [BoxShadow(color: shadowColor, blurRadius: 18, offset: const Offset(0,8))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: topBandHeight,
                    width: double.infinity,
                    padding: EdgeInsets.only(left: leftPadding, right: 14),
                    decoration: BoxDecoration(gradient: topGradient ?? neonGradient),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (dateText.isNotEmpty)
                          Text(dateText, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        Text(title.toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  Container(
                    height: bottomHeight,
                    width: double.infinity,
                    color: Colors.white,
                    padding: EdgeInsets.only(left: leftPadding, right: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: DefaultTextStyle(
                            style: const TextStyle(color: Colors.black87),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(subtitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (rightAction != null) rightAction! else const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                left: 16,
                top: topBandHeight - avatarRadius,
                child: Container(
                  width: avatarRadius * 2,
                  height: avatarRadius * 2,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: [
                    BoxShadow(color: shadowColor.withOpacity(0.2), blurRadius: 10, offset: const Offset(0,6))
                  ]),
                  child: CircleAvatar(
                    radius: avatarRadius,
                    backgroundColor: Colors.white,
                    child: Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, gradient: topGradient ?? neonGradient),
                      child: CircleAvatar(
                        radius: avatarRadius - 6,
                        backgroundColor: Colors.white,
                        child: Icon(icon, color: Colors.blue.shade700, size: avatarRadius - 10),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}