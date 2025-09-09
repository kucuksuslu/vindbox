// StoragePage with paginated lazy-loading of device images.
// - Initially loads last 30 images, then loads more as the user scrolls.
// - Groups images by month for display (keeps your existing UI).
// - Fast incremental loading to avoid fetching entire gallery at once.

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const LinearGradient neonGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [
    Color(0xFF6121FF),
    Color(0xFFFD1DFF),
  ],
);
const LinearGradient neonrGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF34E89E), Color(0xFF00C29A)],
);
const LinearGradient orangeGradient = LinearGradient(
  colors: [Color(0xFFFFA726), Color(0xFFFF7043)],
);

class StoragePage extends StatefulWidget {
  const StoragePage({super.key});

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  // Flat list used for incremental loading
  final List<AssetEntity> _allImages = [];

  // Grouped display by month
  Map<String, List<AssetEntity>> _imagesByMonth = {};
  AssetEntity? _selectedImage;
  File? _selectedFile;
  String? _uploadedUrl;
  bool _isUploading = false;
  String? _uploadError;

  // Toplu yükleme
  bool _isBulkUploading = false;
  int _bulkProgress = 0;
  int _bulkTotal = 0;
  int _bulkUploadedBytes = 0;
  double _bulkUploadedGB = 0.0;

  // İptal desteği
  bool _cancelBulk = false;
  bool _bulkCancelled = false;

  // İzin durumu
  PermissionState? _permissionState;
  bool _checkingPermission = true;

  // Pagination state
  int _currentPage = 0;
  final int _pageSize = 30; // initially load 30, then more pages
  bool _hasMore = true;
  bool _isLoadingMore = false;

  // Scroll controller for images list (to detect near-bottom)
  late final ScrollController _listScrollController;

  static const platform = MethodChannel('wasabi_upload');
  String? _userId;
  bool _localeInitialized = false;

  @override
  void initState() {
    super.initState();
    _listScrollController = ScrollController()..addListener(_onScroll);
    _initializeLocaleAndLoad();
  }

  @override
  void dispose() {
    _listScrollController.removeListener(_onScroll);
    _listScrollController.dispose();
    super.dispose();
  }

  Future<void> _initializeLocaleAndLoad() async {
    if (!_localeInitialized) {
      await initializeDateFormatting('tr', null);
      _localeInitialized = true;
    }
    await _getUserId();
    await _checkPermissionStatus();
  }

  Future<void> _getUserId() async {
    final user = FirebaseAuth.instance.currentUser;
    setState(() {
      _userId = user?.uid;
    });
  }

  // İzin durumunu kontrol et (gerekirse kullanıcıya buton göstereceğiz)
  Future<void> _checkPermissionStatus() async {
    setState(() {
      _checkingPermission = true;
    });

    final ps = await PhotoManager.requestPermissionExtend();

    setState(() {
      _permissionState = ps;
      _checkingPermission = false;
    });

    if (ps.isAuth) {
      await _loadInitialImages(); // değişiklik: paginated initial load
      await _loadStorageUsed();
    }
  }

  // "İzin Ver" butonu için
  Future<void> _requestPermission() async {
    final ps = await PhotoManager.requestPermissionExtend();
    setState(() {
      _permissionState = ps;
    });
    if (ps.isAuth) {
      await _loadInitialImages();
      await _loadStorageUsed();
    }
  }

  // "Ayarları Aç" butonu için (kalıcı reddedildiyse)
  Future<void> _openAppSettings() async {
    await PhotoManager.openSetting();
  }

  // Sınırlı erişim (Limited) ise daha fazla fotoğraf seçtir
  Future<void> _selectMoreAssets() async {
    await PhotoManager.presentLimited();
    // Limited seçimi güncellenince tekrar başla (yeni izin seti ile)
    await _loadInitialImages();
  }

  // Yeni: initial paged load (clears previous state)
  Future<void> _loadInitialImages() async {
    if (!(_permissionState?.isAuth ?? false)) {
      setState(() {
        _uploadError = "Galeri izni verilmedi!";
        _allImages.clear();
        _imagesByMonth = {};
        _hasMore = false;
        _currentPage = 0;
      });
      return;
    }

    setState(() {
      _allImages.clear();
      _imagesByMonth = {};
      _currentPage = 0;
      _hasMore = true;
    });

    await _loadMoreImages();
  }

  // Yeni: load next page of images
Future<void> _loadMoreImages() async {
  if (!_hasMore || _isLoadingMore) return;

  setState(() {
    _isLoadingMore = true;
    _uploadError = null;
  });

  try {
    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      onlyAll: false,
    );

    if (albums.isEmpty) {
      setState(() {
        _hasMore = false;
        _isLoadingMore = false;
        if (_allImages.isEmpty) _uploadError = "Galeride resim bulunamadı!";
      });
      return;
    }

    // "All" albümünü tercih et
    AssetPathEntity album = albums.firstWhere((a) => a.isAll, orElse: () => albums.first);

    if (_permissionState == PermissionState.limited) {
      setState(() {
        _uploadError = "Sınırlı erişim: sadece seçilen fotoğraflar gösteriliyor. 'Daha Fazla Fotoğraf Seç' ile artırabilirsiniz.";
      });
    }

    // <-- ÖNEMLİ DÜZELTME: assetCount yerine assetCountAsync kullanılıyor
    final totalCount = await album.assetCountAsync;

    final page = _currentPage;
    final imagesPage = await album.getAssetListPaged(page: page, size: _pageSize);

    if (imagesPage.isEmpty) {
      setState(() {
        _hasMore = false;
        _isLoadingMore = false;
      });
      return;
    }

    _allImages.addAll(imagesPage);
    _groupImagesByMonth(_allImages);

    setState(() {
      _currentPage++;
      if (totalCount > 0) {
        _hasMore = _allImages.length < totalCount;
      } else {
        if (imagesPage.length < _pageSize) _hasMore = false;
      }
    });
  } catch (e) {
    setState(() {
      _uploadError = "Galerilerden yüklenirken hata: $e";
    });
  } finally {
    if (mounted) {
      setState(() {
        _isLoadingMore = false;
      });
    }
  }
}
  // Group a flat list of assets by month (keeps order)
  void _groupImagesByMonth(List<AssetEntity> flatList) {
    final grouped = <String, List<AssetEntity>>{};
    for (final image in flatList) {
      final dt = image.createDateTime;
      final monthKey = toTurkishMonthYear(dt);
      grouped.putIfAbsent(monthKey, () => []).add(image);
    }
    setState(() {
      _imagesByMonth = grouped;
    });
  }

  String toTurkishMonthYear(DateTime dt) {
    String monthName = DateFormat('MMMM', 'tr').format(dt);
    monthName = monthName[0].toUpperCase() + monthName.substring(1);
    return "$monthName ${dt.year}";
  }

  Future<void> _selectImage(AssetEntity image) async {
    final file = await image.file;
    setState(() {
      _selectedImage = image;
      _selectedFile = file;
      _uploadedUrl = null;
      _uploadError = null;
    });
  }

  Future<void> _toggleSelectImage(AssetEntity image) async {
    if (_selectedImage?.id == image.id) {
      _clearSelection();
    } else {
      await _selectImage(image);
    }
  }

  void _clearSelection() {
    setState(() {
      _selectedImage = null;
      _selectedFile = null;
      _uploadedUrl = null;
    });
  }

  Future<void> _uploadToWasabi() async {
    if (_selectedFile == null || _userId == null) return;
    setState(() {
      _isUploading = true;
      _uploadError = null;
      _uploadedUrl = null;
    });

    try {
      final result = await platform.invokeMethod('uploadToWasabi', {
        'filePath': _selectedFile!.path,
        'userId': _userId,
      });

      final uploadedBytes = await _selectedFile!.length();
      await _updateStorageUsed(uploadedBytes);

      setState(() {
        _uploadedUrl = result as String?;
      });
    } on PlatformException catch (e) {
      String msg;
      switch (e.code) {
        case 'NO_CREDITS':
          msg = 'Yetersiz bakiye.';
          break;
        case 'AUTH_ERROR':
          msg = 'Oturum bulunamadı. Lütfen tekrar giriş yapın.';
          break;
        case 'FIRESTORE_ERROR':
          msg = 'Bakiye okunamadı. İnternet bağlantınızı veya yetkileri kontrol edin.';
          break;
        case 'UPLOAD_ERROR':
          msg = 'Yükleme sırasında bir hata oluştu. Lütfen tekrar deneyin.';
          break;
        case 'PARAM_ERROR':
          msg = 'Parametre hatası: ${e.message ?? ''}';
          break;
        default:
          msg = 'Yükleme hatası: ${e.message ?? e.toString()}';
      }
      setState(() {
        _uploadError = msg;
      });
    } catch (e) {
      setState(() {
        _uploadError = "Yükleme hatası: ${e.toString()}";
      });
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });
      }
    }
  }
// Replace only the _bulkUpload() function in your StoragePage state with this implementation.

Future<void> _bulkUpload() async {
  if (_userId == null) return;
  if (_isBulkUploading) return;

  setState(() {
    _isBulkUploading = true;
    _bulkCancelled = false;
    _cancelBulk = false;
    _bulkProgress = 0;
    _bulkTotal = 0;
    _bulkUploadedBytes = 0;
    _bulkUploadedGB = 0.0;
    _uploadError = null;
  });

  try {
    // get "All" album
    final albums = await PhotoManager.getAssetPathList(type: RequestType.image, onlyAll: false);
    if (albums.isEmpty) {
      setState(() {
        _uploadError = "Galeride resim bulunamadı.";
        _isBulkUploading = false;
      });
      return;
    }
    final album = albums.firstWhere((a) => a.isAll, orElse: () => albums.first);

    // if limited permission, abort with message (or call presentLimited to let user pick more)
    if (_permissionState == PermissionState.limited) {
      setState(() {
        _uploadError = "Sınırlı erişim: tüm fotoğraflar yüklenemez. 'Daha Fazla Fotoğraf Seç' ile izinleri genişletin.";
        _isBulkUploading = false;
      });
      return;
    }

    final totalCount = await album.assetCountAsync;
    if (totalCount == 0) {
      setState(() {
        _uploadError = "Galeride resim bulunamadı.";
        _isBulkUploading = false;
      });
      return;
    }

    // prepare paging
    final int pageSize = _pageSize;
    final int totalPages = (totalCount + pageSize - 1) ~/ pageSize;
    setState(() {
      _bulkTotal = totalCount;
    });

    int uploadedCount = 0;
    int uploadedBytes = 0;

    // iterate pages, upload as we go (don't modify _allImages)
    outer:
    for (int page = 0; page < totalPages; page++) {
      if (_cancelBulk) {
        setState(() {
          _bulkCancelled = true;
        });
        break outer;
      }

      final List<AssetEntity> pageAssets = await album.getAssetListPaged(page: page, size: pageSize);
      if (pageAssets.isEmpty) continue;

      for (final asset in pageAssets) {
        if (_cancelBulk) {
          setState(() {
            _bulkCancelled = true;
          });
          break outer;
        }

        try {
          final file = await asset.file;
          if (file == null) {
            // skip if can't resolve file
            uploadedCount++;
            if (mounted) {
              setState(() {
                _bulkProgress = uploadedCount;
              });
            }
            continue;
          }

          // perform upload via native method; this may throw PlatformException
          try {
            await platform.invokeMethod('uploadToWasabi', {
              'filePath': file.path,
              'userId': _userId,
            });
            final len = await file.length();
            uploadedBytes += len;
            if (mounted) {
              setState(() {
                _bulkUploadedBytes = uploadedBytes;
                _bulkUploadedGB = _bulkUploadedBytes / (1024 * 1024 * 1024);
              });
            }
          } on PlatformException catch (e) {
            // record error but continue with other files
            if (mounted) {
              setState(() {
                _uploadError = "Bazı dosyalar yüklenemedi. (${e.code}: ${e.message})";
              });
            }
          } catch (e) {
            if (mounted) {
              setState(() {
                _uploadError = "Bazı dosyalar yüklenemedi: $e";
              });
            }
          }
        } catch (e) {
          // asset.file threw
          if (mounted) {
            setState(() {
              _uploadError = "Dosya okunurken hata: $e";
            });
          }
        } finally {
          uploadedCount++;
          if (mounted) {
            setState(() {
              _bulkProgress = uploadedCount;
            });
          }
        }
      } // end pageAssets loop
    } // end pages

    // once finished, update Firestore with total uploaded bytes
    if (uploadedBytes > 0) {
      await _updateStorageUsed(uploadedBytes);
    }

    // final UI update
    if (mounted) {
      setState(() {
        if (_bulkCancelled) {
          _uploadError = _uploadError ?? "Toplu yükleme iptal edildi.";
        } else {
          _uploadError = _uploadError ?? null;
        }
      });
    }
  } catch (e) {
    if (mounted) {
      setState(() {
        _uploadError = "Toplu yükleme hatası: $e";
      });
    }
  } finally {
    if (mounted) {
      setState(() {
        _isBulkUploading = false;
        _cancelBulk = false;
        // restore hasMore if needed (we did not mutate it here)
      });
    }
    if (_bulkCancelled && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text("Toplu yükleme iptal edildi. Yüklenen: $_bulkProgress/$_bulkTotal (${getSizeString()})"),
            ),
          );
        }
      });
    }
  }
}

  void _cancelBulkUpload() {
    if (!_isBulkUploading) return;
    setState(() {
      _cancelBulk = true;
    });
  }

  Future<void> _updateStorageUsed(int addedBytes) async {
    if (_userId == null || addedBytes <= 0) return;
    final docRef = FirebaseFirestore.instance.collection('storage_usage').doc(_userId);

    final doc = await docRef.get();
    int prevBytes = 0;
    if (doc.exists) {
      prevBytes = (doc['totalBytes'] ?? 0) as int;
    }
    final newBytes = prevBytes + addedBytes;
    final newGB = newBytes / (1024 * 1024 * 1024);

    await docRef.set({
      'uuid': _userId,
      'totalBytes': newBytes,
      'totalGB': newGB,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (mounted) {
      setState(() {
        _bulkUploadedGB = newGB;
        _bulkUploadedBytes = newBytes;
      });
    }
  }

  Future<void> _loadStorageUsed() async {
    if (_userId == null) return;
    final docRef = FirebaseFirestore.instance.collection('storage_usage').doc(_userId);
    final doc = await docRef.get();
    if (doc.exists) {
      final gb = (doc['totalGB'] ?? 0.0) as double;
      final bytes = (doc['totalBytes'] ?? 0) as int;
      setState(() {
        _bulkUploadedGB = gb;
        _bulkUploadedBytes = bytes;
      });
    }
  }

  String getSizeString() {
    if (_bulkUploadedGB < 1.0) {
      final mb = _bulkUploadedBytes / (1024 * 1024);
      return "${mb.toStringAsFixed(2)} MB";
    } else {
      return "${_bulkUploadedGB.toStringAsFixed(3)} GB";
    }
  }

  // Scroll listener: when near bottom, load more
  void _onScroll() {
    if (!_listScrollController.hasClients) return;
    final threshold = 200.0; // pixels from bottom to trigger
    final maxScroll = _listScrollController.position.maxScrollExtent;
    final current = _listScrollController.position.pixels;
    if (maxScroll - current <= threshold) {
      _loadMoreImages();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color backgroundColor = const Color(0xFFF7F9FB);
    final Color cardColor = const Color(0xFFE7ECF3);
    final Color accentBlue = const Color(0xFF3387F5);
    final Color surfaceVariant = cardColor;
    final Color shadowColor = Colors.black.withOpacity(0.08);

    // İzin durumu yükleniyor
    if (_checkingPermission || _permissionState == null) {
      return Container(
        color: backgroundColor,
        child: const SafeArea(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    // İzin verilmemişse: izin ekranı
    if (!(_permissionState?.isAuth ?? false)) {
      final bool isLimited = _permissionState == PermissionState.limited;

      return Scaffold(
        backgroundColor: backgroundColor,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(18.0),
              child: PermissionRequestCard(
                isLimited: isLimited,
                onRequest: _requestPermission,
                onOpenSettings: _openAppSettings,
                onSelectMore: isLimited ? _selectMoreAssets : null,
              ),
            ),
          ),
        ),
      );
    }

    // İzin verilmişse ana ekran
    return WillPopScope(
      onWillPop: () async {
        if (_selectedImage != null) {
          _clearSelection();
          return false;
        }
        if (_isBulkUploading && !_cancelBulk) {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text("Yükleme devam ediyor"),
              content: const Text("Toplu yüklemeyi iptal etmek ve çıkmak ister misiniz?"),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text("Hayır"),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text("Evet"),
                ),
              ],
            ),
          );
          if (confirm == true) {
            _cancelBulkUpload();
            return false;
          }
          return false;
        }
        return true;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (_selectedImage != null) _clearSelection();
        },
        child: Container(
          color: backgroundColor,
          child: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 14),
                // NeonCard: Toplam Yedeklenen Bilgisi
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: NeonCard(
                    title: "Toplam Yedeklenen",
                    subtitle: getSizeString(),
                    icon: Icons.storage,
                    topGradient: orangeGradient,
                    rightPillText: _bulkUploadedGB >= 1
                        ? "${_bulkUploadedGB.toStringAsFixed(3)} GB"
                        : "${(_bulkUploadedBytes / (1024 * 1024)).toStringAsFixed(2)} MB",
                    rightPillSubtext: "",
                    borderRadius: 40,
                    shadowColor: shadowColor,
                    topBandHeight: 64,
                    avatarRadius: 24,
                    bottomHeight: 72,
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            elevation: 3,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(40),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            backgroundColor: _cancelBulk
                                ? Colors.orange.shade700
                                : accentBlue,
                            foregroundColor: Colors.white,
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                            ),
                          ),
                          icon: Icon(
                            _isBulkUploading
                                ? (_cancelBulk
                                    ? Icons.hourglass_bottom
                                    : Icons.cancel)
                                : Icons.cloud_upload,
                            size: 26,
                          ),
                          label: Text(
                            _isBulkUploading
                                ? (_cancelBulk
                                    ? "İptal Ediliyor..."
                                    : "İptal Et")
                                : "Tüm Fotoğrafları Yedekle",
                          ),
                          onPressed: _isBulkUploading
                              ? (_cancelBulk ? null : _cancelBulkUpload)
                              : (_allImages.isEmpty ? null : _bulkUpload),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isBulkUploading)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFD1E6FF), Color(0xFFE7ECF3)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: [
                          BoxShadow(
                            color: shadowColor,
                            blurRadius: 7,
                            offset: const Offset(2, 3),
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _cancelBulk
                                      ? "İptal ediliyor... ($_bulkProgress/$_bulkTotal)"
                                      : "Yedekleniyor... ($_bulkProgress/$_bulkTotal)",
                                  style: TextStyle(
                                    color: accentBlue,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16.5,
                                  ),
                                ),
                              ),
                              if (!_cancelBulk)
                                TextButton.icon(
                                  onPressed: _cancelBulkUpload,
                                  icon: const Icon(Icons.close),
                                  label: const Text("İptal"),
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.red.shade600,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: _bulkTotal > 0
                                ? (_bulkProgress / _bulkTotal).clamp(0, 1)
                                : null,
                            minHeight: 8,
                            backgroundColor: surfaceVariant,
                            color: _cancelBulk ? Colors.red.shade400 : accentBlue,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            "Yedeklenen Veri: ${getSizeString()}",
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14.5,
                              color: accentBlue,
                            ),
                          ),
                          if (_bulkCancelled)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                "İşlem iptal edildi. Yüklenen: $_bulkProgress / $_bulkTotal",
                                style: TextStyle(
                                  color: Colors.red.shade600,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (_uploadError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                    child: Text(
                      _uploadError!,
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                // ---- Selected panel (kısıtlı yükseklikte) ----
                if (_selectedImage != null && _selectedFile != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(context).size.height * 0.45,
                      ),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFD1E6FF), Color(0xFFE7ECF3)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: shadowColor,
                              blurRadius: 9,
                              offset: const Offset(2, 3),
                            ),
                          ],
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      "Seçilen Resim",
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: accentBlue,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: _clearSelection,
                                    icon: const Icon(Icons.close),
                                    color: accentBlue,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(15),
                                child: Image.file(
                                  _selectedFile!,
                                  width: 120,
                                  height: 120,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(height: 14),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  elevation: 2,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  backgroundColor: accentBlue,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(200, 46),
                                  textStyle: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                icon: const Icon(Icons.upload),
                                label: const Text("Fotoğrafı Depola"),
                                onPressed: _isUploading ? null : _uploadToWasabi,
                              ),
                              if (_isUploading)
                                const Padding(
                                  padding: EdgeInsets.all(12.0),
                                  child: CircularProgressIndicator(),
                                ),
                              if (_uploadedUrl != null)
                                const Padding(
                                  padding: EdgeInsets.only(top: 1.0),
                                  child: Text(
                                    "Resim Yüklendi",
                                    style: TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                // ---- Images list (paginated) ----
                Expanded(
                  child: _imagesByMonth.isEmpty && _uploadError == null
                      ? const Center(child: CircularProgressIndicator())
                      : RefreshIndicator(
                          onRefresh: _loadInitialImages,
                          child: ListView(
                            controller: _listScrollController,
                            padding: EdgeInsets.zero,
                            children: [
                              ..._imagesByMonth.entries.map((entry) {
                                final month = entry.key;
                                final images = entry.value;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                  child: NeonCard(
                                    title: month,
                                    subtitle: "${images.length} fotoğraf",
                                    icon: Icons.calendar_month,
                                    topGradient: orangeGradient,
                                    borderRadius: 22,
                                    shadowColor: shadowColor,
                                    topBandHeight: 64,
                                    avatarRadius: 22,
                                    bottomHeight: null,
                                    bottomChild: Padding(
                                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                                      child: GridView.builder(
                                        shrinkWrap: true,
                                        physics: const NeverScrollableScrollPhysics(),
                                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: 4,
                                          crossAxisSpacing: 8,
                                          mainAxisSpacing: 10,
                                          childAspectRatio: 1,
                                        ),
                                        itemCount: images.length,
                                        itemBuilder: (context, index) {
                                          final image = images[index];
                                          return GestureDetector(
                                            onTap: () => _toggleSelectImage(image),
                                            child: FutureBuilder<Uint8List?>(
                                              future: image.thumbnailDataWithSize(
                                                const ThumbnailSize(200, 200),
                                              ),
                                              builder: (context, snapshotThumb) {
                                                if (snapshotThumb.connectionState == ConnectionState.done &&
                                                    snapshotThumb.hasData) {
                                                  final isSelected = _selectedImage?.id == image.id;
                                                  return AnimatedContainer(
                                                    duration: const Duration(milliseconds: 180),
                                                    decoration: BoxDecoration(
                                                      border: Border.all(
                                                        color: isSelected ? accentBlue : Colors.transparent,
                                                        width: 3,
                                                      ),
                                                      borderRadius: BorderRadius.circular(14),
                                                      boxShadow: [
                                                        if (isSelected)
                                                          BoxShadow(
                                                            color: accentBlue.withOpacity(0.25),
                                                            blurRadius: 10,
                                                            offset: const Offset(0, 4),
                                                          )
                                                        else
                                                          BoxShadow(
                                                            color: shadowColor,
                                                            blurRadius: 7,
                                                            offset: const Offset(3, 4),
                                                          ),
                                                      ],
                                                    ),
                                                    child: ClipRRect(
                                                      borderRadius: BorderRadius.circular(12),
                                                      child: Stack(
                                                        fit: StackFit.expand,
                                                        children: [
                                                          Image.memory(
                                                            snapshotThumb.data!,
                                                            fit: BoxFit.cover,
                                                          ),
                                                          if (isSelected)
                                                            Container(
                                                              color: Colors.black26,
                                                              child: const Center(
                                                                child: Icon(
                                                                  Icons.check_circle,
                                                                  color: Colors.white,
                                                                  size: 32,
                                                                ),
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                  );
                                                } else {
                                                  return Container(
                                                    decoration: BoxDecoration(
                                                      color: Colors.grey[300],
                                                      borderRadius: BorderRadius.circular(12),
                                                    ),
                                                  );
                                                }
                                              },
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                );
                              }),
                              // bottom loader when fetching more
                              if (_isLoadingMore)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Center(child: CircularProgressIndicator()),
                                ),
                              // hint when no more images
                              if (!_hasMore && _allImages.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: Text(
                                      "Tüm resimler yüklendi (${_allImages.length})",
                                      style: TextStyle(color: Colors.grey.shade700),
                                    ),
                                  ),
                                ),
                            ],
                          ),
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

// ---------------- PermissionRequestCard (izin verilmediğinde görünen alan) ----------------
class PermissionRequestCard extends StatelessWidget {
  final VoidCallback onRequest;
  final VoidCallback onOpenSettings;
  final VoidCallback? onSelectMore;
  final bool isLimited;

  const PermissionRequestCard({
    super.key,
    required this.onRequest,
    required this.onOpenSettings,
    required this.isLimited,
    this.onSelectMore,
  });

  @override
  Widget build(BuildContext context) {
    final Color accentBlue = const Color(0xFF3387F5);
    final Color shadowColor = Colors.black.withOpacity(0.08);

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFD1E6FF), Color(0xFFE7ECF3)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            blurRadius: 9,
            offset: const Offset(2, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.photo_library_outlined, color: accentBlue, size: 56),
          const SizedBox(height: 10),
          Text(
            isLimited ? "Sınırlı Fotoğraf Erişimi" : "Galeri Erişimi Gerekli",
            style: TextStyle(
              color: accentBlue,
              fontWeight: FontWeight.w800,
              fontSize: 18,
              letterSpacing: 0.6,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            isLimited
                ? "Seçili fotoğraflara erişim verildi. Daha fazla fotoğraf eklemek veya tam erişim vermek için aşağıdaki seçenekleri kullanabilirsin."
                : "Fotoğraflarını yedekleyebilmek için galeri erişimine ihtiyaç var. Lütfen izin ver.",
            style: const TextStyle(color: Colors.black87, fontSize: 14.5),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton.icon(
                onPressed: onRequest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                ),
                icon: const Icon(Icons.lock_open),
                label: Text(isLimited ? "Tam Erişim İste" : "İzin Ver"),
              ),
              if (isLimited && onSelectMore != null)
                OutlinedButton.icon(
                  onPressed: onSelectMore,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accentBlue,
                    side: BorderSide(color: accentBlue, width: 1.2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  ),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text("Daha Fazla Fotoğraf Seç"),
                ),
              OutlinedButton.icon(
                onPressed: onOpenSettings,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red.shade600,
                  side: BorderSide(color: Colors.red.shade300, width: 1.2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  ),
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text("Ayarları Aç"),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------- NeonCard widget used in this page ----------------
class NeonCard extends StatelessWidget {
  final String dateText;
  final String title;
  final String subtitle;
  final Widget? bottomChild;
  final IconData icon;
  final Gradient? topGradient;
  final Color shadowColor;
  final double borderRadius;
  final double topBandHeight;
  final double avatarRadius;
  final double? bottomHeight; // if null -> bottom area wraps content
  final Widget? rightAction; // custom action widget on right
  final String? rightPillText; // simple pill text
  final String? rightPillSubtext;
  final VoidCallback? onTap;

  const NeonCard({
    Key? key,
    this.dateText = '',
    required this.title,
    this.subtitle = '',
    this.bottomChild,
    required this.icon,
    this.topGradient,
    this.shadowColor = const Color(0x0f000000),
    this.borderRadius = 40,
    this.topBandHeight = 76,
    this.avatarRadius = 32,
    this.bottomHeight = 86,
    this.rightAction,
    this.rightPillText,
    this.rightPillSubtext,
    this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final double leftPadding = avatarRadius * 2 + 20;

    Widget buildRight() {
      if (rightAction != null) return rightAction!;
      if (rightPillText != null && rightPillText!.isNotEmpty) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: shadowColor,
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                rightPillText!,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.orange.shade700,
                ),
              ),
              if (rightPillSubtext != null && rightPillSubtext!.isNotEmpty)
                const Text(
                  "",
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey),
                ),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final topBand = Container(
      height: topBandHeight,
      width: double.infinity,
      padding: EdgeInsets.only(left: leftPadding, right: 18),
      decoration: BoxDecoration(
        gradient: topGradient ?? neonGradient,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (dateText.isNotEmpty)
            const Text(
              "",
              style: TextStyle(
                color: Colors.white70,
                fontSize: 13,
              ),
            ),
          if (dateText.isNotEmpty) const SizedBox(height: 4),
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
          if (subtitle.isNotEmpty) const SizedBox(height: 2),
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
              ),
            ),
        ],
      ),
    );

    final bottom = bottomHeight != null
        ? Container(
            height: bottomHeight,
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.only(left: leftPadding, right: 18),
            child: Row(
              children: [
                Expanded(
                  child: DefaultTextStyle(
                    style: const TextStyle(color: Colors.black87),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: bottomChild ??
                          Text(
                            subtitle,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                buildRight(),
              ],
            ),
          )
        : Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.only(left: leftPadding, right: 18, top: 12, bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (bottomChild != null) bottomChild!,
                if (bottomChild == null)
                  DefaultTextStyle(
                    style: const TextStyle(color: Colors.black87),
                    child: Text(
                      subtitle,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: buildRight()),
              ],
            ),
          );

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  topBand,
                  bottom,
                ],
              ),
              Positioned(
                left: 16,
                top: topBandHeight - avatarRadius,
                child: Container(
                  width: avatarRadius * 2,
                  height: avatarRadius * 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: (shadowColor).withOpacity(0.99),
                        blurRadius: 10,
                        offset: const Offset(0, 6),
                      )
                    ],
                  ),
                  child: CircleAvatar(
                    backgroundColor: Colors.white,
                    radius: avatarRadius,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: topGradient ?? neonGradient,
                      ),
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