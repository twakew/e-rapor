import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:laporsekolaherapor/services/realtime_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:laporsekolaherapor/widgets/glass_card.dart';
import 'dart:async';
import '../utils/notification_helper.dart';
import '../utils/push_notification_service.dart';
import '../dasbhor/dasbhor.dart';
import 'register.dart';

/// Animasi Lottie untuk header halaman login.
///
/// Tersedia 3 pilihan (semua sudah ada di assets/login/):
///  - 'assets/login/anak_belajar.lottie'  -> 2 anak TK sedang menulis (default)
///  - 'assets/login/baca_quran.lottie'    -> 2 anak berpeci membaca Al-Qur'an
///  - 'assets/login/login_aman.lottie'    -> figur di layar login + perisai aman
///
/// Cukup ganti nilai di bawah untuk berganti animasi.
const String kLoginLottieAsset = 'assets/login/anak_belajar.lottie';

class LoginPage extends StatefulWidget {
  final String? initialEmail;

  const LoginPage({super.key, this.initialEmail});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with LocaleAwareState {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isPasswordVisible = false;

  @override
  void initState() {
    super.initState();
    _emailController.text = widget.initialEmail ?? '';
    // Cek apakah ada blokir yang masih aktif dari sesi sebelumnya
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPersistedBlock();
    });
  }

  Future<void> _checkPersistedBlock() async {
    final prefs = await SharedPreferences.getInstance();
    final expiry = prefs.getInt('login_block_expiry') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;

    if (expiry > now) {
      final remaining = ((expiry - now) / 1000).round();
      if (mounted && remaining > 0) {
        _showCountdownDialog(remaining);
      }
    }
  }

  void _showCountdownDialog(int initialSeconds) {
    // Simpan waktu kadaluarsa ke SharedPreferences agar tetap ada saat aplikasi dibuka ulang
    SharedPreferences.getInstance().then((prefs) {
      final expiry = DateTime.now().add(Duration(seconds: initialSeconds)).millisecondsSinceEpoch;
      prefs.setInt('login_block_expiry', expiry);
    });

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => _CountdownDialog(initialSeconds: initialSeconds),
    );
  }

  /// Reset kata sandi lewat EMAIL berisi LINK.
  ///  1. masukkan email akun -> server kirim tautan reset
  ///  2. buka tautan di email -> atur kata sandi baru di halaman web
  /// Hanya untuk akun yang sudah terdaftar & terverifikasi.
  Future<void> _forgotPassword() async {
    final emailCtrl = TextEditingController();
    bool busy = false;
    bool terkirim = false;
    String? info;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          Future<void> kirim() async {
            final email = emailCtrl.text.trim();
            if (!email.contains('@')) {
              setSt(() => info = 'Masukkan alamat email yang valid.');
              return;
            }
            setSt(() { busy = true; info = null; });
            try {
              await ApiService().forgotPassword(email);
              if (!ctx.mounted) return;
              setSt(() { busy = false; terkirim = true; });
            } catch (e) {
              if (!ctx.mounted) return;
              setSt(() {
                busy = false;
                info = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          return Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            elevation: 10,
            backgroundColor: AppColors.cardWhite,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.all(24.0),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: terkirim ? const Color(0xFFECFDF5) : AppColors.accentAdaptive,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          terkirim ? Icons.mark_email_read_rounded : Icons.lock_reset_rounded,
                          size: 32,
                          color: terkirim ? const Color(0xFF047857) : AppColors.brandInk,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      terkirim ? 'Cek Email Anda' : 'Lupa Kata Sandi',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      terkirim
                          ? 'Kami sudah mengirim tautan reset ke\n${emailCtrl.text.trim()}\n\nBuka tautan itu, lalu atur kata sandi baru Anda.'
                          : 'Masukkan email akun Anda. Kami akan mengirim tautan untuk mengatur kata sandi baru.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (!terkirim) ...[
                      TextField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        enabled: !busy,
                        decoration: InputDecoration(
                          labelText: 'Email',
                          hintText: 'nama@email.com',
                          prefixIcon: const Icon(Icons.mail_outline_rounded),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      if (info != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(info!,
                              style: TextStyle(fontSize: 12, color: Colors.red.shade700)),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: busy ? null : () => Navigator.pop(ctx),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                                side: BorderSide(color: AppColors.borderColor),
                                foregroundColor: AppColors.textSecondary,
                              ),
                              child: const Text('Batal',
                                  style: TextStyle(fontWeight: FontWeight.w600)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: busy ? null : kirim,
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              child: busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white))
                                  : const Text('Kirim Tautan',
                                      style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.info_outline_rounded,
                                    size: 16, color: Color(0xFF1D4ED8)),
                                const SizedBox(width: 6),
                                Text('Tautan berlaku 15 menit',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.blue.shade800)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Tidak menemukan email? Periksa folder Spam / Promosi.',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.5,
                                  color: Colors.blue.shade900),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Mengerti',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () {
                                setSt(() {
                                  terkirim = false;
                                  info = null;
                                });
                              },
                        child: const Text('Kirim ulang / ganti email',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      'Hanya akun yang sudah terdaftar & terverifikasi yang dapat direset.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }



  Future<void> _login() async {
    String identifier = _emailController.text.trim();
    String password = _passwordController.text.trim();

    if (identifier.isEmpty || password.isEmpty) {
      NotificationHelper.show(context, 'NIS/Email dan password harus diisi', isError: true);
      return;
    }

    setState(() => _isLoading = true);
    try {
      // --- JALUR LOGIN KHUSUS SISWA (NIS) ---
      if (RegExp(r'^[0-9]+$').hasMatch(identifier)) {
        try {
          final response = await ApiService().studentLogin(identifier, password);
          final student = response['user'];

          unawaited(SharedPreferences.getInstance().then((prefs) {
            prefs.setString('student_name', student['name']);
            prefs.setString('student_nis', student['nis']);
            prefs.setString('student_class', student['class'] ?? '');
            prefs.setString('user_role', 'User');
          }));

          PushNotificationService.login(student['nis'].toString());
          // Hapus semua tag role lama sebersih mungkin Melalui Service
          PushNotificationService.removeTag('role');
          PushNotificationService.setTag('role', 'user');
          debugPrint('FCM: Role Admin/Guru dibersihkan, di-set ke User');

          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (context) => DasbhorPage(
                  initialRole: 'User',
                  studentName: student['name'],
                  studentNis: student['nis'],
                  studentClass: student['class'],
                ),
              ),
            );
          }
          return;
        } catch (e) {
          if (mounted) {
            final msg = e.toString();
            if (msg.contains('Terlalu banyak percobaan')) {
              _showCountdownDialog(15); // cooldown login: 15 detik
            } else if (msg.contains('Kata sandi NIS salah')) {
              NotificationHelper.show(context, 'Kata sandi NIS salah!', isError: true);
            } else if (msg.contains('NIS tidak ditemukan')) {
              NotificationHelper.show(context, 'NIS tidak ditemukan.', isError: true);
            } else {
              NotificationHelper.show(context, 'Gagal masuk. Cek koneksi & NIS Anda.', isError: true);
            }
            setState(() => _isLoading = false);
          }
          return;
        }
      }

      // --- JALUR LOGIN GURU / ADMIN (EMAIL) ---
      final String emailFinal = identifier.contains('@') ? identifier : '$identifier@alhanif.id';

      // Lockout & pencatatan kegagalan ditangani backend (/auth/login):
      // pre-check RPC di sini tidak berguna karena belum ada token.
      final response = await ApiService().login(emailFinal, password);

      if (response['token'] != null) {
        final user = response['user'];
        final profileData = await ApiService().getRow('profiles', user['id'].toString());

        if (profileData['is_verified'] != true) {
          await ApiService().logout();
          if (mounted) NotificationHelper.show(context, 'Akun belum diverifikasi Admin.', isError: true);
          setState(() => _isLoading = false);
          return;
        }

        final role = profileData['role'].toString() == 'Super Admin' ? 'Admin' : profileData['role'].toString();

        PushNotificationService.login(user['id'].toString());
        PushNotificationService.setTag('role', role.toLowerCase());
        // Sambungkan realtime dengan token baru.
        RealtimeService.instance.start();

        if (mounted) {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => DasbhorPage(initialRole: role)));
        }
      }
    } catch (error) {
      String errorMessage = error.toString();

      if (errorMessage.contains('Terlalu banyak percobaan')) {
        if (mounted) _showCountdownDialog(15); // cooldown login: 15 detik
      } else if (errorMessage.contains('belum diverifikasi')) {
        if (mounted) NotificationHelper.show(context, 'Akun belum diverifikasi Admin.', isError: true);
      } else if (errorMessage.contains('minimal 8 karakter')) {
        if (mounted) NotificationHelper.show(context, 'Password minimal 8 karakter.', isError: true);
      } else if (errorMessage.contains('Invalid email or password') ||
          errorMessage.contains('Invalid login credentials') ||
          errorMessage.contains('Login gagal')) {
        if (mounted) NotificationHelper.show(context, 'Kata sandi Email salah!', isError: true);
      } else {
        if (mounted) NotificationHelper.show(context, 'Gagal masuk. Cek koneksi & akun Anda.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _goToRegister() {
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => const RegisterPage(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(1.0, 0.0);
          const end = Offset.zero;
          const curve = Curves.easeInOutQuart;
          var border = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
          return SlideTransition(position: animation.drive(border), child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      body: AuroraBackground(
        compact: MediaQuery.of(context).size.width < 900,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 900) {
              return _buildDesktopLayout(context);
            } else {
              return _buildMobileLayout(context);
            }
          },
        ),
      ),
    );
  }

  // --- DESKTOP LAYOUT (2-COLUMN SPLIT SCREEN) ---
  Widget _buildDesktopLayout(BuildContext context) {
    return Row(
      children: [
        // Left Branding Showcase Panel
        Expanded(
          flex: 5,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF0B1020), // Deep navy — vibe coding
                  Color(0xFF1E3A8A), // Indigo 900
                  AppColors.brand,   // Indigo 500
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Stack(
              children: [
                // Background Ambient Glow Circles
                Positioned(
                  top: -80,
                  left: -80,
                  child: Container(
                    width: 320,
                    height: 320,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                ),
                Positioned(
                  bottom: -100,
                  right: -50,
                  child: Container(
                    width: 400,
                    height: 400,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),

                // Main Content Showcase with Scroll & Flex Protection
                LayoutBuilder(
                  builder: (context, leftConstraints) {
                    return SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: leftConstraints.maxHeight,
                        ),
                        child: IntrinsicHeight(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 40.0, vertical: 28.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                // Header Badge
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                                      ),
                                      child: const Hero(
                                        tag: 'app_logo',
                                        child: Icon(Icons.school_rounded, color: Colors.white, size: 24),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          AppStrings.tr('e-Rapor Mobile'),
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 18,
                                            letterSpacing: -0.3,
                                          ),
                                        ),
                                        Text(
                                          AppStrings.t('sistem_informasi_akademik'),
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.75),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),

                                // Middle Feature Highlights
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.star_rounded, color: Colors.amberAccent, size: 14),
                                          const SizedBox(width: 6),
                                          Text(
                                            AppStrings.t('badge_portal'),
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      AppStrings.t('hero_judul'),
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                        height: 1.2,
                                        letterSpacing: -0.8,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      AppStrings.t('hero_sub'),
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.85),
                                        fontSize: 12.5,
                                        height: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 16),

                                    // Feature Cards List
                                    _buildDesktopFeatureCard(
                                      icon: Icons.analytics_rounded,
                                      title: AppStrings.t('fitur_rapor_judul'),
                                      subtitle: AppStrings.t('fitur_rapor_sub'),
                                    ),
                                    const SizedBox(height: 8),
                                    _buildDesktopFeatureCard(
                                      icon: Icons.shield_outlined,
                                      title: AppStrings.t('fitur_aman_judul'),
                                      subtitle: AppStrings.t('fitur_aman_sub'),
                                    ),
                                    const SizedBox(height: 8),
                                    _buildDesktopFeatureCard(
                                      icon: Icons.bolt_rounded,
                                      title: AppStrings.t('fitur_realtime_judul'),
                                      subtitle: AppStrings.t('fitur_realtime_sub'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),

                                // Footer Copyright
                                Text(
                                  '© ${DateTime.now().year} e-Rapor Mobile System. All rights reserved.',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.6),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),

        // Right Form Card Panel
        Expanded(
          flex: 4,
          child: Container(
            color: AppColors.backgroundColor,
            child: Center(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFormCardHeader(),
                      const SizedBox(height: 24),
                      _buildFormCardContent(),
                      const SizedBox(height: 20),
                      _buildRegisterFooter(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // --- MOBILE LAYOUT (SINGLE COLUMN SCROLL) ---
  Widget _buildMobileLayout(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Stack(
      children: [
        // Background Ambient Decor — aurora sky/indigo ala vibe coding.
        Positioned(
          top: -size.width * 0.35,
          right: -size.width * 0.25,
          child: Container(
            width: size.width * 0.85,
            height: size.width * 0.85,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppColors.sky.withValues(alpha: 0.28),
                  AppColors.sky.withValues(alpha: 0.06),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -size.width * 0.3,
          left: -size.width * 0.3,
          child: Container(
            width: size.width * 0.75,
            height: size.width * 0.75,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppColors.brand.withValues(alpha: 0.24),
                  AppColors.brand.withValues(alpha: 0.08),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),

        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildFormCardHeader(),
                    const SizedBox(height: 24),
                    _buildFormCardContent(),
                    const SizedBox(height: 20),
                    _buildRegisterFooter(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // --- HELPER COMPONENTS ---
  Widget _buildDesktopFeatureCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormCardHeader() {
    return Column(
      children: [
        // ===== Animasi Lottie header =====
        // Bingkai lembut + glow, animasi di tengahnya. Ukuran sengaja
        // sedang (bukan penuh layar) agar form login tetap terlihat
        // tanpa harus menggulir di HP kecil.
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [
                AppColors.brandSolid.withValues(alpha: 0.18),
                AppColors.secondaryAdaptive.withValues(alpha: 0.04),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Container(
            width: 132,
            height: 132,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.glassBg,
              boxShadow: [
                BoxShadow(
                  color: AppColors.sky.withValues(alpha: 0.22),
                  blurRadius: 26,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipOval(
              child: Lottie.asset(
                kLoginLottieAsset,
                fit: BoxFit.contain,
                alignment: Alignment.center,
                repeat: true,
                errorBuilder: (context, error, stackTrace) {
                  // Cadangan: kalau animasi gagal dimuat, tampilkan ikon
                  // sekolah supaya header tidak kosong.
                  return Container(
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.school_rounded,
                      size: 38,
                      color: Colors.white,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.brandSolid.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.brandSolid.withValues(alpha: 0.15),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_user_rounded, size: 14, color: AppColors.brandInk),
              SizedBox(width: 6),
              Text(
                AppStrings.t('aplikasi_erapor_digital'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.brandInk,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          AppStrings.t('selamat_datang_emoji'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w900,
            color: AppColors.textDark,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          AppStrings.t('login_tagline'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildFormCardContent() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.glassBg,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.brand.withValues(alpha: 0.12),
            blurRadius: 30,
            offset: Offset(0, 10),
            spreadRadius: 2,
          ),
        ],
        border: Border.all(
          color: AppColors.glassBorder,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Input Fields
          _buildTextField(
            controller: _emailController,
            label: AppStrings.t('nis_atau_email'),
            hint: AppStrings.t('nis_atau_email_hint'),
            icon: Icons.badge_outlined,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller: _passwordController,
            label: AppStrings.t('kata_sandi'),
            hint: AppStrings.t('kata_sandi_hint'),
            icon: Icons.lock_outline_rounded,
            isPassword: true,
            isObscured: !_isPasswordVisible,
            onToggleVisibility: () {
              setState(() => _isPasswordVisible = !_isPasswordVisible);
            },
          ),

          // Forgot Password Button
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _forgotPassword,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.brand,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              ),
              child: const Text(
                'Lupa Kata Sandi?',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Login Button
          // PENTING: jangan pakai ElevatedButton di dalam Container bergradien.
          // ElevatedButton punya Material sendiri yang menutupi gradient di
          // Android sehingga teks jadi tak terlihat. Pakai InkWell + Text.
          Container(
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                colors: [
                  AppColors.sky,
                  AppColors.brand,
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.brandSolid.withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _isLoading ? null : _login,
                child: Center(
                  child: _isLoading
                      ? const SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              AppStrings.t('masuk_sekarang'),
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                            SizedBox(width: 8),
                            Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterFooter() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        // Kartu info harus ikut tema — sebelumnya putih transparan, sehingga di
        // mode gelap jadi kotak terang dengan teks abu terang (tak terbaca).
        color: AppColors.isDark
            ? AppColors.cardWhite
            : Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.isDark
              ? AppColors.borderColor
              : AppColors.brandSolid.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                AppStrings.t('belum_punya_akun'),
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              TextButton(
                onPressed: _goToRegister,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text(
                  'Hubungi Admin',
                  style: TextStyle(
                    color: AppColors.brand,
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            AppStrings.t('masuk_pakai_nis'),
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool isPassword = false,
    bool isObscured = false,
    VoidCallback? onToggleVisibility,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textDark,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          obscureText: isObscured,
          keyboardType: keyboardType,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
            color: AppColors.textDark,
          ),
          decoration: InputDecoration(
            prefixIcon: Container(
              margin: const EdgeInsets.only(left: 8, right: 8, top: 6, bottom: 6),
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: AppColors.accentAdaptive,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppColors.brandInk, size: 18),
            ),
            suffixIcon: isPassword
                ? IconButton(
                    icon: Icon(
                      isObscured ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      color: AppColors.textMuted,
                      size: 18,
                    ),
                    onPressed: onToggleVisibility,
                  )
                : null,
            filled: true,
            fillColor: AppColors.glassBg,
            contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: AppColors.glassBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: AppColors.glassBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: AppColors.brandInk, width: 1.8),
            ),
            hintText: hint,
            hintStyle: TextStyle(
              color: AppColors.textMuted,
              fontWeight: FontWeight.normal,
              fontSize: 12.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _CountdownDialog extends StatefulWidget {
  final int initialSeconds;
  const _CountdownDialog({required this.initialSeconds});

  @override
  State<_CountdownDialog> createState() => _CountdownDialogState();
}

class _CountdownDialogState extends State<_CountdownDialog> {
  late int _remaining;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _remaining = widget.initialSeconds;
    _startTimer();
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remaining > 0) {
        if (mounted) {
          setState(() => _remaining--);
        }
      } else {
        _timer?.cancel();
        // Hapus status blokir jika waktu sudah habis
        SharedPreferences.getInstance().then((prefs) => prefs.remove('login_block_expiry'));
        if (mounted) {
          Navigator.of(context).pop();
        }
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false, // Mencegah user keluar menggunakan tombol back
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        elevation: 12,
        backgroundColor: AppColors.cardWhite,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.all(28.0),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.timer_off_rounded,
                    size: 52,
                    color: Colors.red.shade600,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Akses Ditangguhkan',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Terlalu banyak percobaan login yang gagal.\nSilakan tunggu hingga waktu hitung mundur selesai.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.red.shade500,
                        Colors.red.shade700,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.red.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$_remaining',
                        style: const TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'DETIK',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2,
                          fontSize: 13,
                          color: Colors.white,
                        ),
                      ),
                    ],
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
