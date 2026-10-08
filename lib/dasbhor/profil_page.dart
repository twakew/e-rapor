import 'package:flutter/material.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:laporsekolaherapor/services/realtime_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:laporsekolaherapor/config/theme_controller.dart';
import 'package:intl/intl.dart';
import '../pengaturan/pengaturan_page.dart';
import '../pengaturan/ganti_password_page.dart';
import '../login&register/loginpath.dart';
import '../utils/push_notification_service.dart';
import '../dokumentasi/panduan_page.dart';

class ProfilPage extends StatefulWidget {
  final String? userRole;
  final String? studentNis;
  final String? studentName;
  final String? studentClass;
  final bool isEmbedded;
  final int returnIndex;
  final Function(int)? onNavigate;

  const ProfilPage({
    super.key,
    this.userRole,
    this.studentNis,
    this.studentName,
    this.studentClass,
    this.isEmbedded = false,
    this.returnIndex = 0,
    this.onNavigate,
  });

  @override
  State<ProfilPage> createState() => _ProfilPageState();
}

class _ProfilPageState extends State<ProfilPage> {
  final apiService = ApiService();
  bool _isLoading = true;
  dynamic _userData;
  Map<String, dynamic>? _schoolData;
  String? _role;

  // --- Color Palette ---
  Color get primaryTeal => AppColors.isDark ? AppColors.brand : AppColors.primary;
  Color get secondaryTeal => AppColors.secondary;
  Color get accentGreen => AppColors.accentAdaptive;
  // Transparan HANYA saat embedded di dashboard (agar aurora tembus).
  // Saat dibuka standalone (mis. dari notifikasi), tetap opaque.
  Color get backgroundColor =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;

  String get _initials {
    final name = _userData?['name']?.toString() ?? '';
    if (name.isEmpty) return '?';
    final parts = name.split(' ');
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    return parts[0][0].toUpperCase();
  }

  @override
  void initState() {
    super.initState();
    LocaleController.instance.addListener(_onLocaleChanged);
    _role = widget.userRole;
    _fetchProfileData();
  }

  // ═══════════════════════════════════════════════════════════════════
  //  DATA FETCHING
  // ═══════════════════════════════════════════════════════════════════
  Future<void> _fetchProfileData() async {
    setState(() => _isLoading = true);
    final prefs = await SharedPreferences.getInstance();
    String token = prefs.getString('jwt_token') ?? '';
    Map<String, dynamic>? decodedToken;
    if (token.isNotEmpty) {
      decodedToken = JwtDecoder.decode(token);
    }
    
    // Jalankan fetch profile dan school data secara paralel
    await Future.wait([
      _getProfileInfo(decodedToken),
      _getSchoolInfo(),
    ]);

    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _getProfileInfo(Map<String, dynamic>? userToken) async {
    try {
      // Token siswa punya klaim 'nis' dan role 'User' (tanpa 'email').
      final bool isStudentToken = userToken != null &&
          (userToken['role'] == 'User' || userToken['nis'] != null);

      if (!isStudentToken && _role == null && userToken != null) {
        final profileRes = await apiService.getRow('profiles', userToken['id']);
        _role = profileRes['role'] ?? 'User';
      }

      if (!isStudentToken && userToken != null && (_role == 'Admin' || _role == 'Guru')) {
        final data = await apiService.getRow('profiles', userToken['id']);
        if (data.isNotEmpty) {
          _userData = {
            ...data,
            'name': data['full_name'] ?? (_role == 'Admin' ? 'Admin' : 'Guru'),
            'email': data['email'] ?? userToken['email'],
            'phone': data['phone'] ?? '-',
            'address': data['address'] ?? '-',
            'username': data['username'] ?? data['email']?.split('@')[0] ?? '-',
            'status': data['is_verified'] == true ? 'Aktif' : 'Menunggu Verifikasi',
            'joined': data['created_at'] != null 
                ? DateFormat('d MMMM yyyy', 'id_ID').format(DateTime.parse(data['created_at']))
                : '-',
            'last_login': '-'
          };
        }
      } else {
        String? nis = widget.studentNis ?? userToken?['nis']?.toString();
        if (nis != null) {
          // Siswa tanpa sesi: direct select students ditolak RLS (staff-only).
          final rows = await apiService.callRpc('get_my_profile', params: {'p_nis': nis});
          final data = (rows is List && rows.isNotEmpty) ? rows.first : (rows is Map ? rows : null);
          if (data != null) {
            _userData = {
              ...data,
              'name': data['name'] ?? widget.studentName ?? 'Siswa',
              'email': '-',
              'phone': '-',
              'address': '-',
              'username': data['nis'] ?? '-',
              'status': 'Aktif',
              'joined': data['created_at'] != null 
                  ? DateFormat('d MMMM yyyy', 'id_ID').format(DateTime.parse(data['created_at']))
                  : '-',
              'last_login': '-'
            };
          }
        }
      }
    } catch (e) {
      debugPrint('Error get profile info: $e');
    }
  }

  Future<void> _getSchoolInfo() async {
    try {
      final List<dynamic> dataList = await apiService.getTable('school_data');
      final data = dataList.isNotEmpty ? dataList.first : null;
      if (mounted && data != null) {
        setState(() {
          _schoolData = data;
        });
      }
    } catch (e) {
      debugPrint('Error get school info: $e');
    }
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    LocaleController.instance.removeListener(_onLocaleChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    bool isMobile = MediaQuery.of(context).size.width < 600;
    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppColors.backgroundColor,
        body: Center(child: CircularProgressIndicator(color: AppColors.brand)),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: isMobile ? 12 : 8),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(4, isMobile ? 4 : 16, 4, isMobile ? 16 : 24),
              child: Row(
                children: [
                  if (widget.isEmbedded)
                    IconButton(
                      icon: Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textDark, size: 20),
                      onPressed: () {
                        if (widget.onNavigate != null) widget.onNavigate!(widget.returnIndex);
                      },
                    ),
                  SizedBox(width: 8),
                  Text(
                    AppStrings.tr('Profil Saya'),
                    style: TextStyle(
                      fontSize: isMobile ? 20 : 26,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textDark,
                    ),
                  ),
                ],
              ),
            ),

            _buildCoverHeader(),
            const SizedBox(height: 20),
            _buildStatsRow(),
            const SizedBox(height: 24),
            _buildActionMenu(),
            const SizedBox(height: 24),
            _buildInfoCard(),
            _buildSchoolInfoCard(),
            const SizedBox(height: 24),
            _buildLogoutButton(),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  // Menu aksi cepat sesuai mockup: Edit Profil, Ganti Password, Notifikasi.
  Widget _buildActionMenu() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        children: [
          _actionTile(
            Icons.edit_outlined,
            'Edit Profil',
            'Perbarui data akun Anda',
            () {
              if (widget.isEmbedded && widget.onNavigate != null) {
                widget.onNavigate!(8); // Pengaturan
              } else {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const PengaturanPage()));
              }
            },
          ),
          Divider(height: 1, color: AppColors.borderColor),
          _actionTile(
            Icons.lock_outline_rounded,
            'Ganti Password',
            'Ubah kata sandi akun',
            () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const GantiPasswordPage()));
            },
          ),
          Divider(height: 1, color: AppColors.borderColor),
          _actionTile(
            Icons.menu_book_rounded,
            'Pusat Panduan',
            'Bantuan penggunaan aplikasi',
            () {
              if (widget.isEmbedded && widget.onNavigate != null) {
                widget.onNavigate!(31);
              } else {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const PanduanPage()));
              }
            },
          ),
          Divider(height: 1, color: AppColors.borderColor),
          // Toggle Mode Gelap — fungsional, tersimpan di SharedPreferences.
          ListenableBuilder(
            listenable: ThemeController.instance,
            builder: (context, _) {
              final dark = ThemeController.instance.isDark ||
                  (ThemeController.instance.mode == ThemeMode.system && AppColors.isDark);
              return _switchTile(
                Icons.dark_mode_outlined,
                'Mode Gelap',
                'Tampilan gelap ala vibe coding',
                dark,
                (v) => ThemeController.instance.setDark(v),
              );
            },
          ),
          Divider(height: 1, color: AppColors.borderColor),
          _actionTile(
            Icons.notifications_none_rounded,
            'Notifikasi',
            'Atur pemberitahuan aplikasi',
            () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(AppStrings.tr('Notifikasi aktif otomatis mengikuti sistem.'))),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _switchTile(IconData icon, String title, String subtitle, bool value, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: primaryTeal.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: primaryTeal),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textDark)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: textMuted, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: AppColors.brand,
          ),
        ],
      ),
    );
  }

  Widget _actionTile(IconData icon, String title, String subtitle, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: primaryTeal.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: primaryTeal),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textDark)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 11.5, color: textMuted, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: textMuted, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  // Tombol Keluar Akun — sesuai mockup (merah, di bawah).
  Widget _buildLogoutButton() {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _confirmLogout,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.logout_rounded, color: Color(0xFFEF4444), size: 20),
                const SizedBox(width: 10),
                Text(
                  AppStrings.tr('Keluar Akun'),
                  style: TextStyle(color: Color(0xFFEF4444), fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.tr('Keluar Akun')),
        content: Text(AppStrings.tr('Apakah Anda yakin ingin keluar dari akun ini?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppStrings.tr('Batal'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.tr('Keluar'), style: TextStyle(color: Color(0xFFEF4444))),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    PushNotificationService.logout();
    RealtimeService.instance.stop();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('student_name');
    await prefs.remove('student_nis');
    await prefs.remove('student_class');
    await prefs.remove('user_role');
    await apiService.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (route) => false,
    );
  }

  Widget _buildCoverHeader() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Color(0xFF0F172A).withValues(alpha: 0.06),
            blurRadius: 30,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Container(
                height: 140,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                  // Solid netral + sedikit aksen brand: tenang, bukan gradasi
                  // tiga-warna yang terlihat "murahan".
                  color: AppColors.isDark ? AppColors.brandSoft : AppColors.brand,
                ),
                child: Stack(
                  children: [
                    ..._buildOrbs(),
                  ],
                ),
              ),
              Positioned(
                bottom: -45,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.cardWhite,
                    shape: BoxShape.circle,
                  ),
                  child: Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [AppColors.brand, AppColors.brandDark],
                      ),
                    ),
                    child: Center(
                      child: Text(
                        _initials,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 55),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Column(
              children: [
                Text(
                  (_userData?['name'] ?? '-').toString(),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textDark,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.paleGreen,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.paleGreen),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_rounded, size: 14, color: AppColors.successGreen),
                      const SizedBox(width: 6),
                      Text(
                        _role ?? 'User',
                        style: TextStyle(
                          color: AppColors.successGreen,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    _chip(Icons.mail_outline_rounded, _userData?['email'] ?? '-'),
                    _chip(Icons.phone_iphone_rounded, _userData?['phone'] ?? '-'),
                  ],
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.borderColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildOrbs() {
    return [
      Positioned(
        right: -40,
        top: -40,
        child: Container(
          width: 130,
          height: 130,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.1),
          ),
        ),
      ),
      Positioned(
        left: -24,
        bottom: -24,
        child: Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.1),
          ),
        ),
      ),
    ];
  }

  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(child: _miniStat(Icons.person_rounded, 'Bergabung', _userData?['joined'] ?? '-', AppColors.brand)),
        SizedBox(width: 12),
        Expanded(child: _miniStat(Icons.access_time_rounded, 'Terakhir Masuk', _userData?['last_login'] ?? '-', AppColors.brand)),
        const SizedBox(width: 12),
        Expanded(child: _miniStat(Icons.shield_outlined, 'Status', _userData?['status'] ?? 'Aktif', const Color(0xFF22C55E))),
      ],
    );
  }

  Widget _miniStat(IconData icon, String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textDark),
              textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  Widget _buildInfoCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppStrings.t('akun'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textDark)),
          const SizedBox(height: 20),
          _infoTile(Icons.person_outline_rounded, 'Nama Lengkap', _userData?['name'] ?? '-'),
          const _DividerLight(),
          _infoTile(Icons.alternate_email_rounded, 'Username', _userData?['username'] ?? '-'),
          const _DividerLight(),
          _infoTile(Icons.email_outlined, 'Email', _userData?['email'] ?? '-'),
          const _DividerLight(),
          _infoTile(Icons.phone_outlined, 'No. Telepon', _userData?['phone'] ?? '-'),
          const _DividerLight(),
          _infoTile(Icons.badge_outlined, 'Peran / Role', _role ?? '-', isBadge: true),
          const _DividerLight(),
          _infoTile(Icons.location_on_outlined, 'Alamat', _userData?['address'] ?? '-', isLast: true),
        ],
      ),
    );
  }

  Widget _buildSchoolInfoCard() {
    if (_schoolData == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppStrings.t('profil_sekolah'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textDark)),
          const SizedBox(height: 20),
          _infoTile(Icons.school_outlined, 'Nama Sekolah', _schoolData!['name'] ?? '-'),
          const _DividerLight(),
          _infoTile(Icons.tag_rounded, 'NPSN', _schoolData!['npsn'] ?? '-'),
          const _DividerLight(),
          _infoTile(Icons.verified_outlined, 'Akreditasi', _schoolData!['accreditation'] ?? '-', isBadge: true),
          const _DividerLight(),
          _infoTile(Icons.person_pin_outlined, 'Kepala Sekolah', _schoolData!['headmaster_name'] ?? '-'),
          const _DividerLight(),
          _infoTile(Icons.location_on_outlined, 'Alamat Sekolah', _schoolData!['address'] ?? '-', isLast: true),
        ],
      ),
    );
  }

  Widget _infoTile(IconData icon, String label, String value, {bool isBadge = false, bool isLast = false}) {
    return Padding(
      padding: EdgeInsets.only(top: 14, bottom: isLast ? 0 : 14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: primaryTeal.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 20, color: primaryTeal),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: AppColors.textMuted)),
                const SizedBox(height: 3),
                isBadge
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: accentGreen, borderRadius: BorderRadius.circular(8)),
                        child: Text(value, style: TextStyle(color: AppColors.successGreen, fontSize: 12, fontWeight: FontWeight.bold)),
                      )
                    : Text(value, style: TextStyle(fontSize: 14, color: AppColors.textDark, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DividerLight extends StatelessWidget {
  const _DividerLight();

  @override
  Widget build(BuildContext context) {
    return Divider(height: 1, color: AppColors.borderColor);
  }
}