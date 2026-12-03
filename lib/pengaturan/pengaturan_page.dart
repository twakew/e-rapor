import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:laporsekolaherapor/services/realtime_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:laporsekolaherapor/config/theme_controller.dart';
import 'package:laporsekolaherapor/config/locale_controller.dart';
import 'package:laporsekolaherapor/config/app_strings.dart';
import '../services/update_service.dart';
import '../utils/push_notification_service.dart';
import '../dasbhor/profil_page.dart';
import '../login&register/loginpath.dart';
import 'verifikasi_akun_page.dart';
import 'daftar_akun_page.dart';
import 'ganti_password_page.dart';

class PengaturanPage extends StatefulWidget {
  final bool isEmbedded;
  final Function(int)? onNavigate;
  const PengaturanPage({super.key, this.isEmbedded = false, this.onNavigate});

  @override
  State<PengaturanPage> createState() => _PengaturanPageState();
}

class _PengaturanPageState extends State<PengaturanPage> {
  final apiService = ApiService();
  String _userRole = 'User';
  // Pemicu rebuild untuk toggle notifikasi (nilai asli ada di service).
  final _NotifRefresh _notifNotifier = _NotifRefresh();

  @override
  void dispose() {
    LocaleController.instance.removeListener(_onLocaleChanged);
    _notifNotifier.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    LocaleController.instance.addListener(_onLocaleChanged);
    _fetchUserRole();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _fetchUserRole() async {
    final prefs = await SharedPreferences.getInstance();
    String token = prefs.getString('jwt_token') ?? '';
    
    if (token.isEmpty) {
      if (mounted) setState(() => _userRole = 'User');
      return;
    }
    try {
      Map<String, dynamic> decodedToken = JwtDecoder.decode(token);
      String userId = decodedToken['id'];

      // Token siswa (role 'User', punya klaim 'nis') — jangan baca tabel profiles.
      if (decodedToken['role'] == 'User' || decodedToken['nis'] != null) {
        if (mounted) setState(() => _userRole = 'User');
        return;
      }

      final data = await apiService.getRow('profiles', userId);
      final role = data['role']?.toString() ?? 'User';
      // Normalisasi Super Admin -> Admin supaya UI konsisten
      if (mounted) setState(() => _userRole = role == 'Super Admin' ? 'Admin' : role);
    } catch (e) {
      debugPrint('Error fetching role: $e');
      if (mounted) setState(() => _userRole = 'User');
    }
  }

  Future<void> _signOut() async {
    PushNotificationService.logout();
    RealtimeService.instance.stop();
    // Bersihkan sesi siswa lokal (NIS) agar tak nyangkut balik ke dashboard.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('student_name');
    await prefs.remove('student_nis');
    await prefs.remove('student_class');
    await prefs.remove('user_role');
    await apiService.logout();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => LoginPage()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    bool isMobile = MediaQuery.of(context).size.width < 600;
    return Scaffold(
      // Transparan saat embedded di dashboard agar aurora tembus.
      backgroundColor: widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor,
      body: ListView(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: isMobile ? 12 : 8),
        children: [
          // Header Judul Custom (Bukan AppBar)
          Padding(
            padding: EdgeInsets.fromLTRB(4, isMobile ? 4 : 16, 4, isMobile ? 16 : 24),
            child: Row(
              children: [
                if (!widget.isEmbedded) ...[
                  IconButton(
                    icon: Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.isDark ? AppColors.primaryAdaptive : AppColors.primary, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                  SizedBox(width: 8),
                ],
                Text(
                  AppStrings.t('pengaturan'),
                  style: TextStyle(
                    fontSize: isMobile ? 20 : 26,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textDark,
                  ),
                ),
              ],
            ),
          ),
          
          _buildSectionTitle(AppStrings.t('akun')),
          const SizedBox(height: 12),
          _buildSettingsCard([
            _buildSettingsTile(
              icon: Icons.person_outline_rounded,
              title: AppStrings.t('profil_saya'),
              subtitle: AppStrings.t('profil_saya_sub'),
              onTap: () {
                if (widget.isEmbedded && widget.onNavigate != null) {
                  widget.onNavigate!(9); // Index untuk Profil Saya
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const ProfilPage()),
                  );
                }
              },
            ),
            if (_userRole == 'Admin') ...[
              _buildDivider(),
              _buildSettingsTile(
                icon: Icons.verified_user_outlined,
                title: AppStrings.t('verifikasi_pendaftaran'),
                subtitle: AppStrings.t('verifikasi_sub'),
                onTap: () {
                  if (widget.isEmbedded && widget.onNavigate != null) {
                    widget.onNavigate!(22);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const VerifikasiAkunPage()),
                    );
                  }
                },
              ),
              _buildDivider(),
              _buildSettingsTile(
                icon: Icons.people_outline_rounded,
                title: AppStrings.t('daftar_akun'),
                subtitle: AppStrings.t('daftar_akun_sub'),
                onTap: () {
                  if (widget.isEmbedded && widget.onNavigate != null) {
                    widget.onNavigate!(23);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => const DaftarAkunPage()),
                    );
                  }
                },
              ),
            ],
            _buildDivider(),
            _buildSettingsTile(
              icon: Icons.lock_outline_rounded,
              title: AppStrings.t('keamanan'),
              subtitle: AppStrings.t('keamanan_sub'),
              onTap: () {
                // Siswa kini bisa ganti kata sandi sendiri (endpoint backend
                // memperbarui students.password_hash untuk token role 'User').
                if (widget.isEmbedded && widget.onNavigate != null) {
                  widget.onNavigate!(24); // Index baru untuk Keamanan
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const GantiPasswordPage()),
                  );
                }
              },
            ),
          ]),
          const SizedBox(height: 24),
          _buildSectionTitle(AppStrings.t('aplikasi')),
          const SizedBox(height: 12),
          _buildSettingsCard([
            // Toggle Mode Gelap — fungsional, tersimpan di SharedPreferences.
            ListenableBuilder(
              listenable: ThemeController.instance,
              builder: (context, _) {
                final dark = ThemeController.instance.isDark ||
                    (ThemeController.instance.mode == ThemeMode.system && AppColors.isDark);
                return SwitchListTile(
                  value: dark,
                  onChanged: (v) => ThemeController.instance.setDark(v),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.brand,
                  secondary: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (AppColors.isDark ? AppColors.brand : AppColors.primary).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.dark_mode_outlined,
                      color: AppColors.isDark ? AppColors.brand : AppColors.primary,
                      size: 24,
                    ),
                  ),
                  title: Text(
                    AppStrings.t('mode_gelap'),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textDark),
                  ),
                  subtitle: Text(
                    AppStrings.t('mode_gelap_sub'),
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                );
              },
            ),
            _buildDivider(),
            // Cek pembaruan: bandingkan versi terpasang dengan manifest server
            // (GET /app/version). Bisa juga dipicu otomatis saat app dibuka.
            _buildSettingsTile(
              icon: Icons.system_update_alt_rounded,
              title: AppStrings.tr('Cek pembaruan'),
              subtitle: AppStrings.tr('Periksa versi terbaru aplikasi'),
              onTap: () => UpdateService.check(context, silent: false),
            ),
            _buildDivider(),
            // Toggle Notifikasi — fungsional, tersimpan di SharedPreferences.
            // Menghentikan notifikasi lokal (SSE) maupun push (FCM).
            ListenableBuilder(
              listenable: _notifNotifier,
              builder: (context, _) {
                return SwitchListTile(
                  value: PushNotificationService.notifEnabled,
                  onChanged: (v) async {
                    await PushNotificationService.setNotifEnabled(v);
                    _notifNotifier.refresh();
                  },
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.brand,
                  secondary: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (AppColors.isDark ? AppColors.brand : AppColors.primary).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.notifications_none_rounded,
                      color: AppColors.isDark ? AppColors.brand : AppColors.primary,
                      size: 24,
                    ),
                  ),
                  title: Text(
                    AppStrings.t('notifikasi'),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textDark),
                  ),
                  subtitle: Text(
                    PushNotificationService.notifEnabled
                        ? AppStrings.t('notifikasi_aktif')
                        : AppStrings.t('notifikasi_mati'),
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                );
              },
            ),
            _buildDivider(),
            // Menu Bahasa — fungsional. Membuka dialog pilihan Indonesia/Inggris.
            // Bahasa disimpan di SharedPreferences lewat LocaleController.
            ListenableBuilder(
              listenable: LocaleController.instance,
              builder: (context, _) {
                final code = LocaleController.instance.code;
                return _buildSettingsTile(
                  icon: Icons.translate_rounded,
                  title: AppStrings.t('bahasa'),
                  subtitle: LocaleController.displayName(code),
                  onTap: _showLanguageDialog,
                );
              },
            ),
            _buildDivider(),
            _buildSettingsTile(
              icon: Icons.info_outline_rounded,
              title: AppStrings.t('tentang_aplikasi'),
              subtitle: '${AppStrings.t('versi')} 1.0.0',
              onTap: () {
                showAboutDialog(
                  context: context,
                  applicationName: 'Lapor Sekolah E-Rapor',
                  applicationVersion: '1.0.0',
                  applicationIcon: Image.asset('assets/logo.png', width: 50, height: 50, errorBuilder: (c, e, s) => const Icon(Icons.school, size: 50)),
                  children: [
                    Text(AppStrings.tr('Aplikasi pengelolaan administrasi sekolah TK-IT AL-HANIF.')),
                  ],
                );
              },
            ),
          ]),
          const SizedBox(height: 32),
          _buildSettingsCard([
            _buildSettingsTile(
              icon: Icons.logout_rounded,
              title: AppStrings.t('keluar'),
              titleColor: Colors.redAccent,
              iconColor: Colors.redAccent,
              showTrailing: false,
              onTap: () {
                showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(AppStrings.t('keluar')),
                    content: Text(AppStrings.tr('Apakah Anda yakin ingin keluar dari akun?')),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(AppStrings.t('batal')),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _signOut();
                        },
                        child: Text(AppStrings.t('keluar'), style: const TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ),
                );
              },
            ),
          ]),
          const SizedBox(height: 40),
        ],
      ),
    );
  }




  /// Dialog pilihan bahasa (Indonesia / Inggris). Pilihan langsung
  /// diterapkan & disimpan; MaterialApp di-rebuild lewat LocaleController.
  Future<void> _showLanguageDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: LocaleController.instance,
          builder: (ctx, _) {
            final current = LocaleController.instance.code;
            return AlertDialog(
              title: Text(AppStrings.t('pilih_bahasa')),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildLanguageOption(
                    ctx,
                    code: 'id',
                    label: 'Bahasa Indonesia',
                    sub: 'Bahasa pengantar aplikasi dalam Bahasa Indonesia',
                    selected: current == 'id',
                  ),
                  _buildLanguageOption(
                    ctx,
                    code: 'en',
                    label: 'English',
                    sub: 'App interface language in English',
                    selected: current == 'en',
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(AppStrings.t('tutup')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildLanguageOption(
    BuildContext ctx, {
    required String code,
    required String label,
    required String sub,
    required bool selected,
  }) {
    final accent = AppColors.isDark ? AppColors.brand : AppColors.primary;
    return ListTile(
      onTap: () async {
        await LocaleController.instance.setLanguage(code);
        if (ctx.mounted) Navigator.pop(ctx);
      },
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected ? accent : AppColors.textMuted,
      ),
      title: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: selected ? accent : AppColors.textDark,
        ),
      ),
      subtitle: Text(
        sub,
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: AppColors.textDark,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildSettingsCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }

  Widget _buildSettingsTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    Color? iconColor,
    Color? titleColor,
    bool showTrailing = true,
  }) {
    final Color effectiveColor = iconColor ?? (AppColors.isDark ? AppColors.brand : AppColors.primary);
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: effectiveColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: effectiveColor, size: 24),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 15,
          color: titleColor ?? AppColors.textDark,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            )
          : null,
      trailing: showTrailing
          ? Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.textSecondary)
          : null,
    );
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      indent: 68,
      endIndent: 16,
      color: AppColors.textMuted,
    );
  }

}

/// Pemicu rebuild sederhana untuk SwitchListTile notifikasi. Nilai
/// sebenarnya disimpan di [PushNotificationService]; ini hanya agar UI
/// ikut berubah saat toggle ditekan.
class _NotifRefresh extends ChangeNotifier {
  void refresh() => notifyListeners();
}
