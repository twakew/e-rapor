import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:laporsekolaherapor/services/realtime_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:laporsekolaherapor/config/theme_controller.dart';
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
    _notifNotifier.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _fetchUserRole();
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
                  'Pengaturan',
                  style: TextStyle(
                    fontSize: isMobile ? 20 : 26,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textDark,
                  ),
                ),
              ],
            ),
          ),
          
          _buildSectionTitle('Akun'),
          const SizedBox(height: 12),
          _buildSettingsCard([
            _buildSettingsTile(
              icon: Icons.person_outline_rounded,
              title: 'Profil Saya',
              subtitle: 'Kelola informasi profil Anda',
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
                title: 'Verifikasi Pendaftaran',
                subtitle: 'Setujui akun pendaftar baru',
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
                title: 'Daftar Akun Terdaftar',
                subtitle: 'Lihat semua pengguna aplikasi',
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
              title: 'Keamanan',
              subtitle: 'Ganti kata sandi',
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
          _buildSectionTitle('Aplikasi'),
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
                    'Mode Gelap',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textDark),
                  ),
                  subtitle: Text(
                    'Tampilan gelap ala vibe coding',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                );
              },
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
                    'Notifikasi',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textDark),
                  ),
                  subtitle: Text(
                    PushNotificationService.notifEnabled
                        ? 'Notifikasi aktif'
                        : 'Notifikasi dimatikan',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                );
              },
            ),
            _buildDivider(),
            _buildSettingsTile(
              icon: Icons.info_outline_rounded,
              title: 'Tentang Aplikasi',
              subtitle: 'Versi 1.0.0',
              onTap: () {
                showAboutDialog(
                  context: context,
                  applicationName: 'Lapor Sekolah E-Rapor',
                  applicationVersion: '1.0.0',
                  applicationIcon: Image.asset('assets/logo.png', width: 50, height: 50, errorBuilder: (c, e, s) => const Icon(Icons.school, size: 50)),
                  children: [
                    const Text('Aplikasi pengelolaan administrasi sekolah TK-IT AL-HANIF.'),
                  ],
                );
              },
            ),
          ]),
          const SizedBox(height: 32),
          _buildSettingsCard([
            _buildSettingsTile(
              icon: Icons.logout_rounded,
              title: 'Keluar',
              titleColor: Colors.redAccent,
              iconColor: Colors.redAccent,
              showTrailing: false,
              onTap: () {
                showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Keluar'),
                    content: const Text('Apakah Anda yakin ingin keluar dari akun?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Batal'),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _signOut();
                        },
                        child: const Text('Keluar', style: TextStyle(color: Colors.redAccent)),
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
