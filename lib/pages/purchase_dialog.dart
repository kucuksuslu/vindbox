// PurchaseDialog with updated, stylish image icons (uses asset images with fallback)
// Fixes:
// - Add `depolama` field to _MockProduct and require it in constructor
// - Provide missing `displayPrice` for 'standartvindbox'
// - Show storage (depolama) info in product card

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, PlatformException;

class _MockProduct {
  final String id;
  final String title;
  final String description;
  final String displayPrice;
  final String depolama; // added

  const _MockProduct({
    required this.id,
    required this.title,
    required this.description,
    required this.displayPrice,
    required this.depolama, // added
  });
}

class PurchaseDialog extends StatefulWidget {
  const PurchaseDialog({Key? key}) : super(key: key);

  @override
  State<PurchaseDialog> createState() => _PurchaseDialogState();
}

class _PurchaseDialogState extends State<PurchaseDialog> {
  final InAppPurchase _iap = InAppPurchase.instance;
  late final StreamSubscription<List<PurchaseDetails>> _sub;

  String? _lastError;

  static const List<_MockProduct> _mockProducts = [
    _MockProduct(
      id: 'basicvindbox',
      title: 'Başlangıç',
      description: 'Başlangıç paketi — küçük paket.',
      displayPrice: 'TRY 13,00',
      depolama: '100 GB',
    ),
    _MockProduct(
      id: 'standartvindbox',
      title: 'Standart',
      description: 'Standart paket — orta paket.',
      displayPrice: 'TRY 39,00', // added to avoid missing required argument
      depolama: '500 GB',
    ),
    _MockProduct(
      id: 'advancedvindbox',
      title: 'Gelişmiş',
      description: 'Gelişmiş paket — büyük paket.',
      displayPrice: 'TRY 799,00',
      depolama: '1 TB',
    ),
  ];

  // Keep minimal cache for productDetails if you ever want to reuse them
  final List<ProductDetails> _playProducts = [];

  // Debug / query state
  bool _querying = false;
  List<String> _notFoundIDs = [];
  String? _queryError;
  final Set<String> _queryIds = _mockProducts.map((m) => m.id).toSet();

  @override
  void initState() {
    super.initState();
    _sub = _iap.purchaseStream.listen((event) {
      debugPrint('[PurchaseDialog] purchaseStream event: $event');
    }, onError: (e) {
      debugPrint('[PurchaseDialog] purchaseStream error: $e');
    });

    _iap.isAvailable().then((available) {
      debugPrint('[PurchaseDialog] Play Billing available: $available');
      if (!available) {
        _showError('Play Store faturalandırma servisi kullanılamıyor.');
      } else {
        _fetchProductsFromPlay();
      }
    });
  }

  @override
  void dispose() {
    try {
      _sub.cancel();
    } catch (_) {}
    super.dispose();
  }

  // Public buy button handler
  void _onBuyPressed(String productId) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Satın alma başlatılıyor — Play Store açılacak...')),
    );
    _startPurchase(productId);
  }

  // Query single or multiple product details and cache them.
  Future<void> _fetchProductsFromPlay() async {
    if (_querying) return;
    setState(() {
      _querying = true;
      _notFoundIDs = [];
      _queryError = null;
    });

    try {
      final available = await _iap.isAvailable();
      debugPrint('[PurchaseDialog] IAP available before query: $available');
      if (!available) {
        setState(() {
          _queryError = 'IAP kullanılamıyor';
          _querying = false;
        });
        return;
      }

      ProductDetailsResponse resp;
      try {
        resp = await _iap.queryProductDetails(_queryIds).timeout(const Duration(seconds: 60));
      } on TimeoutException catch (e, st) {
        debugPrint('[PurchaseDialog] queryProductDetails timeout: $e\n$st');
        setState(() {
          _queryError = 'Ürün sorgulama zaman aşımına uğradı.';
          _querying = false;
        });
        return;
      } catch (e, st) {
        debugPrint('[PurchaseDialog] queryProductDetails exception: $e\n$st');
        setState(() {
          _queryError = 'Ürün sorgulama sırasında hata oluştu.';
          _querying = false;
        });
        return;
      }

      debugPrint('[PurchaseDialog] QUERY resp: productDetails=${resp.productDetails.length} notFound=${resp.notFoundIDs} error=${resp.error}');
      if (resp.error != null) debugPrint('[PurchaseDialog] QUERY ERROR full: ${resp.error}');

      setState(() {
        _playProducts.clear();
        _playProducts.addAll(resp.productDetails);
        _notFoundIDs = resp.notFoundIDs.toList();
        _queryError = resp.error?.message;
        _querying = false;
      });
    } catch (e, st) {
      debugPrint('[PurchaseDialog] unexpected fetch error: $e\n$st');
      setState(() {
        _queryError = 'Bilinmeyen hata: $e';
        _querying = false;
      });
    }
  }

  Future<void> _startPurchase(String productId) async {
    try {
      ProductDetails? pd;
      for (final p in _playProducts) {
        if (p.id == productId) {
          pd = p;
          break;
        }
      }

      if (pd == null) {
        ProductDetailsResponse resp;
        try {
          resp = await _iap.queryProductDetails({productId}).timeout(const Duration(seconds: 60));
        } on TimeoutException catch (e, st) {
          debugPrint('[PurchaseDialog] single query timeout: $e\n$st');
          _showError('Ürün sorgulama zaman aşımına uğradı.');
          return;
        } catch (e, st) {
          debugPrint('[PurchaseDialog] queryProductDetails exception: $e\n$st');
          _showError('Ürün sorgulama sırasında hata oluştu.');
          return;
        }

        debugPrint('[PurchaseDialog] single query -> found=${resp.productDetails.length} notFound=${resp.notFoundIDs} error=${resp.error}');
        if (resp.error != null) {
          debugPrint('[PurchaseDialog] resp.error full: ${resp.error}');
          _showError('Tek ürün sorgulama hatası: ${resp.error!.message}');
          return;
        }
        if (resp.notFoundIDs.isNotEmpty) {
          debugPrint('[PurchaseDialog] Not found IDs: ${resp.notFoundIDs}');
          _showError('Ürün bulunamadı: ${resp.notFoundIDs.join(", ")}');
          return;
        }
        if (resp.productDetails.isEmpty) {
          _showError('Tek ürün sorgusunda bilgi gelmedi.');
          return;
        }
        pd = resp.productDetails.first;
        _playProducts.add(pd);
      }

      final purchaseParam = PurchaseParam(productDetails: pd);
      await _iap.buyConsumable(purchaseParam: purchaseParam, autoConsume: true);
    } on PlatformException catch (e, st) {
      debugPrint('[PurchaseDialog] PlatformException while buying: ${e.code} ${e.message}\n$st');
      _showError('Satın alma başlatılamadı (PlatformException).');
    } catch (e, st) {
      debugPrint('[PurchaseDialog] Error while buying: $e\n$st');
      _showError('Satın alma sırasında hata oluştu.');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _lastError = message);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.red));
  }

  ProductDetails? _findPlayProduct(String id) {
    try {
      return _playProducts.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  // Header uses a stylish image asset with fallback to an Icon
  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Colors.deepPurple.shade600, Colors.purple.shade400]),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      ),
      child: Row(
        children: [
          // Replace the simple Icon with a stylish image. Add asset at assets/images/premium_badge.png
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white24,
            ),
            child: ClipOval(
              child: Image.asset(
                'assets/images/premium_badge.png',
                fit: BoxFit.cover,
                errorBuilder: (ctx, err, st) {
                  // fallback if asset missing
                  return const Icon(Icons.workspace_premium, color: Colors.white, size: 24);
                },
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Ekstra Depolama Paketleri', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              SizedBox(height: 2),
              Text('İhtiyacınıza uygun paketi seçin', style: TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, color: Colors.white),
            tooltip: 'Kapat',
          ),
        ],
      ),
    );
  }

  // Product card uses a stylish image asset for visual appeal (assets/images/storage_icon.png)
  Widget _buildProductCard(_MockProduct m) {
    final pd = _findPlayProduct(m.id);
    final displayPrice = pd?.price ?? m.displayPrice;
    final availableOnPlay = pd != null;

    return Card(
      elevation: 4,
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            // Stylish image avatar; falls back to an icon if asset missing
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.purple.shade50, Colors.deepPurple.shade50]),
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 6, offset: const Offset(0, 2)),
                ],
              ),
             child: Center(
  child: Text(
    m.depolama,
    style: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.bold,
      color: Colors.deepPurple.shade600,
    ),
    textAlign: TextAlign.center,
  ),
),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(m.description, style: TextStyle(fontSize: 12, color: Colors.grey.shade700), maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                // Show storage info (depolama)
                Row(
                  children: [
                    Icon(Icons.cloud_outlined, size: 16, color: Colors.deepPurple.shade400),
                    const SizedBox(width: 6),
                    Text(m.depolama, style: TextStyle(fontSize: 12, color: Colors.deepPurple.shade400, fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onLongPress: () {
                    Clipboard.setData(ClipboardData(text: m.id));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('productId kopyalandı')));
                  },
                  child: Text('ID: ${m.id}', style: const TextStyle(fontSize: 11, color: Colors.black45)),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: availableOnPlay ? Colors.green.shade50 : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: availableOnPlay ? Colors.green.shade200 : Colors.grey.shade200),
                  ),
                  child: Text(
                    displayPrice,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: availableOnPlay ? Colors.green.shade700 : Colors.black87,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  width: 92,
                  child: ElevatedButton(
                    onPressed: () => _onBuyPressed(m.id),
                    style: ElevatedButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      elevation: 3,
                      backgroundColor: Colors.deepPurple.shade600,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Satın Al', style: TextStyle(fontSize: 12, color: Colors.white)),
                  ),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.75;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 640, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(context),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _fetchProductsFromPlay,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            if (_querying) const Text('Ürünler yükleniyor...', style: TextStyle(color: Colors.black54)),
                            if (_queryError != null && !_querying) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text('Hata: $_queryError', style: const TextStyle(color: Colors.red), overflow: TextOverflow.ellipsis),
                              )
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (_notFoundIDs.isNotEmpty) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8)),
                            child: Text('Play tarafından bulunamayan productIdler: ${_notFoundIDs.join(", ")}', style: const TextStyle(color: Colors.orange)),
                          ),
                          const SizedBox(height: 12),
                        ],
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _mockProducts.length,
                          itemBuilder: (_, idx) => _buildProductCard(_mockProducts[idx]),
                        ),
                        const SizedBox(height: 8),
                        const SizedBox(height: 8),
                        if (_lastError != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(8)),
                            child: Text(_lastError!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
              ),
              child: Row(
                children: [
                  Expanded(child: Text('Güvenli ödeme — Google Play üzerinden gerçekleşir', style: TextStyle(color: Colors.grey.shade700, fontSize: 12))),
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Kapat')),
                ],
              ),
            )
          ],
        ),
      ),
    );
  }
}