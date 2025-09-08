import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  bool _isBackingUp = false;
  bool _isCancelRequested = false;
  bool _isRestoring = false;
  bool _isCancelRestore = false;
  double _progress = 0.0;
  int _totalContacts = 0;
  int _backedUpContacts = 0;
  int _backupDurationSec = 0;
  DateTime? _lastBackup;
  int _lastBackupCount = 0;
  String? _errorMsg;
  String? _userUUID;

  // Soft renkler (diğer sayfalarla uyumlu)
  final Color accentBlue = const Color(0xFF3387F5);
  final Color accentGreen = const Color(0xFF00C29A);
  final Color accentRed = const Color(0xFFF15C5A);
  final Color backgroundColor = const Color(0xFFF7F9FB);
  final Color cardColor = const Color(0xFFE7ECF3);

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _errorMsg = "Kullanıcı oturum açmamış!";
      });
    } else {
      _userUUID = user.uid;
      _loadBackupInfo();
      // Cihazdaki kişi sayısını dene yüklemeye (izin istemeyi içerir)
      _loadDeviceContactCount();
    }
  }

  Future<void> _loadBackupInfo() async {
    if (_userUUID == null) return;
    try {
      final doc = await FirebaseFirestore.instance.collection('contacts_backup').doc(_userUUID).get();

      if (doc.exists) {
        final data = doc.data();
        final List<dynamic>? contacts = data?['contacts'];
        setState(() {
          _lastBackup = (data?['last_update'] is Timestamp)
              ? (data?['last_update'] as Timestamp).toDate()
              : data?['createdAt'] is Timestamp
                  ? (data?['createdAt'] as Timestamp).toDate()
                  : null;
          _lastBackupCount = contacts?.length ?? 0;
        });
      } else {
        setState(() {
          _lastBackup = null;
          _lastBackupCount = 0;
        });
      }
    } catch (e, stack) {
      debugPrint("[DEBUG][loadBackupInfo] $e\n$stack");
      setState(() {
        _errorMsg = "Yedekleme bilgileri alınırken hata oluştu: $e";
      });
    }
  }

  Future<void> _loadDeviceContactCount() async {
    try {
      // Request permission if needed; if denied we won't block UI
      if (await FlutterContacts.requestPermission()) {
        final contacts = await FlutterContacts.getContacts(withProperties: false);
        setState(() {
          _totalContacts = contacts.length;
        });
      } else {
        // İzin verilmediyse _totalContacts kalır 0 veya önceden set edilmiş değer
      }
    } catch (e, st) {
      debugPrint('[DEBUG][_loadDeviceContactCount] $e\n$st');
    }
  }

  Future<void> _backupContacts() async {
    if (_userUUID == null) {
      setState(() {
        _errorMsg = "Kullanıcı oturum açmamış!";
      });
      return;
    }
    setState(() {
      _isBackingUp = true;
      _isCancelRequested = false;
      _progress = 0.0;
      _backedUpContacts = 0;
      _backupDurationSec = 0;
      _errorMsg = null;
    });

    try {
      if (await FlutterContacts.requestPermission()) {
        final stopwatch = Stopwatch()..start();
        List<Contact> contacts = await FlutterContacts.getContacts(withProperties: true);
        _totalContacts = contacts.length;

        // Tüm numaraları bir Set'te tutarak tekrarları önle
        Set<String> uniqueNumbers = {};
        List<Map<String, dynamic>> contactsList = [];

        for (final contact in contacts) {
          if (_isCancelRequested) {
            setState(() {
              _errorMsg = "Yedekleme iptal edildi.";
            });
            break;
          }
          // Sadece yeni numaraları ekle
          List<String> phones = contact.phones.map((p) => p.number ?? '').where((num) => num.isNotEmpty).toList();
          List<String> newPhones = phones.where((num) => !uniqueNumbers.contains(num)).toList();

          // Eğer eklenebilecek yeni numara yoksa bu kişiyi es geç
          if (newPhones.isEmpty) {
            continue;
          }

          // Yeni numaraları uniqueNumbers setine ekle
          uniqueNumbers.addAll(newPhones);

          contactsList.add({
            'name': contact.displayName ?? "",
            'phones': newPhones,
            'emails': contact.emails.map((e) => e.address ?? "").toList(),
          });

          _backedUpContacts++;
          setState(() {
            _progress = _backedUpContacts / (_totalContacts == 0 ? 1 : _totalContacts);
            _backupDurationSec = stopwatch.elapsed.inSeconds;
          });
          // küçük gecikme ile UI akışını yumuşat
          await Future.delayed(const Duration(milliseconds: 80));
        }
        stopwatch.stop();

        // Firestore kaydı
        await FirebaseFirestore.instance.collection('contacts_backup').doc(_userUUID).set({
          'uuid': _userUUID,
          'contacts': contactsList,
          'last_update': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        });

        // Güncel yedeklenen kişi sayısını state'e yansıt
        setState(() {
          _lastBackupCount = contactsList.length;
        });

        // yeniden yükle (metadata için)
        await _loadBackupInfo();
      } else {
        setState(() {
          _errorMsg = "Rehber erişim izni verilmedi!";
        });
      }
    } catch (e, stack) {
      debugPrint("[DEBUG][backupContacts] $e\n$stack");
      setState(() {
        _errorMsg = "Yedekleme sırasında hata oluştu: $e";
      });
    }

    setState(() {
      _isBackingUp = false;
      _isCancelRequested = false;
    });
  }

  Future<void> _restoreContactsFromBackup() async {
    if (_userUUID == null) {
      setState(() {
        _errorMsg = "Kullanıcı oturum açmamış!";
      });
      return;
    }
    setState(() {
      _isRestoring = true;
      _isCancelRestore = false;
      _errorMsg = null;
      _progress = 0.0;
    });

    try {
      if (!await FlutterContacts.requestPermission()) {
        setState(() {
          _errorMsg = "Rehber erişim izni verilmedi!";
          _isRestoring = false;
        });
        return;
      }

      final doc = await FirebaseFirestore.instance.collection('contacts_backup').doc(_userUUID).get();

      if (!doc.exists) {
        setState(() {
          _errorMsg = "Yedek bulunamadı!";
          _isRestoring = false;
        });
        return;
      }

      final data = doc.data();
      final List<dynamic>? contactsData = data?['contacts'];
      if (contactsData == null || contactsData.isEmpty) {
        setState(() {
          _errorMsg = "Yedeklenmiş kişi bulunamadı!";
          _isRestoring = false;
        });
        return;
      }

      // Yüklerken de aynı numaraları yeniden eklememek için Set ile kontrol edilebilir
      Set<String> insertedNumbers = {};

      int restored = 0;
      for (final c in contactsData) {
        if (_isCancelRestore) {
          setState(() {
            _errorMsg = "Yükleme iptal edildi.";
          });
          break;
        }
        List<String> phones = (c['phones'] as List).map((num) => num.toString()).toList();
        List<String> newPhones = phones.where((num) => !insertedNumbers.contains(num)).toList();

        // Eğer yeni numara yoksa bu kişiyi ekleme
        if (newPhones.isEmpty) continue;

        insertedNumbers.addAll(newPhones);

        final contact = Contact()
          ..name.first = c['name'] ?? ""
          ..phones = newPhones.map((num) => Phone(num)).toList()
          ..emails = (c['emails'] as List).map((mail) => Email(mail.toString())).toList();
        await contact.insert();
        restored++;
        setState(() {
          _progress = restored / contactsData.length;
        });
        await Future.delayed(const Duration(milliseconds: 80));
      }

      if (!_isCancelRestore) {
        setState(() {
          _errorMsg = null;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Yedekler başarıyla rehbere yüklendi!")),
          );
        }
      }
    } catch (e, stack) {
      debugPrint("[DEBUG][restoreContactsFromBackup] $e\n$stack");
      setState(() {
        _errorMsg = "Yedekleri yüklerken hata oluştu: $e";
      });
    }
    setState(() {
      _isRestoring = false;
    });
  }

  void _cancelBackup() {
    setState(() {
      _isCancelRequested = true;
      _isBackingUp = false;
    });
  }

  void _cancelRestore() {
    setState(() {
      _isCancelRestore = true;
      _isRestoring = false;
    });
  }

  Widget _infoCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color gradientStart,
    required Color gradientEnd,
    Widget? rightPill,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 10, offset: const Offset(0, 6))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          children: [
            // top gradient band
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(92, 16, 16, 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [gradientStart, gradientEnd]),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
                ],
              ),
            ),
            // bottom white area
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(92, 16, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(subtitle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                  if (rightPill != null) rightPill,
                ],
              ),
            ),
            // avatar
            PositionedAvatar(icon: icon, gradientStart: gradientStart, gradientEnd: gradientEnd),
          ],
        ),
      ),
    );
  }

  // Small helper widget that draws circular avatar overlapping (keeps layout simple)
  // We build it as a Positioned-like widget but since we use column we place it with negative margin
 // Replace your existing PositionedAvatar(...) with this version
Widget PositionedAvatar({
  required IconData icon,
  required Color gradientStart,
  required Color gradientEnd,
}) {
  // We avoid negative EdgeInsets. Use Transform.translate to shift the avatar visually.
  return Transform.translate(
    offset: const Offset(-24, -36), // adjust these values to taste (was -360,-72 before)
    child: Row(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        const SizedBox(width: 16),
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 10, offset: const Offset(0, 6))],
            gradient: LinearGradient(colors: [gradientStart, gradientEnd]),
          ),
          child: CircleAvatar(
            backgroundColor: Colors.white,
            radius: 32,
            child: Icon(icon, size: 32, color: gradientStart),
          ),
        ),
      ],
    ),
  );
}

  @override
  Widget build(BuildContext context) {
    final showProgress = _isBackingUp || _isRestoring;

    return Scaffold(
      backgroundColor: backgroundColor,
     
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 0),
          child: Column(
            children: [
              // Big info card: last backup + backed up count pill
              Container(
                margin: const EdgeInsets.symmetric(vertical: 0),
                child: _infoCard(
                  icon: Icons.contacts,
                  title: "Rehber Yedekleme",
                  subtitle: _lastBackupCount > 0
                      ? "$_lastBackupCount kişi yedeklendi\n${_lastBackup != null ? "${_lastBackup!.day}.${_lastBackup!.month}.${_lastBackup!.year} ${_lastBackup!.hour.toString().padLeft(2, '0')}:${_lastBackup!.minute.toString().padLeft(2, '0')}" : ""}"
                      : "Henüz yedek yok",
                  gradientStart: accentBlue,
                  gradientEnd: accentBlue.withOpacity(0.7),
                  rightPill: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 4))],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text("Yedeklenen", style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                        const SizedBox(height: 4),
                        Text("$_lastBackupCount", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: accentBlue)),
                      ],
                    ),
                  ),
                ),
              ),

          

              // Device contacts info card
              Container(
                margin: const EdgeInsets.symmetric(vertical: 0),
                child: _infoCard(
                  icon: Icons.phone_iphone,
                  title: "Cihazdaki Kişiler",
                  subtitle: _totalContacts > 0 ? "$_totalContacts kişi bulundu" : "Cihazdaki kişi sayısı bilinmiyor",
                  gradientStart: accentGreen,
                  gradientEnd: accentGreen.withOpacity(0.7),
                  rightPill: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 4))],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text("Cihaz", style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                        const SizedBox(height: 4),
                        Text("$_totalContacts", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: accentGreen)),
                      ],
                    ),
                  ),
                ),
              ),

           

              if (showProgress)
                Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 6))
                      ]),
                      child: Column(
                        children: [
                          LinearProgressIndicator(
                            value: _progress,
                            minHeight: 12,
                            backgroundColor: cardColor,
                            color: accentBlue,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _isBackingUp ? "Yedekleniyor: $_backedUpContacts / $_totalContacts" : "Yükleniyor: %${(_progress * 100).toStringAsFixed(0)}",
                            style: TextStyle(fontSize: 15, color: accentBlue),
                          ),
                          if (_errorMsg != null) ...[
                            const SizedBox(height: 12),
                            Text(_errorMsg!, style: TextStyle(color: accentRed, fontWeight: FontWeight.bold)),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  icon: const Icon(Icons.cancel),
                                  label: Text(_isBackingUp ? "Yedeklemeyi İptal Et" : "Yüklemeyi İptal Et"),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: accentRed,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                                  ),
                                  onPressed: _isBackingUp ? _cancelBackup : _cancelRestore,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              else
                Column(
                  children: [
                    if (_errorMsg != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Card(
                          color: accentRed.withOpacity(0.12),
                          elevation: 0,
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Text(
                              _errorMsg!,
                              style: TextStyle(color: accentRed, fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ),

                    const SizedBox(height: 6),

                    // Buttons (consistent with other pages)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          icon: Icon(_lastBackupCount > 0 ? Icons.refresh : Icons.backup_rounded),
                          label: Text(_lastBackupCount > 0 ? "Yeniden Yedekle" : "Rehberini Yedekle"),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(180, 46),
                            backgroundColor: accentBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                            elevation: 0,
                          ),
                          onPressed: _isBackingUp ? null : _backupContacts,
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.download_rounded),
                          label: const Text("Yedekleri Yükle"),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(160, 46),
                            backgroundColor: accentGreen,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(40)),
                            elevation: 0,
                          ),
                          onPressed: _isRestoring ? null : _restoreContactsFromBackup,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Small helper info row: last backup date and count
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text("Son Yedekleme", style: TextStyle(color: Colors.grey[700])),
                          const SizedBox(height: 6),
                          Text(
                            _lastBackup != null
                                ? "${_lastBackup!.day}.${_lastBackup!.month}.${_lastBackup!.year} ${_lastBackup!.hour.toString().padLeft(2, '0')}:${_lastBackup!.minute.toString().padLeft(2, '0')}"
                                : "Henüz yok",
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ]),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text("Yedeklenen Kişi", style: TextStyle(color: Colors.grey[700])),
                          const SizedBox(height: 6),
                          Text("$_lastBackupCount", style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                      ],
                    ),
                    const SizedBox(height: 28),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}