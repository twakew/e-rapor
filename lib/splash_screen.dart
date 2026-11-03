import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../config/locale_controller.dart';
import 'config/app_strings.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:laporsekolaherapor/config/theme_controller.dart';
import 'login&register/loginpath.dart';
import 'dasbhor/dasbhor.dart';

/// Splash screen — animasi Lottie "student with laptop".
///
/// Alur:
/// 1. Animasi Lottie dimuat, lalu dimainkan sampai frame terakhir.
/// 2. Navigasi baru dilakukan SETELAH animasi selesai, sehingga animasi
///    tidak terpotong di tengah.
/// 3. Bila animasi gagal dimuat, splash tetap berjalan dan berpindah
///    setelah batas waktu cadangan (tidak pernah macet).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with LocaleAwareState, TickerProviderStateMixin {
  /// Animasi masuk untuk teks (fade + naik sedikit).
  late AnimationController _introController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  /// Pengendali animasi Lottie.
  late AnimationController _lottieController;

  bool _navigated = false;

  /// Komposisi Lottie yang sudah dimuat lebih dulu (preload).
  /// Dimuat sebelum widget tampil supaya animasi langsung mulai dari frame 0
  /// tanpa menunggu parsing file — dengan begitu durasi tampil benar-benar
  /// sama dengan durasi asli animasi.
  LottieComposition? _preloaded;

  /// Waktu mulai animasi dimainkan (untuk hitung durasi nyata).
  DateTime? _animStartedAt;

  /// Batas waktu cadangan: bila animasi tak kunjung termuat/selesai,
  /// splash tetap berpindah halaman agar aplikasi tidak menggantung.
  /// Diberi jeda 2 detik di atas durasi asli animasi (4,92 dtk) supaya
  /// dalam kondisi normal animasi selalu selesai lebih dulu.
  static const Duration _fallbackDelay = Duration(milliseconds: 7000);

  @override
  void initState() {
    super.initState();

    _introController = AnimationController(
      duration: const Duration(milliseconds: 900),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _introController,
      curve: Curves.easeOut,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _introController,
      curve: Curves.easeOutCubic,
    ));

    _lottieController = AnimationController(vsync: this);
    _lottieController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _navigateToNext();
      }
    });

    _introController.forward();

    // Preload komposisi Lottie lebih dulu, baru mainkan.
    _preloadLottie();

    // Jaring pengaman: apa pun yang terjadi, splash tidak boleh macet.
    Future.delayed(_fallbackDelay, _navigateToNext);
  }

  /// Muat komposisi Lottie LEBIH DULU, lalu mainkan.
  ///
  /// Dengan preload, saat widget tampil animasi sudah siap sehingga langsung
  /// mulai dari frame 0. Tanpa preload, Lottie.asset baru mem-parse file saat
  /// widget dibangun — ada jeda ~0,1-0,3 detik sebelum frame pertama muncul,
  /// sehingga total tampil terasa lebih lama dari durasi aslinya.
  Future<void> _preloadLottie() async {
    try {
      final composition = await AssetLottie(
        'assets/student with laptop.lottie',
      ).load();

      if (!mounted) return;
      setState(() => _preloaded = composition);

      // Mainkan tepat selama durasi asli komposisi (4,92 detik untuk 123
      // frame pada 25 fps) — tidak dipercepat, tidak dipotong.
      _lottieController.duration = composition.duration;
      _animStartedAt = DateTime.now();
      _lottieController.forward(from: 0);
    } catch (e) {
      debugPrint('Gagal memuat Lottie: $e');
      // Biarkan jaring pengaman (_fallbackDelay) yang memindahkan halaman.
    }
  }

  Future<void> _navigateToNext() async {
    if (_navigated) return;
    _navigated = true;

    // Catat durasi animasi yang benar-benar tampil (untuk verifikasi).
    if (_animStartedAt != null) {
      final ms = DateTime.now().difference(_animStartedAt!).inMilliseconds;
      debugPrint('[SPLASH] animasi tampil $ms ms (target 4920 ms)');
    }

    final apiService = ApiService();
    final prefs = await SharedPreferences.getInstance();

    String? detectedRole;
    String? studentName = prefs.getString('student_name');
    String? studentNis = prefs.getString('student_nis');
    String? studentClass = prefs.getString('student_class');

    // JIKA ADA SESI LOGIN VIA API (GURU/ADMIN atau SISWA)
    if (apiService.isLoggedIn) {
      try {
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

            // OPTIMASI OFFLINE: kalau role sudah pernah tersimpan, langsung
            // pakai itu dan JANGAN menunggu jaringan. Tanpa ini splash
            // menggantung sampai timeout (bisa 10 detik) setiap kali
            // internet mati — pengguna melihat layar diam tanpa kepastian.
            final cachedRole = prefs.getString('user_role');
            if (cachedRole != null && cachedRole.isNotEmpty) {
              detectedRole = cachedRole == 'Super Admin' ? 'Admin' : cachedRole;
              // Lewati fetch profiles; verifikasi cukup dilakukan server saat
              // request berikutnya (token tetap divalidasi di setiap endpoint).
              return _goToDashboard(prefs, detectedRole, studentName, studentNis, studentClass);
            }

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
        // PENTING: gagal JARINGAN bukan berarti sesi tidak sah.
        //
        // Dulu blok ini memanggil logout() untuk semua error, sehingga saat
        // internet mati atau server sedang down pengguna yang SUDAH login
        // langsung terlempar ke halaman login dan harus memasukkan kata sandi
        // lagi padahal sesinya masih valid. Yang benar: pertahankan sesi,
        // pakai role yang tersimpan, dan biarkan dashboard menampilkan state
        // memuat sampai koneksi pulih.
        debugPrint('Error pre-fetching role: $e');
        final cachedRole = prefs.getString('user_role');
        if (cachedRole != null && cachedRole.isNotEmpty) {
          // Role dari login terakhir — percayai selama token masih ada.
          detectedRole = cachedRole == 'Super Admin' ? 'Admin' : cachedRole;
        } else {
          // Belum pernah tersimpan: pakai klaim token bila memungkinkan.
          final t = prefs.getString('jwt_token') ?? '';
          if (t.isNotEmpty) {
            try {
              final d = JwtDecoder.decode(t);
              if (d['role'] == 'User' || d['nis'] != null) {
                detectedRole = 'User';
                studentNis ??= d['nis']?.toString();
              } else {
                detectedRole = 'Admin'; // fallback aman: tampilkan dashboard
              }
            } catch (_) {
              detectedRole = 'User';
            }
          }
        }
        // SENGAJA tidak logout(): sesi tetap dipakai sampai server menjawab.
      }
    }
    // JIKA TIDAK ADA SESI TAPI ADA DATA SISWA (USER)
    else if (studentNis != null) {
      detectedRole = 'User';
    }

    if (!mounted) return;

    _goToDashboard(prefs, detectedRole, studentName, studentNis, studentClass);
  }

  /// Satu-satunya jalan menuju dashboard dari splash.
  ///
  /// Dipisah agar jalur "role sudah tersimpan" (tanpa jaringan) dan jalur
  /// normal memakai navigasi yang identik — mustahil berbeda perilaku.
  void _goToDashboard(
    SharedPreferences prefs,
    String? detectedRole,
    String? studentName,
    String? studentNis,
    String? studentClass,
  ) {
    if (!mounted) return;

    // ApiService baru membaca token dari penyimpanan lokal (tanpa jaringan),
    // jadi aman dipakai di jalur offline.
    final bool hasSession = ApiService().isLoggedIn || studentNis != null;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => hasSession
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
        transitionDuration: const Duration(milliseconds: 700),
      ),
    );
  }

  @override
  void dispose() {
    _introController.dispose();
    _lottieController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Dengarkan perubahan tema: bila pengguna mengubah mode gelap/terang,
    // token warna adaptif AppColors berubah dan splash ikut disegarkan.
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (context, _) => _buildSplash(context),
    );
  }

  Widget _buildSplash(BuildContext context) {
    final size = MediaQuery.of(context).size;

    // Rasio komposisi Lottie adalah 800 x 700 (1,143).
    // Di HP, lebar adalah patokan aman. Di DESKTOP (lebar 1200+), lebar
    // 78% menghasilkan tinggi > tinggi layar → Overflow. Karena itu ukuran
    // dibatasi oleh lebar DAN tinggi sekaligus, lalu seluruh kolom dibungkus
    // FittedBox sebagai jaring pengaman terakhir.
    final double maxW = size.width * (size.width > 700 ? 0.42 : 0.78);
    final double maxH = size.height * 0.55;
    double lottieWidth = maxW;
    double lottieHeight = lottieWidth / (800 / 700);
    if (lottieHeight > maxH) {
      lottieHeight = maxH;
      lottieWidth = lottieHeight * (800 / 700);
    }

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppColors.pageGradient),
        child: Stack(
          children: [
            // Glow halus dari atas.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: size.height * 0.45,
              child: DecoratedBox(
                decoration:
                    BoxDecoration(gradient: AppColors.headerGlowGradient),
              ),
            ),

            // Dua blob cahaya samar — hanya memberi kedalaman.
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
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  // Jaring pengaman: bila layar sangat pendek (desktop dengan
                  // tinggi kecil / jendela diperkecil), seluruh kolom
                  // dikecilkan proporsional, bukan meluber.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                      // ===== ANIMASI LOTTIE (anak dengan laptop) =====
                      SizedBox(
                        width: lottieWidth,
                        height: lottieHeight,
                        child: _preloaded == null
                            ? _lottieFallback()
                            : Lottie(
                                composition: _preloaded!,
                                controller: _lottieController,
                                fit: BoxFit.contain,
                                alignment: Alignment.center,
                              ),
                      ),

                      const SizedBox(height: 4),

                      // Teks masuk dengan fade + slide lembut.
                      FadeTransition(
                        opacity: _fadeAnimation,
                        child: SlideTransition(
                          position: _slideAnimation,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'TK IT AL-HANIF LEDENG',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textDark,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                AppStrings.tr('Lapor Sekolah · E-Rapor Digital'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              const SizedBox(height: 26),

                              // Progress bar halus
                              SizedBox(
                                width: 140,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    minHeight: 3.5,
                                    backgroundColor: AppColors.trackColor,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      AppColors.brandSolid,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 18),

                              Text(
                                'v1.0.0',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textMuted
                                      .withValues(alpha: 0.8),
                                  letterSpacing: 1.0,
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
            ),
          ],
        ),
      ),
    );
  }

  /// Cadangan bila file Lottie gagal dimuat — tetap tampilkan logo sekolah
  /// supaya splash tidak kosong (tidak pernah gagal total).
  Widget _lottieFallback() {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.brandSoft,
          border: Border.all(
            color: AppColors.brand.withValues(alpha: 0.35),
            width: 1.4,
          ),
        ),
        child: Container(
          width: 130,
          height: 130,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.glassBgStrong,
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: Image.asset('assets/logo.png', fit: BoxFit.contain),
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
