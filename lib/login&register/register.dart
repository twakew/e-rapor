import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../widgets/glass_card.dart';
import '../utils/notification_helper.dart';
import '../utils/push_notification_service.dart';

/// Animasi Lottie untuk header halaman pendaftaran akun.
///
/// Tersedia (di assets/login/):
///  - 'assets/login/daftar_akun.lottie' -> 2 orang mengisi form di ponsel (DIPAKAI)
///
/// Cukup ganti nilai di bawah untuk berganti animasi.
const String kRegisterLottieAsset = 'assets/login/daftar_akun.lottie';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> with LocaleAwareState {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController = TextEditingController();
  bool _isLoading = false;
  bool _isPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;

  Future<void> _register() async {
    if (_emailController.text.isEmpty || 
        _passwordController.text.isEmpty || 
        _nameController.text.isEmpty) {
      NotificationHelper.show(context, 'Semua field harus diisi!', isError: true);
      return;
    }

    // Backend menolak password < 8 karakter — cek di sini agar pesannya jelas.
    if (_passwordController.text.length < 8) {
      NotificationHelper.show(context, 'Kata sandi minimal 8 karakter!', isError: true);
      return;
    }

    if (_passwordController.text != _confirmPasswordController.text) {
      NotificationHelper.show(context, 'Kata sandi tidak cocok!', isError: true);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final response = await ApiService().register(
        _emailController.text.trim(),
        _passwordController.text.trim(),
        _nameController.text.trim(),
      );

      if (response['user'] != null) {
        final userId = response['user']['id'].toString();
        final fullName = _nameController.text.trim();
        await PushNotificationService.requestPermission();
        PushNotificationService.login(userId);
        
        await Future.delayed(const Duration(seconds: 1));

        try {
          await PushNotificationService.sendNotification(
            userId: null, 
            title: 'PENDAFTARAN BARU 👤',
            message: 'Guru baru $fullName telah mendaftar, silakan verifikasi.',
            data: {
              'only_admin': true,
              'include_staff': false,
              'screen': 'verifikasi',
            },
          );
        } catch (e) {
          debugPrint('Gagal kirim notif registrasi: $e');
        }

        // Tidak perlu signout khusus karena ApiService().register tidak menyimpan session
      }

      if (mounted) {
        NotificationHelper.show(context, 'Registrasi Berhasil! Akun Anda sedang menunggu verifikasi admin.');
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        String errMsg = 'Terjadi kesalahan tidak terduga';
        if (error.toString().contains('Email sudah digunakan') || error.toString().contains('already registered')) {
            errMsg = 'Email sudah digunakan!';
        }
        NotificationHelper.show(context, errMsg, isError: true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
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
                  Color(0xFF312E81), // Deep Indigo 900
                  AppColors.brand,
                  AppColors.brandDark,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Stack(
              children: [
                // Ambient Glow Circles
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
                                // Header Back Button Bar
                                Row(
                                  children: [
                                    Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                                      ),
                                      child: IconButton(
                                        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: Colors.white),
                                        onPressed: () => Navigator.pop(context),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Text(
                                      AppStrings.tr('Kembali ke Login'),
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),

                                // Middle Showcase Text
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
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.badge_rounded, color: Colors.amberAccent, size: 14),
                                          SizedBox(width: 6),
                                          Text(
                                            'Registrasi Tenaga Pendidik',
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
                                    const Text(
                                      'Bergabunglah Dengan\nSistem e-Rapor Digital',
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
                                      AppStrings.tr('Daftarkan akun Guru Anda untuk kemudahan input nilai, manajemen absensi siswa, dan pencetakan rapor digital.'),
                                      style: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.85),
                                        fontSize: 12.5,
                                        height: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 16),

                                    // Steps Info Cards
                                    _buildDesktopFeatureCard(
                                      icon: Icons.assignment_ind_rounded,
                                      title: AppStrings.tr('1. Isi Form Pendaftaran'),
                                      subtitle: AppStrings.tr('Gunakan nama lengkap dan email resmi sekolah Anda.'),
                                    ),
                                    const SizedBox(height: 8),
                                    _buildDesktopFeatureCard(
                                      icon: Icons.admin_panel_settings_rounded,
                                      title: '2. Verifikasi oleh Admin',
                                      subtitle: AppStrings.tr('Notifikasi otomatis terkirim ke Admin Sekolah untuk persetujuan.'),
                                    ),
                                    const SizedBox(height: 8),
                                    _buildDesktopFeatureCard(
                                      icon: Icons.login_rounded,
                                      title: AppStrings.tr('3. Masuk & Mulai Mengajar'),
                                      subtitle: AppStrings.tr('Setelah disetujui, login dengan email dan kata sandi Anda.'),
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
            color: AppColors.pageSurface,
            child: Center(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeaderSection(),
                      const SizedBox(height: 24),
                      _buildFormCard(),
                      const SizedBox(height: 20),
                      _buildLoginFooter(),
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
        // Background Gradient Decor
        Positioned(
          top: -size.width * 0.3,
          left: -size.width * 0.2,
          child: Container(
            width: size.width * 0.75,
            height: size.width * 0.75,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppColors.secondaryAdaptive.withValues(alpha: 0.2),
                  AppColors.brandSolid.withValues(alpha: 0.05),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -size.width * 0.25,
          right: -size.width * 0.2,
          child: Container(
            width: size.width * 0.7,
            height: size.width * 0.7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppColors.brandSolid.withValues(alpha: 0.15),
                  AppColors.accentAdaptive.withValues(alpha: 0.1),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),

        SafeArea(
          child: Column(
            children: [
              // Top Custom Header Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.cardWhite,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.brandSolid.withValues(alpha: 0.08),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: IconButton(
                        icon: Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: AppColors.brandInk),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      AppStrings.tr('Pendaftaran Guru'),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textDark,
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildHeaderSection(),
                          const SizedBox(height: 24),
                          _buildFormCard(),
                          const SizedBox(height: 20),
                          _buildLoginFooter(),
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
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

  Widget _buildHeaderSection() {
    return Center(
      child: Column(
        children: [
          // ===== Animasi Lottie (transparan, tanpa bingkai) =====
          // Sengaja tanpa kartu/lingkaran agar menyatu dengan latar gradien,
          // sama seperti animasi di halaman login.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: FractionallySizedBox(
              widthFactor: 0.62,
              child: AspectRatio(
                aspectRatio: 1,
                child: Lottie.asset(
                  kRegisterLottieAsset,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  repeat: true,
                  errorBuilder: (context, error, stackTrace) {
                    // Cadangan: ikon kalau animasi gagal dimuat.
                    return Center(
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: AppColors.accentAdaptive,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Icon(
                          Icons.person_add_alt_1_rounded,
                          size: 40,
                          color: AppColors.brandInk,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            AppStrings.tr('Buat Akun Baru'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              color: AppColors.textDark,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormCard() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.brandSolid.withValues(alpha: 0.06),
            blurRadius: 30,
            offset: Offset(0, 10),
            spreadRadius: 2,
          ),
        ],
        border: Border.all(
          color: AppColors.brandSolid.withValues(alpha: 0.08),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Notice banner for admin approval
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.accentAdaptive.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.brandSolid.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: AppColors.brandInk, size: 18),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    AppStrings.tr('Setelah mendaftar, akun Guru memerlukan verifikasi persetujuan dari Admin Sekolah.'),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.brandInk,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Form Input Fields
          _buildTextField(
            controller: _nameController,
            label: AppStrings.tr('Nama Lengkap'),
            hint: AppStrings.tr('Masukkan nama lengkap Anda'),
            icon: Icons.person_outline_rounded,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller: _emailController,
            label: AppStrings.tr('Alamat Email'),
            hint: AppStrings.tr('Contoh: nama@sekolah.sch.id'),
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller: _passwordController,
            label: 'Kata Sandi',
            hint: 'Minimal 8 karakter',
            icon: Icons.lock_outline_rounded,
            isPassword: true,
            isObscured: !_isPasswordVisible,
            onToggleVisibility: () {
              setState(() => _isPasswordVisible = !_isPasswordVisible);
            },
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller: _confirmPasswordController,
            label: AppStrings.tr('Konfirmasi Kata Sandi'),
            hint: AppStrings.tr('Ulangi kata sandi Anda'),
            icon: Icons.lock_reset_rounded,
            isPassword: true,
            isObscured: !_isConfirmPasswordVisible,
            onToggleVisibility: () {
              setState(() => _isConfirmPasswordVisible = !_isConfirmPasswordVisible);
            },
          ),
          const SizedBox(height: 24),

          // Register Button
          Container(
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                colors: [
                  AppColors.brand,
                  AppColors.brandDark,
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
            child: ElevatedButton(
              onPressed: _isLoading ? null : _register,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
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
                          AppStrings.tr('DAFTAR AKUN GURU'),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(Icons.check_circle_outline_rounded, size: 18),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginFooter() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          AppStrings.tr('Sudah memiliki akun?'),
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            visualDensity: VisualDensity.compact,
          ),
          child: Text(
            AppStrings.tr('Masuk Di Sini'),
            style: TextStyle(
              color: AppColors.brand,
              fontWeight: FontWeight.w900,
              fontSize: 12.5,
            ),
          ),
        ),
      ],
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
            fillColor: AppColors.backgroundColor,
            contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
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
