import 'package:flutter/material.dart';

class WelcomeSlideScreen extends StatefulWidget {
  final VoidCallback onAccept;
  const WelcomeSlideScreen({super.key, required this.onAccept});

  @override
  State<WelcomeSlideScreen> createState() => _WelcomeSlideScreenState();
}

class _WelcomeSlideScreenState extends State<WelcomeSlideScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  // Slayt görselleri
  final List<String> _images = [
    'assets/3.png',
    'assets/4.png',
    'assets/5.png',
  ];

  void _nextPage() {
    if (_currentPage < _images.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    } else {
      // Yeni route açma. Akışı üst parent (WindHomePage) state'inden yönet.
      widget.onAccept();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFE0EEFF),
      body: SafeArea(
        child: Stack(
          children: [
            // Tam ekran arka plan slaytları
            Positioned.fill(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _images.length,
                onPageChanged: (i) => setState(() => _currentPage = i),
                itemBuilder: (context, i) => Image.asset(
                  _images[i],
                  fit: BoxFit.cover,
                ),
              ),
            ),
            // Butonlar ve göstergeler üstte
            Positioned.fill(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: ElevatedButton(
                      onPressed: _nextPage,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3387F5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            vertical: 15, horizontal: 40),
                        textStyle: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 17),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                        elevation: 2,
                      ),
                      child: Text(
                        _currentPage < _images.length - 1 ? "İleri" : "Devam",
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      _images.length,
                      (i) => Container(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 8),
                        width: _currentPage == i ? 16 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _currentPage == i
                              ? const Color(0xFF3387F5)
                              : Colors.grey[300],
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}