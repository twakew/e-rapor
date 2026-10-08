import 'package:flutter/material.dart';
import '../config/locale_controller.dart';
import 'config/app_strings.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'login&register/loginpath.dart';
import 'dasbhor/dasbhor.dart';

/// Splash screen — tenang & premium (bukan neon/"AI slop").
///
/// Desain: latar near-black netral + glow biru sangat halus, logo sekolah
/// asli di tengah dalam lingkaran kaca tipis, lalu nama + tagline, progress
/// bar halus, dan footer versi. Animasi hanya fade + scale lembut.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with LocaleAwareState, TickerProviderStateMixin {
  late AnimationController _mainController;
  late AnimationController _ringController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;
  late Animation<double> _ringAnimation;

  @override
  void initState() {
    super.initState();

    // Animasi masuk (fade + scale) — lembut, tanpa "bounce" berlebihan.
    _mainController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );

    // Cincin kaca berdenyut sangat halus di belakang logo.
    _ringController = AnimationController(
      duration: const Duration(milliseconds: 2600),
      vsync: this,
    )..repeat(reverse: true);

    _fadeAnimation = CurvedAnimation(
      parent: _mainController,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );

    _scaleAnimation = CurvedAnimation(
      parent: _mainController,
      curve: const Interval(0.0, 0.9, curve: Curves.easeOutCubic),
    );

    _ringAnimation = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _ringController, curve: Curves.easeInOut),
    );

    _mainController.forward();
    _startNavigation();
  }

  Future<void> _startNavigation() async {
    // Jalankan logika navigasi paralel dengan animasi
    await Future.delayed(const Duration(milliseconds: 2400));
    await _navigateToNext();
  }

  Future<void> _navigateToNext() async {
    final apiService = ApiService();
    final prefs = await SharedPreferences.getInstance();

    String? detectedRole;
    String? studentName = prefs.getString('student_name');
    String? studentNis = prefs.getString('student_nis');
    String? studentClass = prefs.getString('student_class');

    // JIKA ADA SESI LOGIN VIA API (GURU/ADMIN atau SISWA)
    if (apiService.isLoggedIn) {
      try {
        // Ambil ID dari JWT Token
        String token = prefs.getString('jwt_token') ?? '';
        if (token.isNotEmpty) {
           Map<String, dynamic> decodedToken = JwtDecoder.decode(token);

           // Token siswa (login NIS) punya klaim 'nis' & role 'User' —
           // tidak punya baris profiles, jadi jangan fetch profiles.
           if (decodedToken['role'] == 'User' || decodedToken['nis'] != null) {
             detectedRole = 'User';
             studentNis ??= decodedToken['nis']?.toString();
           } else {
             String userId = decodedToken['id'];

             final data = await apiService.getRow('profiles', userId);
             if (data['is_verified'] == true) {
               // Normalisasi Super Admin -> Admin supaya UI konsisten
               detectedRole = data['role'].toString() == 'Super Admin'
                   ? 'Admin'
                   : data['role'].toString();
             } else {
               // Jika akun belum diverifikasi, paksa sign out agar balik ke login
               await apiService.logout();
             }
           }
        }
      } catch (e) {
        debugPrint('Error pre-fetching role: $e');
        await apiService.logout();
      }
    }
    // JIKA TIDAK ADA SESI TAPI ADA DATA SISWA (USER)
    else if (studentNis != null) {
      detectedRole = 'User';
    }

    if (!mounted) return;

    final bool hasSession = apiService.isLoggedIn || studentNis != null;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            hasSession
              ? DasbhorPage(
                  initialRole: detectedRole,
                  studentName: studentName,
                  studentNis: studentNis,
                  studentClass: studentClass,
                )
              : const LoginPage(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
        transitionDuration: const Duration(milliseconds: 800),
      ),
    );
  }

  @override
  void dispose() {
    _mainController.dispose();
    _ringController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      body: DecoratedBox(
        // Latar near-black netral (sama dengan tema utama) — bukan navy ungu.
        decoration: BoxDecoration(gradient: AppColors.pageGradient),
        child: Stack(
          children: [
            // Glow biru SANGAT halus dari atas (satu hue, alpha rendah).
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: size.height * 0.45,
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: AppColors.headerGlowGradient),
              ),
            ),

            // Dua blob cahaya samar — hanya memberi kedalaman, tidak "neon".
            Positioned(
              top: -size.width * 0.35,
              right: -size.width * 0.25,
              child: _softBlob(size.width * 0.95, AppColors.auroraSky),
            ),
            Positioned(
              bottom: -size.width * 0.35,
              left: -size.width * 0.25,
              child: _softBlob(size.width * 0.9, AppColors.auroraIndigo),
            ),

            // Konten utama
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32.0),
                  child: FadeTransition(
                    opacity: _fadeAnimation,
                    child: ScaleTransition(
                      scale: _scaleAnimation,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Logo sekolah di dalam lingkaran kaca tipis.
                          ScaleTransition(
                            scale: _ringAnimation,
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.05),
                                border: Border.all(
                                  color: AppColors.brand.withValues(alpha: 0.35),
                                  width: 1.4,
                                ),
                              ),
                              child: Container(
                                width: 150,
                                height: 150,
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: AppColors.glassBgStrong,
                                  border: Border.all(color: AppColors.glassBorder),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.brand.withValues(alpha: AppColors.isDark ? 0.18 : 0.12),
                                      blurRadius: 28,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: Hero(
                                  tag: 'app_logo',
                                  child: Image.asset(
                                    'assets/logo.png',
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 26),

                          // Nama sekolah
                          Text(
                            'TK IT AL-HANIF LEDENG',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 9),
                          Text(
                            AppStrings.tr('Lapor Sekolah · E-Rapor Digital'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSecondary,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 40),

                          // Progress bar halus (indeterminate) — bukan dots neon.
                          SizedBox(
                            width: 150,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                minHeight: 4,
                                backgroundColor: Colors.white.withValues(alpha: 0.08),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  AppColors.brand,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 26),

                          // Footer versi
                          Text(
                            'v1.0.0',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textMuted.withValues(alpha: 0.8),
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _softBlob(double size, Color color) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}
