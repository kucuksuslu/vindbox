// NOTE: Replace your existing file with this updated version.
// Added NeonStarButton used for the "Rüzgarnet Müşterisiyim! 20GB Hediye Al" button.
// The NeonStarButton draws a neon ring and rotating stars around the pill button.

import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:http/http.dart' as http;
import 'purchase_dialog.dart';
import 'NeonSnakeBorder.dart';
/// Shared neon gradient (used by neon-style cards)
const LinearGradient neonGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [
    Color(0xFF6121FF),
    Color(0xFFFD1DFF),
  ],
);

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  String? _userId;
  double? _photoGB;
  int? _contactCount;
  bool _loading = true;
  double? _userMoney;
  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;
  // Scheduling (backup & restore & contacts)
  TimeOfDay? _scheduledBackupTime;
  bool _isBackupScheduling = false;

  TimeOfDay? _scheduledRestoreTime;
  bool _isRestoreScheduling = false;

  TimeOfDay? _scheduledContactsBackupTime;
  bool _isContactsBackupScheduling = false;

  // Permission status
  PermissionStatus? _storagePermissionStatus;

  // Customer check state
  bool _isCustomerCheckLoading = false;
  bool _isRuzgarnetCustomer = false;

  static const platform = MethodChannel('wasabi_upload');

  @override
  void initState() {
    super.initState();
    _initAll();

    // StreamSubscription ile dinle ve handler'e yönlendir
    _purchaseSubscription = InAppPurchase.instance.purchaseStream.listen(
      (purchases) async {
        await _onPurchaseUpdated(purchases);
      },
      onError: (error) {
        debugPrint('[purchaseStream] stream error: $error');
      },
      cancelOnError: false,
    );
  }

  @override
  void dispose() {
    _purchaseSubscription?.cancel();
    _purchaseSubscription = null;
    super.dispose();
  }

  Future<bool> _verifyAndGrantPurchase(PurchaseDetails purchase) async {
    try {
      debugPrint('[purchaseVerify] productID=${purchase.productID}');
      debugPrint('[purchaseVerify] verificationData=${purchase.verificationData?.serverVerificationData}');

      int addAmount = 0;
      if (purchase.productID == 'basicvindbox') addAmount = 100;
      if (purchase.productID == 'standartvindbox') addAmount = 500;
      if (purchase.productID == 'advancedvindbox') addAmount = 1024;

      final user = FirebaseAuth.instance.currentUser;
      if (user != null && addAmount > 0) {
        await _applyGiftToUserTransaction(user.uid, addAmount.toDouble());
        if (mounted) {
          setState(() {
            _userMoney = (_userMoney ?? 0) + addAmount;
          });
        }
      } else {
        debugPrint('[purchaseVerify] no user or addAmount==0 (productID=${purchase.productID})');
      }

      return true;
    } catch (e, st) {
      debugPrint('[purchaseVerify] error: $e\n$st');
      return false;
    }
  }

  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      debugPrint('[purchaseStream] purchase: productID=${purchase.productID} status=${purchase.status} error=${purchase.error}');
      try {
        if (purchase.status == PurchaseStatus.pending) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Satın alma beklemede...')));
          }
        } else if (purchase.status == PurchaseStatus.purchased || purchase.status == PurchaseStatus.restored) {
          final ok = await _verifyAndGrantPurchase(purchase);
          if (ok) {
            try {
              await InAppPurchase.instance.completePurchase(purchase);
            } catch (e) {
              debugPrint('[purchaseStream] completePurchase error: $e');
            }
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${purchase.productID} satın alma başarılı!')));
            }
          } else {
            debugPrint('[purchaseStream] purchase verification failed for ${purchase.productID}');
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Satın alma doğrulama başarısız.')));
          }
        } else if (purchase.status == PurchaseStatus.error) {
          debugPrint('[purchaseStream] purchase error: ${purchase.error}');
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Satın alma hatası: ${purchase.error?.message ?? purchase.error}')));
        }
      } catch (e, st) {
        debugPrint('[purchaseStream] handler error: $e\n$st');
      }
    }
  }

  Future<void> _initAll() async {
    try {
      await _checkStoragePermission();
      await _loadStats();
      await _loadLocalScheduledTimes();
      await _fetchNativeScheduledTimes();
      await _loadScheduledTimesFromFirestore();
    } catch (e, st) {
      debugPrint('_initAll error: $e\n$st');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ---------------- Permission helpers ----------------

  Future<void> _checkStoragePermission() async {
    if (!Platform.isAndroid) {
      if (!mounted) return;
      setState(() => _storagePermissionStatus = PermissionStatus.granted);
      return;
    }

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
    } catch (e) {
      debugPrint('_checkStoragePermission error: $e');
      status = PermissionStatus.denied;
    }

    if (!mounted) return;
    setState(() {
      _storagePermissionStatus = status;
    });
  }

  Future<void> _requestStoragePermission() async {
    if (!Platform.isAndroid) {
      if (!mounted) return;
      setState(() => _storagePermissionStatus = PermissionStatus.granted);
      return;
    }

    PermissionStatus status = PermissionStatus.denied;
    try {
      if (Platform.isAndroid && (await _androidTargetIsAtLeast33())) {
        final result = await Permission.photos.request();
        status = result;
      } else {
        var result = await Permission.storage.request();
        status = result;
        if (!status.isGranted && await Permission.manageExternalStorage.isDenied) {
          final manageResult = await Permission.manageExternalStorage.request();
          status = manageResult;
        }
      }
    } catch (e) {
      debugPrint('_requestStoragePermission error: $e');
      status = PermissionStatus.denied;
    }

    if (!mounted) return;
    setState(() {
      _storagePermissionStatus = status;
    });

    if (status.isPermanentlyDenied) {
      _showOpenSettingsDialog();
    }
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

  void _showOpenSettingsDialog() {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("İzin gerekli"),
        content: const Text(
            "Uygulamanın fotoğraflara/medyaya erişebilmesi için izin vermeniz gerekiyor. Ayarlara gidip izinleri açabilirsiniz."),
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

  // ---------------- Existing logic (stats, scheduling, etc.) ----------------

Future<void> _loadStats() async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    _userId = user.uid;
    await saveUserIdToPrefs(_userId!);

    final userDocRef = FirebaseFirestore.instance.collection('users').doc(_userId);
    final userDocCheck = await userDocRef.get();
    if (!userDocCheck.exists) {
      // Create a minimal user document but do NOT set user_money
      await userDocRef.set({
        'createdAt': FieldValue.serverTimestamp(),
        'userId': _userId,
      }, SetOptions(merge: true));
    } else {
      final data = userDocCheck.data();
      // Do not set user_money if missing. Preserve existing behavior for 'customer'.
      if (data != null && data['customer'] == true) {
        _isRuzgarnetCustomer = true;
      }
    }

    // Fotoğraf yedekleme verisi
    double photoGB = 0.0;
    try {
      final photoDoc = await FirebaseFirestore.instance.collection('storage_usage').doc(_userId).get();
      if (photoDoc.exists) {
        final data = photoDoc.data();
        final raw = data == null ? null : data['totalGB'];
        if (raw is num) {
          photoGB = raw.toDouble();
        } else if (raw is String) {
          photoGB = double.tryParse(raw) ?? 0.0;
        } else {
          photoGB = 0.0;
        }
      }
    } catch (e) {
      debugPrint('photoDoc fetch error: $e');
    }

    // Kişi yedekleme
    int contactCount = 0;
    try {
      final contactDoc = await FirebaseFirestore.instance.collection('contacts_backup').doc(_userId).get();
      if (contactDoc.exists) {
        final data = contactDoc.data();
        final contacts = data == null ? null : data['contacts'];
        if (contacts is List) {
          contactCount = contacts.length;
        } else {
          contactCount = 0;
        }
      }
    } catch (e) {
      debugPrint('contactDoc fetch error: $e');
    }

    // user_money çek (okuma only, default to 0.0 in memory if missing)
    double userMoney = 0.0;
    try {
      final userDoc = await userDocRef.get();
      if (userDoc.exists) {
        final data = userDoc.data();
        final rawMoney = data == null ? null : data['user_money'];
        userMoney = (rawMoney is num) ? rawMoney.toDouble() : double.tryParse(rawMoney?.toString() ?? '') ?? 0.0;
      }
    } catch (e) {
      debugPrint('userDoc fetch error: $e');
    }

    if (!mounted) return;
    setState(() {
      _photoGB = photoGB;
      _contactCount = contactCount;
      _userMoney = userMoney;
      _loading = false;
    });
  } catch (e, st) {
    debugPrint('_loadStats unexpected error: $e\n$st');
    if (mounted) setState(() => _loading = false);
  }
}

  String getPhotoSizeString() {
    if (_photoGB == null) return "-";
    if (_photoGB! < 1.0) {
      final mb = _photoGB! * 1024;
      return "${mb.toStringAsFixed(2)} MB";
    } else {
      return "${_photoGB!.toStringAsFixed(2)} GB";
    }
  }

  // ---------------- Scheduling storage (local) ----------------
  Future<void> saveUserIdToPrefs(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('userId', userId);
  }

  Future<void> _loadLocalScheduledTimes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final bh = prefs.getInt('backup_hour');
      final bm = prefs.getInt('backup_minute');
      final rh = prefs.getInt('restore_hour');
      final rm = prefs.getInt('restore_minute');
      final ch = prefs.getInt('contacts_backup_hour');
      final cm = prefs.getInt('contacts_backup_minute');

      if (bh != null && bm != null) {
        if (!mounted) return;
        setState(() {
          _scheduledBackupTime = TimeOfDay(hour: bh, minute: bm);
        });
      }
      if (rh != null && rm != null) {
        if (!mounted) return;
        setState(() {
          _scheduledRestoreTime = TimeOfDay(hour: rh, minute: rm);
        });
      }
      if (ch != null && cm != null) {
        if (!mounted) return;
        setState(() {
          _scheduledContactsBackupTime = TimeOfDay(hour: ch, minute: cm);
        });
      }
    } catch (e) {
      debugPrint('_loadLocalScheduledTimes error: $e');
    }
  }

  Future<void> _saveLocalScheduledContactsBackup(TimeOfDay t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('contacts_backup_hour', t.hour);
    await prefs.setInt('contacts_backup_minute', t.minute);
  }

  Future<void> _removeLocalScheduledContactsBackup() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('contacts_backup_hour');
    await prefs.remove('contacts_backup_minute');
  }

  // ---------------- Firestore helpers for schedules ----------------

  Future<void> _saveScheduledTimeToFirestore(String type, TimeOfDay time) async {
    try {
      if (_userId == null) return;
      final docRef = FirebaseFirestore.instance.collection('user_schedules').doc(_userId);
      await docRef.set({
        type: {'hour': time.hour, 'minute': time.minute}
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Failed to save schedule to Firestore: $e');
    }
  }

  Future<void> _removeScheduledTimeFromFirestore(String type) async {
    try {
      if (_userId == null) return;
      final docRef = FirebaseFirestore.instance.collection('user_schedules').doc(_userId);
      await docRef.update({type: FieldValue.delete()});
    } catch (e) {
      debugPrint('Failed to remove schedule from Firestore: $e');
    }
  }

  Future<void> _loadScheduledTimesFromFirestore() async {
    try {
      if (_userId == null) return;
      final docRef = FirebaseFirestore.instance.collection('user_schedules').doc(_userId);
      final doc = await docRef.get();
      if (!doc.exists) return;
      final data = doc.data();
      if (data == null) return;
      if (data['backup'] != null && data['backup'] is Map) {
        final b = data['backup'] as Map;
        final int hour = (b['hour'] ?? 0) is int ? (b['hour'] ?? 0) as int : int.tryParse((b['hour'] ?? 0).toString()) ?? 0;
        final int minute = (b['minute'] ?? 0) is int ? (b['minute'] ?? 0) as int : int.tryParse((b['minute'] ?? 0).toString()) ?? 0;
        if (!mounted) return;
        setState(() => _scheduledBackupTime = TimeOfDay(hour: hour, minute: minute));
        await _saveLocalScheduledBackup(TimeOfDay(hour: hour, minute: minute));
      }
      if (data['restore'] != null && data['restore'] is Map) {
        final r = data['restore'] as Map;
        final int hour = (r['hour'] ?? 0) is int ? (r['hour'] ?? 0) as int : int.tryParse((r['hour'] ?? 0).toString()) ?? 0;
        final int minute = (r['minute'] ?? 0) is int ? (r['minute'] ?? 0) as int : int.tryParse((r['minute'] ?? 0).toString()) ?? 0;
        if (!mounted) return;
        setState(() => _scheduledRestoreTime = TimeOfDay(hour: hour, minute: minute));
        await _saveLocalScheduledRestore(TimeOfDay(hour: hour, minute: minute));
      }
      if (data['contacts_backup'] != null && data['contacts_backup'] is Map) {
        final c = data['contacts_backup'] as Map;
        final int hour = (c['hour'] ?? 0) is int ? (c['hour'] ?? 0) as int : int.tryParse((c['hour'] ?? 0).toString()) ?? 0;
        final int minute = (c['minute'] ?? 0) is int ? (c['minute'] ?? 0) as int : int.tryParse((c['minute'] ?? 0).toString()) ?? 0;
        if (!mounted) return;
        setState(() => _scheduledContactsBackupTime = TimeOfDay(hour: hour, minute: minute));
        await _saveLocalScheduledContactsBackup(TimeOfDay(hour: hour, minute: minute));
      }
    } catch (e) {
      debugPrint('Failed to load schedules from Firestore: $e');
    }
  }

  // ---------------- Native sync: fetch scheduled times ----------------

  Future<void> _fetchNativeScheduledTimes() async {
    // getScheduledBackup
    try {
      final resp = await platform.invokeMethod('getScheduledBackup');
      if (resp != null && resp is Map) {
        final int? h = resp['hour'] is int ? resp['hour'] as int : int.tryParse(resp['hour']?.toString() ?? '');
        final int? m = resp['minute'] is int ? resp['minute'] as int : int.tryParse(resp['minute']?.toString() ?? '');
        if (h != null && m != null) {
          if (!mounted) return;
          setState(() => _scheduledBackupTime = TimeOfDay(hour: h, minute: m));
          await _saveLocalScheduledBackup(TimeOfDay(hour: h, minute: m));
        }
      }
    } catch (e) {
      debugPrint('getScheduledBackup error: $e');
    }

    // getScheduledRestore
    try {
      final resp = await platform.invokeMethod('getScheduledRestore');
      if (resp != null && resp is Map) {
        final int? h = resp['hour'] is int ? resp['hour'] as int : int.tryParse(resp['hour']?.toString() ?? '');
        final int? m = resp['minute'] is int ? resp['minute'] as int : int.tryParse(resp['minute']?.toString() ?? '');
        if (h != null && m != null) {
          if (!mounted) return;
          setState(() => _scheduledRestoreTime = TimeOfDay(hour: h, minute: m));
          await _saveLocalScheduledRestore(TimeOfDay(hour: h, minute: m));
        }
      }
    } catch (e) {
      debugPrint('getScheduledRestore error: $e');
    }

    // getScheduledContactsBackup
    try {
      final resp = await platform.invokeMethod('getScheduledContactsBackup');
      if (resp != null && resp is Map) {
        final int? h = resp['hour'] is int ? resp['hour'] as int : int.tryParse(resp['hour']?.toString() ?? '');
        final int? m = resp['minute'] is int ? resp['minute'] as int : int.tryParse(resp['minute']?.toString() ?? '');
        if (h != null && m != null) {
          if (!mounted) return;
          setState(() => _scheduledContactsBackupTime = TimeOfDay(hour: h, minute: m));
          await _saveLocalScheduledContactsBackup(TimeOfDay(hour: h, minute: m));
        }
      }
    } catch (e) {
      debugPrint('getScheduledContactsBackup error: $e');
    }
  }

  // ---------------- Contacts auto backup scheduling (calls native) ----------------

  Future<void> _pickContactsBackupTime() async {
    final now = TimeOfDay.now();
    final res = await showTimePicker(
      context: context,
      initialTime: _scheduledContactsBackupTime ?? now,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (res != null) await _scheduleDailyContactsBackup(res);
  }

  Future<void> _scheduleDailyContactsBackup(TimeOfDay time) async {
    if (_userId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Önce giriş yapın.")));
      return;
    }

    setState(() => _isContactsBackupScheduling = true);
    try {
      final resp = await platform.invokeMethod('scheduleDailyContactsBackup', {
        'hour': time.hour,
        'minute': time.minute,
        'userId': _userId,
      });
      if (resp != null) debugPrint("scheduleDailyContactsBackup response: $resp");
      await _saveLocalScheduledContactsBackup(time);
      await _saveScheduledTimeToFirestore('contacts_backup', time);
      if (!mounted) return;
      setState(() {
        _scheduledContactsBackupTime = time;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Günlük rehber yedekleme zamanlandı.")));
    } catch (e) {
      debugPrint("scheduleDailyContactsBackup error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Zamanlama hatası: $e")));
    } finally {
      if (mounted) setState(() => _isContactsBackupScheduling = false);
    }
  }

  Future<void> _cancelScheduledContactsBackup() async {
    setState(() => _isContactsBackupScheduling = true);
    try {
      final resp = await platform.invokeMethod('cancelScheduledContactsBackup', {});
      if (resp != null) debugPrint("cancelScheduledContactsBackup response: $resp");
      await _removeLocalScheduledContactsBackup();
      await _removeScheduledTimeFromFirestore('contacts_backup');
      if (!mounted) return;
      setState(() {
        _scheduledContactsBackupTime = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Zamanlanmış rehber yedekleme iptal edildi.")));
    } catch (e) {
      debugPrint("cancelScheduledContactsBackup error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("İptal hatası: $e")));
    } finally {
      if (mounted) setState(() => _isContactsBackupScheduling = false);
    }
  }
Future<void> _ensureUserDocHasUserMoney(String uid) async {
  final userDoc = FirebaseFirestore.instance.collection('users').doc(uid);
  try {
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final snapshot = await transaction.get(userDoc);
      if (!snapshot.exists) {
        // Eğer doc yoksa oluştur ve user_money ile customer alanlarını ekle
        transaction.set(userDoc, {
          'user_money': 0,
          'customer': true,
        }, SetOptions(merge: true));
      } else {
        final data = snapshot.data();
        final hasMoney = data != null && data.containsKey('user_money');
        // Eğer user_money yoksa ekle; her durumda customer:true olarak işaretle
        final Map<String, Object?> toSet = {};
        if (!hasMoney) toSet['user_money'] = 0;
        toSet['customer'] = true;
        if (toSet.isNotEmpty) transaction.set(userDoc, toSet, SetOptions(merge: true));
      }
    });
    debugPrint('[customerCheck] ensured users/$uid has user_money and customer=true');
  } catch (e, st) {
    debugPrint('[customerCheck] _ensureUserDocHasUserMoney error: $e\n$st');
    rethrow;
  }
}
  // ---------------- Backup scheduling (calls native) ----------------

  Future<void> _saveLocalScheduledBackup(TimeOfDay t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('backup_hour', t.hour);
    await prefs.setInt('backup_minute', t.minute);
  }

  Future<void> _removeLocalScheduledBackup() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('backup_hour');
    await prefs.remove('backup_minute');
  }

  Future<void> _saveLocalScheduledRestore(TimeOfDay t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('restore_hour', t.hour);
    await prefs.setInt('restore_minute', t.minute);
  }

  Future<void> _removeLocalScheduledRestore() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('restore_hour');
    await prefs.remove('restore_minute');
  }

  Future<void> _pickBackupTime() async {
    final now = TimeOfDay.now();
    final res = await showTimePicker(
      context: context,
      initialTime: _scheduledBackupTime ?? now,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (res != null) await _scheduleDailyBackup(res);
  }

  Future<void> _scheduleDailyBackup(TimeOfDay time) async {
    if (_userId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Önce giriş yapın.")));
      return;
    }

    setState(() => _isBackupScheduling = true);
    try {
      final resp = await platform.invokeMethod('scheduleDailyBackup', {
        'hour': time.hour,
        'minute': time.minute,
        'userId': _userId,
      });
      if (resp != null) debugPrint("scheduleDailyBackup response: $resp");
      await _saveLocalScheduledBackup(time);
      await _saveScheduledTimeToFirestore('backup', time);
      if (!mounted) return;
      setState(() {
        _scheduledBackupTime = time;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Günlük yedekleme zamanlandı.")));
    } catch (e) {
      debugPrint("scheduleDailyBackup error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Zamanlama hatası: $e")));
    } finally {
      if (mounted) setState(() => _isBackupScheduling = false);
    }
  }

  Future<void> _cancelScheduledBackup() async {
    setState(() => _isBackupScheduling = true);
    try {
      final resp = await platform.invokeMethod('cancelScheduledBackup', {});
      if (resp != null) debugPrint("cancelScheduledBackup response: $resp");
      await _removeLocalScheduledBackup();
      await _removeScheduledTimeFromFirestore('backup');
      if (!mounted) return;
      setState(() {
        _scheduledBackupTime = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Zamanlanmış yedekleme iptal edildi.")));
    } catch (e) {
      debugPrint("cancelScheduledBackup error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("İptal hatası: $e")));
    } finally {
      if (mounted) setState(() => _isBackupScheduling = false);
    }
  }

  Future<void> _startImmediateBackup() async {
    if (_userId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Önce giriş yapın.")));
      return;
    }
    if (!(_storagePermissionStatus?.isGranted ?? false)) {
      await _requestStoragePermission();
      if (!(_storagePermissionStatus?.isGranted ?? false)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Fotoğraflara erişim izni gerekli.")));
        }
        return;
      }
    }
    try {
      final resp = await platform.invokeMethod('startImmediateBackup', {
        'userId': _userId,
      });
      if (resp != null) debugPrint("startImmediateBackup response: $resp");
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Yedekleme başlatıldı.")));
    } catch (e) {
      debugPrint("startImmediateBackup error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Başlatma hatası: $e")));
    }
  }

  // ---------------- Restore scheduling (calls native) ----------------

  Future<void> _pickRestoreTime() async {
    final now = TimeOfDay.now();
    final res = await showTimePicker(
      context: context,
      initialTime: _scheduledRestoreTime ?? now,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (res != null) await _scheduleDailyRestore(res);
  }

  Future<void> _scheduleDailyRestore(TimeOfDay time) async {
    if (_userId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Önce giriş yapın.")));
      return;
    }
    setState(() => _isRestoreScheduling = true);
    try {
      final resp = await platform.invokeMethod('scheduleDailyRestore', {
        'hour': time.hour,
        'minute': time.minute,
        'userId': _userId,
      });
      if (resp != null) debugPrint("scheduleDailyRestore response: $resp");
      await _saveLocalScheduledRestore(time);
      await _saveScheduledTimeToFirestore('restore', time);
      if (!mounted) return;
      setState(() {
        _scheduledRestoreTime = time;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Günlük geri yükleme zamanlandı.")));
    } catch (e) {
      debugPrint("scheduleDailyRestore error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Zamanlama hatası: $e")));
    } finally {
      if (mounted) setState(() => _isRestoreScheduling = false);
    }
  }

  Future<void> _cancelScheduledRestore() async {
    setState(() => _isRestoreScheduling = true);
    try {
      final resp = await platform.invokeMethod('cancelScheduledRestore', {});
      if (resp != null) debugPrint("cancelScheduledRestore response: $resp");
      await _removeLocalScheduledRestore();
      await _removeScheduledTimeFromFirestore('restore');
      if (!mounted) return;
      setState(() {
        _scheduledRestoreTime = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Zamanlanmış geri yükleme iptal edildi.")));
    } catch (e) {
      debugPrint("cancelScheduledRestore error: $e");
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("İptal hatası: $e")));
    } finally {
      if (mounted) setState(() => _isRestoreScheduling = false);
    }
  }

  Future<void> _applyGiftToUserTransaction(String uid, double amount) async {
    final userDoc = FirebaseFirestore.instance.collection('users').doc(uid);
    debugPrint('[customerCheck] _applyGiftToUserTransaction START uid=$uid amount=$amount');

    try {
      debugPrint('[customerCheck] transaction attempt at ${DateTime.now().toIso8601String()}');

      await FirebaseFirestore.instance.runTransaction((transaction) async {
        debugPrint('[customerCheck] transaction callback entered for uid=$uid');

        final snapshot = await transaction.get(userDoc);
        debugPrint('[customerCheck] snapshot.exists=${snapshot.exists}');

        double currentMoney = 0.0;
        if (snapshot.exists) {
          final data = snapshot.data();
          debugPrint('[customerCheck] snapshot.data=${data}');
          final raw = data == null ? null : data['user_money'];
          debugPrint('[customerCheck] raw user_money value: $raw (type: ${raw.runtimeType})');

          if (raw is num) {
            currentMoney = raw.toDouble();
          } else if (raw is String) {
            currentMoney = double.tryParse(raw) ?? 0.0;
            debugPrint('[customerCheck] parsed string user_money -> $currentMoney');
          } else if (raw == null) {
            currentMoney = 0.0;
            debugPrint('[customerCheck] user_money is null, defaulting to 0.0');
          } else {
            currentMoney = 0.0;
            debugPrint('[customerCheck] unexpected user_money type (${raw.runtimeType}), defaulting to 0.0');
          }
        } else {
          debugPrint('[customerCheck] document does not exist, will create with initial money');
        }

        final newMoney = currentMoney + amount;
        debugPrint('[customerCheck] computed newMoney = $currentMoney + $amount = $newMoney');

        transaction.set(userDoc, {
          'user_money': newMoney,
          'customer': true,
        }, SetOptions(merge: true));

        debugPrint('[customerCheck] transaction.set queued for uid=$uid (newMoney=$newMoney, customer=true)');
      });

      try {
        final after = await userDoc.get();
        debugPrint('[customerCheck] transaction committed, doc after: ${after.exists ? after.data() : 'NOT_EXISTS'}');
      } catch (e, st) {
        debugPrint('[customerCheck] WARNING: could not read doc after transaction: $e\n$st');
      }

      debugPrint('[customerCheck] Firestore transaction success: +$amount for $uid');
    } on FirebaseException catch (fe) {
      debugPrint('[customerCheck] FirebaseException during transaction: code=${fe.code} message=${fe.message}');
      debugPrint('[customerCheck] FirebaseException details: ${fe.stackTrace}');
      rethrow;
    } catch (e, st) {
      debugPrint('[customerCheck] Firestore transaction error: $e\n$st');
      rethrow;
    } finally {
      debugPrint('[customerCheck] _applyGiftToUserTransaction END uid=$uid');
    }
  }

  // ---------------- Rüzgarnet müşteri kontrolü ----------------
 Future<void> _customerCheckDialog() async {
  final phoneController = TextEditingController();

  String normalizePhoneDigits(String input) {
    final digitsOnly = input.replaceAll(RegExp(r'\D'), '');
    var n = digitsOnly;
    if (n.startsWith('0090')) {
      n = n.substring(4);
    } else if (n.startsWith('90')) {
      n = n.substring(2);
    } else if (n.startsWith('0')) {
      n = n.substring(1);
    }
    return n;
  }

  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text("Rüzgarnet Müşterisi misiniz?"),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text("Telefon numaranızı girin:"),
          TextField(
            controller: phoneController,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(hintText: "Telefon Numarası"),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text("İptal")),
        ElevatedButton(
          onPressed: _isCustomerCheckLoading
              ? null
              : () async {
                  final rawPhone = phoneController.text.trim();
                  if (rawPhone.isEmpty) return;

                  if (_userId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Önce giriş yapın.")));
                    return;
                  }

                  final normalized = normalizePhoneDigits(rawPhone);

                  // Basic validation: expect 10 digits (Turkish local number like 5xxxxxxxxx)
                  if (normalized.length != 10) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Geçersiz telefon numarası. Lütfen 10 haneli numara girin (örn. 5xxxxxxxxx, ya da 0/90 ile başlayarak girin).")));
                    }
                    return;
                  }

                  // Prepare variants to query Firestore (some users may have stored with 0/90/0090)
                  final variants = <String>[
                    normalized,
                    '0$normalized',
                    '90$normalized',
                    '0090$normalized',
                  ];

                  setState(() => _isCustomerCheckLoading = true);
                  debugPrint('[customerCheck] start - normalized phone: $normalized (raw: $rawPhone)');

                  final urlString = 'http://crm.ruzgarnet.site/api/customerrcheck';
                  final url = Uri.parse(urlString);

                  final headers = {
                    'Content-Type': 'application/json',
                    'Accept': 'application/json',
                  };

                  final bodyMap = {
                    // Send normalized phone (without leading 0 or 90) to the API
                    'phone': normalized,
                  };

                  try {
                    debugPrint('[customerCheck] POST -> $url');
                    debugPrint('[customerCheck] request body: ${jsonEncode(bodyMap)}');

                    final response = await http
                        .post(url, headers: headers, body: jsonEncode(bodyMap))
                        .timeout(const Duration(seconds: 15));

                    debugPrint('[customerCheck] response status: ${response.statusCode}');
                    debugPrint('[customerCheck] response body: ${response.body}');

                    final body = response.body.isNotEmpty ? jsonDecode(response.body) as Map<String, dynamic> : {};

                    final bool customerFound = body['customer_found'] == true ||
                        (body['message']?.toString().toLowerCase().contains('müşteri bulundu') == true) ||
                        response.statusCode == 200;

                    final bool giftGiven = body['gift_given'] == true ||
                        (body['gift_amount'] != null && (body['gift_amount'] as num) > 0) ||
                        (body['message']?.toString().contains('20GB') ?? false) ||
                        (body['message']?.toString().toLowerCase().contains('hediye') ?? false);

                    final int addAmount = (body['gift_amount'] is num) ? (body['gift_amount'] as num).toInt() : 20;
                    final message = body['message']?.toString() ?? (response.statusCode == 404 ? 'Müşteri bulunamadı.' : '');

                    final userDocRef = FirebaseFirestore.instance.collection('users').doc(_userId);

                    if (response.statusCode == 200 && customerFound) {
                      if (giftGiven) {
                        // NEW: global check - if another user already used this phone as gift_phone
                        try {
                          // Query gift_phone with variants using whereIn
                          final giftPhoneQuery = await FirebaseFirestore.instance
                              .collection('users')
                              .where('gift_phone', whereIn: variants)
                              .get();

                          // Query phone field with variants using whereIn
                          final phoneFieldQuery = await FirebaseFirestore.instance
                              .collection('users')
                              .where('phone', whereIn: variants)
                              .get();

                          bool usedByOther = false;

                          for (final doc in giftPhoneQuery.docs) {
                            if (doc.id != _userId) {
                              usedByOther = true;
                              break;
                            }
                          }

                          if (!usedByOther) {
                            for (final doc in phoneFieldQuery.docs) {
                              if (doc.id != _userId) {
                                final data = doc.data() as Map<String, dynamic>? ?? {};
                                if (data['customer'] == true || (data['gift_phone'] != null) || (data['gift_amount'] != null)) {
                                  usedByOther = true;
                                  break;
                                }
                              }
                            }
                          }

                          if (usedByOther) {
                            if (mounted) {
                              await showDialog(
                                context: context,
                                builder: (dctx) => AlertDialog(
                                  title: const Text("Hata"),
                                  content: const Text("Bu telefon numarası ile hediye zaten kullanılmış."),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.of(dctx).pop(), child: const Text("Tamam")),
                                  ],
                                ),
                              );
                            }
                            return;
                          }
                        } catch (e, st) {
                          debugPrint('[customerCheck] global gift_phone check failed: $e\n$st');
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Hediye kontrolü sırasında hata: $e')));
                          return;
                        }

                        // If not used by other, proceed to apply gift to current user
                        try {
                          // Ensure current user's doc isn't already marked with same gift_phone (redundant but safe)
                          final userDoc = await userDocRef.get();
                          final userData = userDoc.exists ? userDoc.data() as Map<String, dynamic>? : null;
                          final existingGiftPhoneRaw = userData == null ? null : (userData['gift_phone']?.toString() ?? '');
                          final existingGiftPhone = existingGiftPhoneRaw != null && existingGiftPhoneRaw.isNotEmpty ? normalizePhoneDigits(existingGiftPhoneRaw) : null;

                          if (existingGiftPhone != null && existingGiftPhone == normalized) {
                            // Already used by this user
                            if (mounted) {
                              await showDialog(
                                context: context,
                                builder: (dctx) => AlertDialog(
                                  title: const Text("Hediye Kullanıldı"),
                                  content: const Text("Bu telefon numarası ile hediye zaten kullanılmış."),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.of(dctx).pop(), child: const Text("Tamam")),
                                  ],
                                ),
                              );
                              setState(() => _isRuzgarnetCustomer = true);
                              if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                            }
                            return;
                          }

                          // Apply gift transactionally
                          await _applyGiftToUserTransaction(_userId!, addAmount.toDouble());
                          // mark gift_phone and gift_amount (store normalized to keep consistency)
                          await userDocRef.set({
                            'gift_phone': normalized,
                            'gift_amount': addAmount,
                            'customer': true,
                          }, SetOptions(merge: true));

                          setState(() {
                            _isRuzgarnetCustomer = true;
                            _userMoney = (_userMoney ?? 0) + addAmount;
                          });

                          if (mounted) {
                            await showDialog(
                              context: context,
                              builder: (dctx) => AlertDialog(
                                title: const Text("Hediye Uygulandı"),
                                content: Text(message.isNotEmpty ? message : '$addAmount GB hediye eklendi.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.of(dctx).pop(), child: const Text("Tamam")),
                                ],
                              ),
                            );
                            if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                          }
                        } catch (e) {
                          debugPrint('[customerCheck] failed to apply gift transaction: $e');
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Hediye uygulanırken hata: $e')));
                        }
                      } else {
                        // No gift, just ensure user doc has customer true
                        try {
                          await _ensureUserDocHasUserMoney(_userId!);
                          setState(() => _isRuzgarnetCustomer = true);
                          if (mounted) {
                            await showDialog(
                              context: context,
                              builder: (dctx) => AlertDialog(
                                title: const Text("Müşteri Onayı"),
                                content: Text(message.isNotEmpty ? message : 'Müşteri bulundu.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.of(dctx).pop(), child: const Text("Tamam")),
                                ],
                              ),
                            );
                            if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                          }
                          debugPrint('[customerCheck] ensured users/$_userId exists with user_money and set customer=true');
                        } catch (e, st) {
                          debugPrint('[customerCheck] Firestore ensure/set error: $e\n$st');
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Müşteri işaretlenirken hata: $e')));
                        }
                      }
                    } else if (response.statusCode == 404 || !customerFound) {
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message.isNotEmpty ? message : 'Müşteri bulunamadı.')));
                    } else {
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message.isNotEmpty ? message : 'Kontrol başarısız.')));
                      debugPrint('[customerCheck] unexpected response: status=${response.statusCode} body=$body');
                    }
                  } on TimeoutException catch (e, st) {
                    debugPrint('[customerCheck] request timeout: $e\n$st');
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('İstek zaman aşımına uğradı.')));
                  } catch (e, st) {
                    debugPrint('[customerCheck] request error: $e\n$st');
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İstek hatası: $e')));
                  } finally {
                    try {
                      if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                    } catch (_) {}
                    if (mounted) setState(() => _isCustomerCheckLoading = false);
                    debugPrint('[customerCheck] finished');
                  }
                },
          child: _isCustomerCheckLoading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text("Onayla"),
        ),
      ],
    ),
  );
}
  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    final Color accentBlue = const Color(0xFF3387F5);
    final Color accentGreen = const Color(0xFF00C29A);
    final Color accentPurple = const Color(0xFF8B5FF8);
    final Color textDark = const Color(0xFF1A2340);
    final Color shadowColor = Colors.black.withOpacity(0.07);

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_userId == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Giriş yapılmamış. Lütfen giriş yapın.'),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () {
                // navigate to login if you have one
              },
              child: const Text('Giriş Yap'),
            ),
          ],
        ),
      );
    }

   return SafeArea(
  child: Container(
    color: Colors.transparent,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 0),
    child: LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // --- GIFT BUTTON : moved to the top as requested ---
     NeonSnakeBorder(
  colors: const [Color(0xFF34E89E), Color(0xFF00C29A)],
  strokeWidth: 3.0,
  cornerRadius: 40.0,
  headFraction: 0.14,
  segmentFraction: 0.06,
  headThickness: 6.0,
  duration: const Duration(seconds: 3),
  child: SizedBox(
    height: 55, // artırsanız border'ın kırpılmasını engellersiniz
    child: ElevatedButton.icon(
      icon: const Icon(Icons.card_giftcard),
      label: const Text('Rüzgarnet Müşterisiyim! 20GB Hediye Al'),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF062031),
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        elevation: 6,
      ),
      onPressed: _isCustomerCheckLoading
          ? null
          : () {
              if (_isRuzgarnetCustomer) {
                showDialog(
                  context: context,
                  barrierColor: Colors.black54,
                  builder: (dctx) => AlertDialog(
                    title: const Text("Hediye Kullanıldı"),
                    content: const Text("Bu hesap için hediye zaten kullanılmış."),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(dctx).pop(), child: const Text("Tamam")),
                    ],
                  ),
                );
                return;
              }
              _customerCheckDialog();
            },
    ),
  ),
),

             

              // USER MONEY CARD (neon style unified)
              StreamBuilder<DocumentSnapshot>(
                stream: FirebaseFirestore.instance.collection('users').doc(_userId).snapshots(),
                builder: (context, snapshot) {
                  double userMoney = 0.0;
                  if (snapshot.hasData && snapshot.data!.exists) {
                    final data = snapshot.data!.data() as Map<String, dynamic>?;
                    final rawMoney = data?['user_money'];
                    userMoney = (rawMoney is num) ? rawMoney.toDouble() : double.tryParse(rawMoney?.toString() ?? '') ?? 0.0;
                  } else if (_userMoney != null) {
                    userMoney = _userMoney!;
                  }

                  return Transform.scale(
                    scale: 1,
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 0),
                      child: NeonCard(
  dateText: '',
  title: "Yedeklenen Fotoğraf Boyutu",
  subtitle: getPhotoSizeString(),
  icon: Icons.photo_library_rounded,
 topGradient: const LinearGradient( begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFA0D6), Color(0xFFFF6FBF)],  ),
  rightPillText: "${truncateTo2(userMoney).toStringAsFixed(2)} GB",
  rightPillSubtext: "Kalan",
  shadowColor: shadowColor,
  onTap: null,
),
                    ),
                  );
                },
              ),

              const SizedBox(height: 4),

              // Contacts count card
              Transform.scale(
                scale: 1,
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 0),
                  child: NeonCard(
                    dateText: '',
                    title: "Yedeklenen Kişi Sayısı",
                    subtitle: _contactCount?.toString() ?? "-",
                    icon: Icons.contacts_rounded,
                    topGradient: neonGradient,
                    shadowColor: shadowColor,
                    onTap: null,
                  ),
                ),
              ),
              SizedBox(height:4),
            NeonCard(
  dateText: '',
  title: "Ekstra Depolama Satın Al",
  subtitle: "Daha fazla fotoğraf yedeklemek için ek GB satın alabilirsin.",
  icon: Icons.shopping_cart,
  topGradient: const LinearGradient(colors: [Color(0xFFFFA726), Color(0xFFFF7043)]),
  shadowColor: shadowColor,
  rightAction: ElevatedButton.icon(
    icon: const Icon(Icons.credit_card, size: 20),
    label: const Text("Satın Al"),
    style: ElevatedButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: Colors.black,
side: const BorderSide(color: Color(0xFFFFA726), width: 2.5), // turuncu çerçeve
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(40),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      elevation: 0,
    ),
    onPressed: () async {
      try {
        await showDialog(context: context, builder: (ctx) => const PurchaseDialog());
      } catch (e, st) {
        debugPrint('[PurchaseDialog] showDialog error: $e\n$st');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Satın alma ekranı açılamadı: $e')),
          );
        }
      }
    },
  ),
),
              const SizedBox(height: 5),
              // Backup scheduling card
           NeonCard(
  dateText: '',
  title: "Otomatik Günlük Fotoğraf Yedekleme",
  subtitle: _scheduledBackupTime == null
      ? "Henüz zamanlanmadı"
      : "Günlük: ${_scheduledBackupTime!.hour.toString().padLeft(2, '0')}:${_scheduledBackupTime!.minute.toString().padLeft(2, '0')}",
  icon: Icons.cloud_upload,
  topGradient: LinearGradient(colors: [accentBlue.withOpacity(0.9), accentBlue.withOpacity(0.6)]),
  shadowColor: shadowColor,
  rightAction: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ElevatedButton(
        onPressed: _isBackupScheduling ? null : _pickBackupTime,
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(58, 24), // daha küçük dokunma hedefi
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
shape: RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(20),
  side: BorderSide(color: accentBlue, width: 2.0),
),          elevation: 0,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: const VisualDensity(vertical: -2),
        ),
        child: Text(
          _scheduledBackupTime == null ? "Zamanla" : "Değiştir",
          style: const TextStyle(fontSize: 14),
        ),
      ),

      const SizedBox(height: 6),

      OutlinedButton(
        onPressed: (_scheduledBackupTime != null && !_isBackupScheduling) ? _cancelScheduledBackup : null,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 26), // eşit boyutta iptal butonu
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          side: BorderSide(color: Colors.red.shade300, width: 1.2),
          foregroundColor: Colors.red,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: const VisualDensity(vertical: -2),
        ),
        child: const Text(
          "İptal",
          style: TextStyle(fontSize: 14, color: Colors.red, fontWeight: FontWeight.w600),
        ),
      ),
    ],
  ),
),

              const SizedBox(height: 8),

              // Contacts scheduling card
 // Replace the Contacts scheduling NeonCard rightAction block with this corrected code.
NeonCard(
  dateText: '',
  title: "Otomatik Günlük Rehber Yedekleme",
  subtitle: _scheduledContactsBackupTime == null
      ? "Henüz zamanlanmadı"
      : "Günlük: ${_scheduledContactsBackupTime!.hour.toString().padLeft(2, '0')}:${_scheduledContactsBackupTime!.minute.toString().padLeft(2, '0')}",
  icon: Icons.contacts_rounded,
  topGradient: LinearGradient(colors: [accentGreen.withOpacity(0.9), accentGreen.withOpacity(0.6)]),
  shadowColor: shadowColor,
  rightAction: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ElevatedButton(
        onPressed: _isContactsBackupScheduling ? null : _pickContactsBackupTime,
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(48, 26),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: accentGreen, width: 2.0),
          ),
          elevation: 0,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: const VisualDensity(vertical: -2),
        ),
        child: Text(
          _scheduledContactsBackupTime == null ? "Zamanla" : "Değiştir",
          style: const TextStyle(fontSize: 14),
        ),
      ),

      const SizedBox(height: 6),

      OutlinedButton(
        onPressed: (_scheduledContactsBackupTime != null && !_isContactsBackupScheduling) ? _cancelScheduledContactsBackup : null,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 26),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          side: BorderSide(color: Colors.red.shade300, width: 1.2),
          foregroundColor: Colors.red,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: const VisualDensity(vertical: -2),
        ),
        child: const Text(
          "İptal",
          style: TextStyle(fontSize: 14, color: Colors.red, fontWeight: FontWeight.w600),
        ),
      ),
    ],
  ),
),

              // ekstra alt boşluk (taşmayı engellemek için)
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    ),
  ),
);
  }
}

// ---------------- Helpers & Widgets ----------------

double truncateTo2(double v) => (v * 100).truncateToDouble() / 100;

/// NeonStarButton: pill button with neon ring and rotating stars around it.
class NeonStarButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool enabled;
  final double height;
  final Color ringColor;
  final Color starColor;
  final Duration duration;

  const NeonStarButton({
    Key? key,
    required this.label,
    this.icon,
    this.onPressed,
    this.enabled = true,
    this.height = 50,
    this.ringColor = const Color(0xFF33A8FF),
    this.starColor = const Color(0xFFFFF176),
    this.duration = const Duration(seconds: 5),
  }) : super(key: key);

  @override
  State<NeonStarButton> createState() => _NeonStarButtonState();
}

class _NeonStarButtonState extends State<NeonStarButton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _angleAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)..repeat();
    _angleAnim = Tween<double>(begin: 0, end: 2 * math.pi).animate(CurvedAnimation(parent: _controller, curve: Curves.linear));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0 ? constraints.maxWidth : 320.0;
      final height = widget.height;
      return SizedBox(
        width: width,
        height: height + 30, // room for ring & stars
        child: AnimatedBuilder(
          animation: _angleAnim,
          builder: (context, _) {
            return Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size(width, height + 30),
                  painter: _NeonStarPainter(
                    angle: _angleAnim.value,
                    ringColor: widget.ringColor,
                    starColor: widget.starColor,
                    starCount: 10,
                    glow: true,
                  ),
                ),
                Positioned(
                  top: 15,
                  child: SizedBox(
                    width: width - 36,
                    height: height,
                    child: ElevatedButton.icon(
                      icon: widget.icon != null ? Icon(widget.icon, size: 20) : const SizedBox.shrink(),
                      label: Text(
                        widget.label,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: widget.enabled ? const Color(0xFF062031) : Colors.grey.shade800,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        elevation: 8,
                        shadowColor: widget.ringColor.withOpacity(0.6),
                      ),
                      onPressed: widget.enabled ? widget.onPressed : null,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    });
  }
}

class _NeonStarPainter extends CustomPainter {
  final double angle;
  final Color ringColor;
  final Color starColor;
  final int starCount;
  final bool glow;

  _NeonStarPainter({
    required this.angle,
    required this.ringColor,
    required this.starColor,
    this.starCount = 8,
    this.glow = true,
  });

  Path _starPath(Offset center, double outerR, double innerR, int points) {
    final Path path = Path();
    final double step = math.pi / points;
    for (int i = 0; i < points * 2; i++) {
      final double r = (i % 2 == 0) ? outerR : innerR;
      final double a = i * step - math.pi / 2;
      final Offset p = Offset(center.dx + r * math.cos(a), center.dy + r * math.sin(a));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = (size.height) / 2 + 2;
    final rx = (size.width - 72) / 2;
    final ry = (size.height - 72) / 2;
    final r = math.min(rx, ry);

    // Neon ring
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..shader = RadialGradient(
        colors: [ringColor.withOpacity(0.18), ringColor.withOpacity(0.06)],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r + 8))
      ..maskFilter = glow ? const MaskFilter.blur(BlurStyle.normal, 10) : null
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(Offset(cx, cy), r + 6, ringPaint);

    // Inner subtle halo
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = ringColor.withOpacity(0.25)
      ..maskFilter = glow ? const MaskFilter.blur(BlurStyle.normal, 6) : null;
    canvas.drawCircle(Offset(cx, cy), r + 2, halo);

    // Draw rotating stars
    final starPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = RadialGradient(
        colors: [Colors.white, starColor.withOpacity(0.95)],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: 12));

    final starGlow = Paint()
      ..style = PaintingStyle.fill
      ..color = starColor.withOpacity(0.28)
      ..maskFilter = glow ? const MaskFilter.blur(BlurStyle.normal, 8) : null;

    for (int i = 0; i < starCount; i++) {
      final double pct = i / starCount;
      final double a = angle + pct * 2 * math.pi;
      // radius offset to give a slightly elliptical orbit
      final double px = cx + (r + 10) * math.cos(a) * 1.0;
      final double py = cy + (r + 10) * math.sin(a) * 0.8;
      final double starOuter = 6.0 + (math.sin(angle * 3 + i) + 1.0) * 1.8; // slight pulsate
      final double starInner = starOuter * 0.45;
      final path = _starPath(Offset(px, py), starOuter, starInner, 5);
      // draw glow under star
      canvas.drawPath(path.shift(const Offset(0, 0)), starGlow);
      // tint based on position to create twinkle
      final double tw = (0.6 + 0.4 * (0.5 + 0.5 * math.sin(angle * 2 + i))).clamp(0.2, 1.0);
      final Paint p = Paint()
        ..style = PaintingStyle.fill
        ..color = Color.lerp(Colors.white, starColor, 0.6)!.withOpacity(tw)
        ..maskFilter = glow ? const MaskFilter.blur(BlurStyle.normal, 4) : null;
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _NeonStarPainter old) {
    return old.angle != angle || old.ringColor != ringColor || old.starColor != starColor;
  }
}

/// Reusable Neon card widget matching the design in the screenshot.
/// - Top gradient band with optional dateText and title
/// - Circular avatar/ikon overlapping seam on left
/// - Bottom white area with subtitle on left and optional right pill or rightAction
class NeonCard extends StatelessWidget {
  final String dateText;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color textColor;
  final Gradient? topGradient;
  final Color shadowColor;
  final double borderRadius;
  final double topBandHeight;
  final double topbannerHeight;
  final double topbannerrHeight;
  final double avatarRadius;
  final double bottomHeight; // YENİ: alt bölüm yüksekliği
  final Widget? rightAction;
  final String? rightPillText;
  final String? rightPillSubtext;
  final VoidCallback? onTap;
  

  const NeonCard({
    Key? key,
    this.dateText = '',
    required this.title,
    this.subtitle = '',
    required this.icon,
    this.topGradient,
    this.shadowColor = const Color(0x0f000000),
    this.borderRadius = 40,
    this.topBandHeight = 56,
    this.topbannerHeight = 45,
    this.topbannerrHeight = 55,
    this.avatarRadius = 32,
        this.textColor = Colors.black87, // varsayılan metin rengi

    this.bottomHeight = 77, // default eski değeri korur; küçültmek için çağrıda ver
    this.rightAction,
    this.rightPillText,
    this.rightPillSubtext,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final double leftPadding = avatarRadius * 2 + 18; // avatar'a göre otomatik ayarlanıyor

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [ BoxShadow(color: shadowColor, blurRadius: 14, offset: const Offset(0,6)) ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top band
                  Container(
                    height: topbannerHeight,
                    width: double.infinity,
                    padding: EdgeInsets.only(left: leftPadding, right: 14),
                    decoration: BoxDecoration(gradient: topGradient ?? neonGradient),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (dateText.isNotEmpty)
                          Text(dateText, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        if (dateText.isNotEmpty) const SizedBox(height: 4),
                        Text(title.toUpperCase(),
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),

                  // Bottom white area — şimdi parametre olan bottomHeight kullanılıyor
                  Container(
                    height: topbannerrHeight,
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
                                Text(subtitle,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)), // küçültülebilir
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        // sağ pill veya buton
                        if (rightPillText != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: const Color(0xFFFFB3D9), // soft pembe kenarlık
                      width: 3.0,
                    ),
  boxShadow: [ BoxShadow(color: shadowColor, blurRadius: 6, offset: const Offset(0,2)) ],
),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(rightPillText!, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green)),
                                if (rightPillSubtext != null)
                                  Text(rightPillSubtext!, style: const TextStyle(fontSize: 11, color: Colors.black)),
                              ],
                            ),
                          )
                        else if (rightAction != null)
                          rightAction!
                        else
                          const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ],
              ),

              // Avatar overlap
              Positioned(
                left: 16,
                top: topBandHeight - avatarRadius,
                child: Container(
                  width: avatarRadius * 2,
                  height: avatarRadius * 2,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: [
                    BoxShadow(color: shadowColor.withOpacity(0.18), blurRadius: 10, offset: const Offset(0,6))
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