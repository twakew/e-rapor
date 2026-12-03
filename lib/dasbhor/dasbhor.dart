import 'dart:async';
import '../config/app_strings.dart';
import '../config/locale_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
import 'package:laporsekolaherapor/services/realtime_service.dart';
import 'package:laporsekolaherapor/services/update_service.dart';
import 'package:laporsekolaherapor/utils/server_status.dart';
import 'package:laporsekolaherapor/login&register/loginpath.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'package:laporsekolaherapor/widgets/glass_card.dart';
import 'package:laporsekolaherapor/datasiwa/data_siswa.dart';
import 'package:laporsekolaherapor/datasiwa/tambah_siswa.dart';
import 'package:laporsekolaherapor/datasiwa/detail_siswa.dart';
import 'package:laporsekolaherapor/dataguru/tambah_guru.dart';
import 'package:laporsekolaherapor/dataguru/detail_guru.dart';
import '../angkatan/angkatan_page.dart';
import '../dataguru/data_guru.dart';
import '../dokumentasi/dokumentasi_page.dart';
import '../absensi/absensi_page.dart';
import '../absensi/qr_absensi_page.dart';
import '../pengumuman/pengumuman_page.dart';
import '../dokumentasi/panduan_page.dart';
import '../penilaian/penilaian_page.dart';
import '../penilaian/input_nilai_page.dart';
import '../erapor/download_pdf_page.dart';
import '../pengaturan/pengaturan_page.dart';
import '../pengaturan/verifikasi_akun_page.dart';
import '../pengaturan/daftar_akun_page.dart';
import '../pengaturan/ganti_password_page.dart';
import '../datasekolah/data_sekolah.dart';
import '../datasekolah/edit_sekolah.dart';
import '../datakelas/data_kelas_page.dart';
import '../datakelas/detail_kelas_page.dart';
import '../datakelas/naik_kelas_page.dart';
import '../angkatan/detail_angkatan_page.dart';
import '../dokumentasi/tambah_dokumentasi.dart';
import '../dokumentasi/edit_dokumentasi.dart';
import '../dokumentasi/detail_dokumentasi.dart';
import 'profil_page.dart';
import '../utils/notification_helper.dart';

class DasbhorPage extends StatefulWidget {
  final String? initialRole;
  final String? studentName;
  final String? studentNis;
  final String? studentClass;
  const DasbhorPage({super.key, this.initialRole, this.studentName, this.studentNis, this.studentClass});

  @override
  State<DasbhorPage> createState() => _DasbhorPageState();
}

class _DasbhorPageState extends State<DasbhorPage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  
  // --- Color Palette (Warm Monochrome) ---
  Color get primaryDark => AppColors.isDark ? AppColors.brand : AppColors.primary;
  Color get secondaryGray => AppColors.secondary;
  Color get accentWarm => AppColors.accent;
  Color get backgroundColor => AppColors.backgroundColor;
  // Glass agar aurora di belakangnya tembus (getter supaya reaktif saat tema OS berubah).
  Color get sidebarBg => AppColors.glassBg;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
  
  final apiService = ApiService();
  
  int _totalSiswa = 0;
  int _totalGuru = 0;
  int _totalKelas = 0;
  int _totalDokumentasi = 0;
  String _schoolName = 'LAPOR SEKOLAH';
  String _academicYear = DateTime.now().year.toString();
  String get _schoolSub => AppStrings.t('sistem_informasi_erapor');
  late String _userRole;
  int _selectedIndex = 0;
  int _profileReturnIndex = 0;
  int _detailSiswaReturnIndex = 1;
  String _detailSiswaReturnLabel = 'Data Siswa';
  Map<String, dynamic>? _activeStudentData;
  Map<String, dynamic>? _activeTeacherData;
  Map<String, dynamic>? _activeClassData;
  Map<String, dynamic>? _activeBatchData;
  Map<String, dynamic>? _activeDocumentationData;
  Map<String, dynamic>? _activeSchoolData;
  List<dynamic>? _activeAssessments;
  int? _activeSemester;
  bool _isSidebarCollapsed = false;
  List<Map<String, dynamic>> _announcements = [];
  bool _loadingAnnouncements = true;
  int _announcementBaru = 0;
  
  DateTime? _lastQuitTime;
  String _userDisplayName = '';
  late Timer _timer;
  DateTime _currentTime = DateTime.now();
  Timer? _refreshTimer;
  StreamSubscription<RealtimeEvent>? _rtSub;

  // --- Kegagalan muat data: SENGAJA TANPA BANNER --------------------------
  // Dashboard memuat 4 sumber data sekaligus (statistik, info sekolah,
  // pengumuman, profil) lewat initState + SSE + polling 60 detik +
  // tarik-refresh. Saat internet putus sebentar, keempatnya gagal bersamaan
  // dan dulu memunculkan 4 banner merah bertumpuk ("Gagal memuat statistik
  // siswa", "Gagal memuat data guru", dst) sehingga layar penuh peringatan
  // padahal masalahnya cuma satu: koneksi sesaat.
  //
  // Sekarang kegagalan muat data DIAM saja. Data yang gagal cukup dibiarkan
  // pada nilai terakhir yang berhasil (atau 0 saat pertama buka), dan SSE /
  // polling 60 detik akan mencoba lagi otomatis. Pengguna tidak perlu diberi
  // tahu soal gangguan jaringan sepele — cukup lihat angkanya ter-update
  // sendiri begitu koneksi pulih.
  //
  // Yang TETAP memunculkan pesan hanya aksi yang dipicu pengguna (simpan,
  // hapus, kirim) — itu di luar cakupan fungsi-fungsi ini.
  void _reportLoadFailure(String source, Object error) {
    // Jejak untuk debugging lewat `adb logcat`; tidak pernah tampil ke layar.
    debugPrint('[dashboard] gagal muat $source: $error');
  }

  // --- Status koneksi ke server -------------------------------------------
  // Dashboard SELALU ditampilkan walau jaringan bermasalah — pengguna yang
  // sudah login tidak boleh terlempar ke halaman login hanya karena internet
  // putus atau server mati. Bedanya:
  //   - offline : internet perangkat mati  -> konten tampil "memuat" terus
  //   - down    : internet ada, server mati -> tulisan "Server Down"
  ServerStatus _serverStatus = ServerStatus.online;

  /// Dipanggil sekali saat server menjawab 401 (token kedaluwarsa).
  ///
  /// Menampilkan dialog yang jelas lalu mengarahkan ke halaman login. Tanpa
  /// ini pengguna hanya melihat daftar kosong dan mengira server bermasalah.
  bool _sessionDialogShown = false;
  void _handleSessionExpired() {
    if (!mounted || _sessionDialogShown) return;
    _sessionDialogShown = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.tr('Sesi Berakhir')),
        content: Text(AppStrings.tr(
            'Sesi kamu sudah berakhir. Silakan masuk ulang untuk melanjutkan.')),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await apiService.logout();
              if (!mounted) return;
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginPage()),
                (route) => false,
              );
            },
            child: Text(AppStrings.tr('Masuk Ulang')),
          ),
        ],
      ),
    );
  }

  /// Tandai bahwa server bisa dihubungi lagi (dipanggil saat muat sukses).
  void _markServerOk() {
    if (!mounted || _serverStatus == ServerStatus.online) return;
    setState(() => _serverStatus = ServerStatus.online);
  }

  /// Tandai kegagalan, lalu tentukan apakah itu "internet mati" atau
  /// "server mati". Pemeriksaan konektivitas dijalankan di latar belakang
  /// supaya UI tidak membeku.
  void _markServerError(Object error) {
    if (!mounted) return;
    final s = error.toString().toLowerCase();
    final looksNetwork = s.contains('socketexception') ||
        s.contains('connection') ||
        s.contains('timeout') ||
        s.contains('network') ||
        s.contains('failed host lookup') ||
        s.contains('xmlhttprequest') ||
        s.contains('500') ||
        s.contains('502') ||
        s.contains('503') ||
        s.contains('504');
    if (!looksNetwork) return; // 401/403 = soal izin, bukan koneksi

    // Cek konektivitas lalu perbarui status (tanpa menunggu di UI).
    ConnectivityProbe.evaluate(requestFailed: true, error: error).then((st) {
      if (!mounted) return;
      if (_serverStatus != st) setState(() => _serverStatus = st);
    });
  }

  @override
  void initState() {
    super.initState();
    // Ganti bahasa (Pengaturan) -> rebuild seluruh dashboard.
    LocaleController.instance.addListener(_onLocaleChanged);
    initializeDateFormatting('id_ID', null);
    // Role selalu ditentukan dari hasil login/splash (role DB), bukan dari email.
    _userRole = widget.initialRole ?? 'User';
    _fetchStats();
    _fetchSchoolInfo(); 
    _fetchAnnouncements();
    _setupProfileListener();

    // Cek pembaruan sekali saat dashboard terbuka. Aman kalau server tidak
    // menjawab: UpdateService menelan galat jaringan dan hanya diam.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) UpdateService.check(context);
    });

    // Sesi kedaluwarsa (token 24 jam): beri tahu pengguna dan arahkan masuk
    // ulang. Tanpa ini aplikasi hanya menampilkan data kosong tanpa penjelasan
    // — pengguna mengira server atau internetnya yang bermasalah.
    apiService.onSessionExpired = _handleSessionExpired;
    
    // Realtime (SSE): begitu ada data berubah di server, langsung muat ulang
    // tanpa menunggu timer / tarik-refresh.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (!mounted) return;
      if (ev.touches(['students', 'teachers', 'classes', 'attendance', 'assessments', 'batches', 'documentation'])) {
        _fetchStats();
      }
      if (ev.touches(['school_data'])) _fetchSchoolInfo();
      if (ev.touches(['announcements'])) _fetchAnnouncements();
    });

    // Fallback polling. Normalnya 60 detik, tetapi saat server tidak dapat
    // dihubungi / internet mati dipercepat ke 8 detik supaya aplikasi pulih
    // sendiri begitu koneksi kembali — tanpa perlu pengguna menutup aplikasi.
    _refreshTimer = Timer.periodic(const Duration(seconds: 8), (timer) {
      if (!mounted) return;
      final needsRetry = _serverStatus != ServerStatus.online;
      // Selalu muat statistik ringan; sisanya hanya saat perlu.
      if (needsRetry) {
        _fetchStats();
        _fetchSchoolInfo();
        _fetchAnnouncements();
      } else if (timer.tick % 8 == 0) {
        // Jalan penuh tiap ~64 detik ketika semuanya sehat (hemat kuota).
        _fetchStats();
        _fetchSchoolInfo();
        _fetchAnnouncements();
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _currentTime = DateTime.now();
        });
      }
    });
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    LocaleController.instance.removeListener(_onLocaleChanged);
    _timer.cancel();
    _refreshTimer?.cancel();
    _rtSub?.cancel();
    super.dispose();
  }

  Future<void> _fetchSchoolInfo() async {
    try {
      final List<dynamic> dataList = await apiService.getTable('school_data');
      _markServerOk();
      final data = dataList.isNotEmpty ? dataList.first : null;
      if (mounted && data != null) {
        setState(() {
          _schoolName = data['name'] ?? 'LAPOR SEKOLAH';
          String curr = data['curriculum']?.toString() ?? '';
          if (curr.isNotEmpty) {
            final match = RegExp(r'\d{4}').firstMatch(curr);
            if (match != null) {
              _academicYear = match.group(0)!;
            }
          }
        });
      }
    } catch (e) {
      _reportLoadFailure('info sekolah', e);
      _markServerError(e);
    }
  }

  Future<void> _setupProfileListener() async {
    // Initial value
    setState(() {
      _userDisplayName = widget.studentName ?? (_userRole == 'Admin' ? 'Admin' : 'User');
    });

    final prefs = await SharedPreferences.getInstance();
    String token = prefs.getString('jwt_token') ?? '';
    
    if (token.isNotEmpty && (_userRole == 'Admin' || _userRole == 'Guru')) {
      final decodedToken = JwtDecoder.decode(token);
      final userId = decodedToken['id'];
      
      try {
        final profileData = await apiService.getRow('profiles', userId);
        if (mounted && profileData.isNotEmpty) {
          setState(() {
            _userDisplayName = profileData['full_name'] ?? (_userRole == 'Admin' ? 'Admin' : 'Guru');
          });
        }
      } catch (e) {
        _reportLoadFailure('profil', e);
      }
    } else if (widget.studentNis != null) {
      try {
        // Siswa: pakai RPC profil sendiri (tabel students staff-only).
        final res = await apiService.callRpc('get_my_profile', params: {'p_nis': widget.studentNis});
        final list = (res as List?) ?? [];
        if (mounted && list.isNotEmpty) {
          setState(() {
            _userDisplayName = list.first['name'] ?? 'Siswa';
          });
        }
      } catch (e) {
        debugPrint('Student error: $e');
              _reportLoadFailure('data siswa', e);
      }
    }
  }

  Future<void> _fetchAnnouncements() async {
    try {
      final rows = await apiService.getTable('announcements');
      final list = List<Map<String, dynamic>>.from(rows);
      list.sort((a, b) {
        final pa = (a['is_pinned'] == true) ? 1 : 0;
        final pb = (b['is_pinned'] == true) ? 1 : 0;
        if (pa != pb) return pb - pa;
        final da = DateTime.tryParse(a['created_at']?.toString() ?? '') ?? DateTime(2000);
        final db = DateTime.tryParse(b['created_at']?.toString() ?? '') ?? DateTime(2000);
        return db.compareTo(da);
      });
      final now = DateTime.now();
      final baru = list.where((e) {
        final dt = DateTime.tryParse(e['created_at']?.toString() ?? '');
        if (dt == null) return false;
        return now.difference(dt.toLocal()).inDays < 3;
      }).length;
      if (mounted) {
        setState(() {
          _announcements = list;
          _announcementBaru = baru;
          _loadingAnnouncements = false;
        });
      }
    } catch (e) {
      debugPrint('Announcements error: $e');
      if (mounted) setState(() => _loadingAnnouncements = false);
    }
  }

  Future<void> _fetchStats() async {
    // Stat siswa/kelas: agregat RPC (staff) — tak ada dump baris siswa ke User.
    try {
      final List<dynamic> stats = await apiService.callRpc('get_student_stats_summary');
      _markServerOk();
      int totalAktif = 0;
      Set<String> uniqueClasses = {};

      for (var item in stats) {
        int total = int.tryParse(item['total_count']?.toString() ?? '0') ?? 0;
        int lulus = int.tryParse(item['lulus_count']?.toString() ?? '0') ?? 0;
        totalAktif += (total - lulus);

        String className = item['class_name']?.toString() ?? '';
        if (className.isNotEmpty) uniqueClasses.add(className);
      }

      if (mounted) {
        setState(() {
          _totalSiswa = totalAktif;
          _totalKelas = uniqueClasses.length;
        });
      }
    } catch (e) {
      _reportLoadFailure('statistik siswa', e);
      _markServerError(e);
    }

    // 2. Fetch Teachers from Public RPC (kolom non-sensitif saja)
    try {
      final response = await apiService.callRpc('get_public_teachers');
      if (mounted && response != null) {
        setState(() => _totalGuru = (response as List).length);
      }
    } catch (e) {
      _reportLoadFailure('data guru', e);
      _markServerError(e);
    }

    // 3. Fetch Documentation (RLS: baca publik)
    try {
      final dok = await apiService.getTable('documentation');
      if (mounted) setState(() => _totalDokumentasi = dok.length);
    } catch (e) {
      _reportLoadFailure('dokumentasi', e);
      _markServerError(e);
    }
  }


  /// Banner tipis "Server Down" — hanya untuk kasus internet ADA tetapi
  /// server tidak menjawab. Kalau internet yang mati, dashboard menampilkan
  /// indikator memuat (lihat _buildCurrentPage), bukan banner ini.
  Widget _buildServerDownBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: AppColors.errorRed.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.errorRed.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 17, color: AppColors.errorRed),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppStrings.tr('Server Down'),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.errorRed,
              ),
            ),
          ),
          Text(
            AppStrings.tr('Mencoba lagi...'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.errorRed.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isDesktop = screenWidth > 1100;

    bool isGalleryMode = _selectedIndex == 21;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        
        final nextIndex = _getBackIndex();
        
        if (nextIndex >= 0) {
          setState(() => _selectedIndex = nextIndex);
        } else {
          // Logic "double tap to exit" for Dashboard (index 0)
          final now = DateTime.now();
          if (_lastQuitTime == null || now.difference(_lastQuitTime!) > Duration(seconds: 2)) {
            _lastQuitTime = now;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    Icon(Icons.info_outline, color: AppColors.cardWhite, size: 18),
                    const SizedBox(width: 12),
                    Text(
                      'Tekan sekali lagi untuk keluar',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                backgroundColor: AppColors.brand,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                duration: const Duration(seconds: 2),
                margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
              ),
            );
          } else {
            SystemNavigator.pop();
          }
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: isGalleryMode ? Colors.black : backgroundColor,
        drawer: (isDesktop || isGalleryMode) ? null : null, // Disable drawer for mobile
        bottomNavigationBar: (!isDesktop && !isGalleryMode) ? _buildBottomNav() : null,
        body: AuroraBackground(
          compact: !isDesktop,
          child: Row(
            children: [
              if (isDesktop && !isGalleryMode) _buildSidebar(_userDisplayName),
              Expanded(
                child: Column(
                  children: [
                    if (!isGalleryMode)
                      _buildTopBar(_userDisplayName, isDesktop),
                    // Banner status koneksi. Hanya muncul saat bermasalah;
                    // dashboard TETAP bisa dipakai (tidak dilempar ke login).
                    if (!isGalleryMode && _serverStatus == ServerStatus.down)
                      _buildServerDownBanner(),
                    Expanded(
                      child: _buildCurrentPage(screenWidth, isDesktop, _userDisplayName),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _getBackIndex() {
    switch (_selectedIndex) {
      case 0: return -1; // Exit
      case 10: return 1; // Tambah Siswa -> Data Siswa
      case 15: return _detailSiswaReturnIndex; // Detail Siswa -> Back to caller
      case 11: return 28; // Tambah Guru -> Data Guru
      case 16: return 28; // Detail Guru -> Data Guru
      case 17: return 12; // Detail Kelas -> Data Kelas
      case 27: return 6; // Detail Angkatan -> Data Angkatan
      case 18: return 3; // Input Nilai -> Penilaian
      case 25: return 3; // Riwayat Penilaian -> Penilaian
      case 19: 
      case 20: 
      case 21: return 4; // Dokumentasi subs -> Dokumentasi
      case 26: return 7; // Edit Sekolah -> Profil Sekolah
      case 22: 
      case 23: 
      case 24: return 8; // Pengaturan subs -> Pengaturan
      case 9: return _profileReturnIndex; // Profil -> Back to caller
      default: return 0; // Everything else back to Home
    }
  }

  Widget _buildTopBar(String name, bool isDesktop) {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;
    return Container(
      margin: EdgeInsets.fromLTRB(isMobile ? 12 : 24, isMobile ? 12 : 16, isMobile ? 12 : 24, 0),
      height: isMobile ? 60 : 70,
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 24),
      decoration: BoxDecoration(
        color: AppColors.glassBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Row(
        children: [
          if (isDesktop)
            IconButton(
              icon: Icon(Icons.menu_rounded, color: textSecondary),
              onPressed: () {
                setState(() => _isSidebarCollapsed = !_isSidebarCollapsed);
              },
            )
          else
            // Logo & School Branding for Mobile TopBar
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.accentAdaptive,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.borderColor),
                  ),
                  child: Image.asset('assets/logo_sekolah.png', fit: BoxFit.contain),
                ),
                const SizedBox(width: 10),
                Text(
                  _schoolName.toUpperCase(),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    color: textDark,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          const Spacer(),
          _topBarNotificationIcon(),
          const SizedBox(width: 16),
          Container(
            height: 24,
            width: 1,
            color: AppColors.textMuted,
          ),
          const SizedBox(width: 16),
          _buildUserSection(name),
        ],
      ),
    );
  }

  Widget _topBarNotificationIcon() {
    bool isMobile = MediaQuery.of(context).size.width < 600;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _handleRestrictedAccess('Pengumuman', 30),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(Icons.notifications_none_rounded, color: textSecondary, size: isMobile ? 22 : 24),
            if (_announcementBaru > 0)
              Positioned(
                top: -3,
                right: -3,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                  decoration: BoxDecoration(
                    gradient: AppColors.brandGradient,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.glassBg, width: 1.2),
                  ),
                  child: Text(
                    '$_announcementBaru',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w900, height: 1.0),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserSection(String name) {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;
    return InkWell(
      onTap: () => setState(() {
        _profileReturnIndex = 0; // Return to Dashboard
        _selectedIndex = 9;
      }),
      borderRadius: BorderRadius.circular(12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.accentAdaptive,
            child: Icon(Icons.person_rounded, size: 20, color: textSecondary),
          ),
          if (!isMobile) ...[
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down, size: 16, color: textSecondary),
          ],
        ],
      ),
    );
  }


  Widget _buildSidebar(String name) {
    bool isDesktop = MediaQuery.of(context).size.width > 1100;
    bool effectivelyCollapsed = isDesktop ? _isSidebarCollapsed : false; 
    double width = effectivelyCollapsed ? 80 : 280;
    
    return AnimatedContainer(
      duration: Duration(milliseconds: 300),
      curve: Curves.fastOutSlowIn,
      width: width,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: sidebarBg,
        border: Border(right: BorderSide(color: AppColors.borderColor)),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: effectivelyCollapsed ? 8 : 20, vertical: 20),
            child: Row(
              mainAxisAlignment: effectivelyCollapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.brandSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.brandSofter),
                  ),
                  child: Image.asset('assets/logo_sekolah.png', fit: BoxFit.contain),
                ),
                if (!effectivelyCollapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _schoolName.toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            color: textDark,
                            letterSpacing: 0.8,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          _schoolSub,
                          style: TextStyle(
                            fontSize: 11,
                            color: textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),
                  _sidebarItem(Icons.home_outlined, AppStrings.t('beranda'), 0, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('AKADEMIK', effectivelyCollapsed),
                  _sidebarItem(Icons.fact_check_outlined, AppStrings.t('absensi'), 5, isCollapsedOverride: effectivelyCollapsed),
                  if (_userRole != 'User') _sidebarItem(Icons.edit_note_outlined, AppStrings.t('penilaian'), 3, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.picture_as_pdf_outlined, AppStrings.t('e_rapor_pdf'), 13, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('DATA', effectivelyCollapsed),
                  if (_userRole != 'User') _sidebarItem(Icons.group_outlined, AppStrings.t('data_siswa'), 1, isOtherActive: (_selectedIndex == 15 && _detailSiswaReturnIndex == 1) || _selectedIndex == 10, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.person_outline, AppStrings.t('data_guru'), 28, isOtherActive: _selectedIndex == 16 || _selectedIndex == 11, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.business_outlined, AppStrings.t('data_kelas'), 12, isOtherActive: _selectedIndex == 17 || (_selectedIndex == 15 && _detailSiswaReturnIndex == 17), isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.school_outlined, AppStrings.t('data_angkatan'), 6, isCollapsedOverride: effectivelyCollapsed),
                  if (_userRole != 'User') _sidebarItem(Icons.trending_up_rounded, AppStrings.t('naik_kelas'), 32, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('KONTEN', effectivelyCollapsed),
                  _sidebarItem(Icons.image_outlined, AppStrings.t('dokumentasi'), 4, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.account_balance_outlined, AppStrings.t('profil_sekolah'), 7, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('SISTEM', effectivelyCollapsed),
                  _sidebarItem(Icons.settings_outlined, AppStrings.t('pengaturan'), 8, isCollapsedOverride: effectivelyCollapsed),
                ],
              ),
            ),
          ),
          if (!effectivelyCollapsed)
            Opacity(
              opacity: 0.9,
              child: Image.asset(
                'assets/tk-it.png',
                height: 64,
                fit: BoxFit.contain,
                alignment: Alignment.bottomCenter,
              ),
            ),
          _buildSidebarFooter(isCollapsedOverride: effectivelyCollapsed),
        ],
      ),
    );
  }

  // Label grup sidebar (AKADEMIK/DATA/KONTEN/SISTEM). Disembunyikan saat
  // sidebar collapse agar tidak berdesakan.
  Widget _sidebarGroupLabel(String text, bool collapsed) {
    if (collapsed) return const SizedBox(height: 10);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: textMuted,
        ),
      ),
    );
  }

  /// Navigasi menu yang menghormati pembatasan peran (role).
  ///
  /// BUG LAMA: fungsi ini tidak memeriksa peran sama sekali — namanya
  /// "RestrictedAccess" tetapi isinya hanya `_selectedIndex = index`.
  /// Akibatnya akun SISWA bisa membuka halaman staf (Data Siswa, Penilaian,
  /// Naik Kelas, Tambah/Edit Guru) lewat bottom nav. Halaman itu memanggil
  /// /api/students yang menolak siswa dengan 403, sehingga UI hanya menampilkan
  /// kotak kosong tanpa penjelasan (mis. "Penilaian Rapor" blank).
  ///
  /// Sekarang: index staf diblokir untuk peran 'User' dan pengguna diberi tahu.
  static const Set<int> _staffOnlyIndexes = {
    1,  // Data Siswa
    3,  // Penilaian Rapor
    10, // Tambah Siswa
    11, // Tambah/Edit Guru
    32, // Naik Kelas
  };

  void _handleRestrictedAccess(String label, int index) {
    // Siswa tidak boleh masuk halaman khusus staf.
    if (_userRole == 'User' && _staffOnlyIndexes.contains(index)) {
      NotificationHelper.show(
        context,
        'Halaman "$label" hanya untuk Guru dan Admin',
        isError: true,
      );
      return;
    }
    setState(() {
      if (index == 9) _profileReturnIndex = _selectedIndex;
      _selectedIndex = index;
    });
  }

  Widget _sidebarItem(IconData icon, String label, int index, {bool hasDropdown = false, bool isExpanded = false, VoidCallback? onExpand, List<Widget>? subItems, bool isOtherActive = false, bool? isCollapsedOverride}) {
    bool active = _selectedIndex == index || isOtherActive;
    bool isParentActive = active || (subItems != null && isExpanded);
    bool collapsed = isCollapsedOverride ?? _isSidebarCollapsed;

    return Column(
      children: [
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          child: Material(
            color: isParentActive ? AppColors.brandSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: () {
                if (hasDropdown && onExpand != null) {
                  onExpand();
                } else {
                  _handleRestrictedAccess(label, index);
                  if (MediaQuery.of(context).size.width < 1100) {
                    Navigator.pop(context);
                  }
                }
              },
              hoverColor: AppColors.brandSofter.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 12, vertical: 12),
                child: Row(
                  mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                  children: [
                    Icon(
                      icon,
                      color: isParentActive ? AppColors.brandText : textSecondary,
                      size: 20
                    ),
                    if (!collapsed) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isParentActive ? AppColors.brandText : textSecondary,
                            fontWeight: isParentActive ? FontWeight.w700 : FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (hasDropdown)
                        Icon(
                          isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                          color: isParentActive ? AppColors.brandText : textSecondary,
                          size: 16
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (hasDropdown && isExpanded && subItems != null && !collapsed)
          ...subItems,
      ],
    );
  }

  Widget _buildSidebarFooter({bool? isCollapsedOverride}) {
    bool collapsed = isCollapsedOverride ?? _isSidebarCollapsed;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: collapsed ? 8 : 16, vertical: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.borderColor)),
      ),
      child: Row(
        mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!collapsed)
            Expanded(
              child: Text(
                '© $_academicYear $_schoolName',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: textSecondary,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          if (MediaQuery.of(context).size.width > 1100) 
            InkWell(
              onTap: () => setState(() => _isSidebarCollapsed = !_isSidebarCollapsed),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.accentAdaptive,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.borderColor),
                ),
                child: Icon(
                  collapsed ? Icons.chevron_right : Icons.chevron_left,
                  size: 16,
                  color: textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCurrentPage(double screenWidth, bool isDesktop, String displayName) {
    switch (_selectedIndex) {
      case 1:
        return DataSiswaPage(
          studentNis: widget.studentNis,
          studentClass: widget.studentClass,
          userRole: _userRole,
          isEmbedded: true,
          userName: displayName,
          onNavigate: (index, {student}) {
            setState(() {
              _selectedIndex = index;
              _activeStudentData = student;
              if (index == 15) {
                _detailSiswaReturnIndex = 1;
                _detailSiswaReturnLabel = 'Data Siswa';
              }
            });
          },
        );
      case 2:
        return _buildMenuPage();
      case 28:
        return DataGuruPage(
          userRole: _userRole,
          isEmbedded: true,
          onNavigate: (index, {teacher}) {
            // Siswa ('User') hanya boleh MELIHAT daftar & detail guru —
            // blokir halaman Tambah/Edit Guru (11). Detail (16) tetap boleh.
            if (_userRole == 'User' && index == 11) return;
            setState(() {
              _selectedIndex = index;
              _activeTeacherData = teacher;
            });
          },
        );
      case 3:
        return PenilaianPage(
          userRole: _userRole, 
          studentNis: widget.studentNis,
          isEmbedded: true,
          onNavigate: (index, {student, assessments, semester}) {
            setState(() {
              _selectedIndex = index;
              _activeStudentData = student;
              _activeAssessments = assessments;
              _activeSemester = semester;
            });
          },
        );
      case 4:
        return DokumentasiPage(
          userRole: _userRole,
          onNavigate: (index, {documentation}) {
            // Siswa ('User') hanya boleh melihat & mengunduh — cegah masuk ke
            // halaman Tambah (19) / Edit (20) walau dipanggil dari mana pun.
            if (_userRole == 'User' && (index == 19 || index == 20)) return;
            setState(() {
              _selectedIndex = index;
              _activeDocumentationData = documentation;
            });
          },
        );
      case 19:
        return TambahDokumentasiPage(
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 20:
        return EditDokumentasiPage(
          dokumentasi: _activeDocumentationData,
          onNavigate: (index) {
            debugPrint('Navigating from Edit to index: $index');
            setState(() => _selectedIndex = index);
          },
        );
      case 21:
        return DetailDokumentasiPage(
          dokumentasi: _activeDocumentationData,
          onBack: () => setState(() => _selectedIndex = 4),
        );
      case 5:
        return AbsensiPage(userRole: _userRole, studentNis: widget.studentNis, studentClass: widget.studentClass, isEmbedded: true);
      case 29:
        // QR Absensi = alat staf untuk mencatat kehadiran. Siswa diblokir
        // (akses tabel students/attendance akan 403) — arahkan ke absensi
        // pribadi (read-only) miliknya.
        if (_userRole == 'User') {
          return AbsensiPage(userRole: _userRole, studentNis: widget.studentNis, studentClass: widget.studentClass, isEmbedded: true);
        }
        return const QrAbsensiPage(isEmbedded: true);
      case 31:
        return PanduanPage(
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 30:
        return PengumumanPage(
          userRole: _userRole,
          isEmbedded: true,
          onNavigate: (index) => setState(() {
            _selectedIndex = index;
            if (index == 0) _fetchAnnouncements();
          }),
        );
      case 6:
        return AngkatanPage(
          studentNis: widget.studentNis,
          userRole: _userRole,
          onNavigate: (index, {student, batchData}) {
            setState(() {
              _selectedIndex = index;
              if (student != null) _activeStudentData = student;
              if (batchData != null) _activeBatchData = batchData;
            });
          },
        );
      case 27:
        return DetailAngkatanPage(
          data: _activeBatchData ?? {},
          userRole: _userRole,
          studentNis: widget.studentNis,
          onNavigate: (index, {student}) {
            setState(() {
              _selectedIndex = index;
              if (student != null) {
                _activeStudentData = student;
                _detailSiswaReturnIndex = 27; 
                _detailSiswaReturnLabel = 'Detail Angkatan';
              }
            });
          },
        );
      case 7:
        return DataSekolahPage(
          isEmbedded: true,
          userRole: _userRole,
          onNavigate: (index, {schoolData}) {
            setState(() {
              _selectedIndex = index;
              _activeSchoolData = schoolData;
            });
          },
        );
      case 26:
        return EditSekolahPage(
          schoolData: _activeSchoolData ?? {},
          isEmbedded: true,
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 8:
        return PengaturanPage(
          isEmbedded: true,
          onNavigate: (index) => setState(() {
            if (index == 9) _profileReturnIndex = 8;
            _selectedIndex = index;
          }),
        );
      case 22:
        return VerifikasiAkunPage(
          isEmbedded: true,
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 23:
        return DaftarAkunPage(
          isEmbedded: true,
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 24:
        return GantiPasswordPage(
          isEmbedded: true,
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      // "Riwayat Penilaian" setelah menyimpan nilai (dipanggil
      // input_nilai_page). Dulu index 25 tidak punya case sehingga jatuh ke
      // default dan pengguna dilempar ke Home, bukan daftar penilaian.
      case 25:
        return PenilaianPage(
          userRole: _userRole,
          studentNis: widget.studentNis,
          isEmbedded: true,
          onNavigate: (index, {student, assessments, semester}) {
            setState(() {
              _selectedIndex = index;
              if (student != null) _activeStudentData = student;
              if (assessments != null) _activeAssessments = assessments;
              if (semester != null) _activeSemester = semester;
            });
          },
        );
      case 9:
        return ProfilPage(
          isEmbedded: true,
          userRole: _userRole,
          studentNis: widget.studentNis,
          studentName: widget.studentName,
          studentClass: widget.studentClass,
          returnIndex: _profileReturnIndex,
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 18:
        return InputNilaiPage(
          student: _activeStudentData,
          existingAssessments: _activeAssessments,
          initialSemester: _activeSemester,
          userRole: _userRole,
          isEmbedded: true,
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 12:
        return DataKelasPage(
          studentNis: widget.studentNis,
          studentClass: widget.studentClass,
          userRole: _userRole,
          isEmbedded: true,
          onNavigate: (index, {classData}) {
            setState(() {
              _selectedIndex = index;
              _activeClassData = classData;
              _detailSiswaReturnIndex = 12; 
              _detailSiswaReturnLabel = 'Data Kelas';
            });
          },
        );
      case 32:
        return NaikKelasPage(
          userRole: _userRole,
          isEmbedded: true,
          onNavigate: (index) => setState(() => _selectedIndex = index),
        );
      case 17:
        return DetailKelasPage(
          classData: _activeClassData ?? {},
          userRole: _userRole,
          studentNis: widget.studentNis,
          isEmbedded: true,
          onNavigate: (index, {student}) {
            setState(() {
              _selectedIndex = index;
              if (student != null) {
                _activeStudentData = student;
                _detailSiswaReturnIndex = 17; 
                _detailSiswaReturnLabel = 'Detail Kelas';
              }
            });
          },
        );
      case 10:
        return TambahSiswaPage(
          isEmbedded: true,
          student: _activeStudentData,
          onBack: () {
            setState(() {
              _selectedIndex = 1;
              _activeStudentData = null;
            });
          },
        );
      case 13:
        return DownloadPdfPage(
          studentNis: widget.studentNis,
          userRole: _userRole,
        );
      case 15:
        return DetailSiswaPage(
          student: _activeStudentData,
          userRole: _userRole,
          studentNis: widget.studentNis,
          isEmbedded: true,
          returnIndex: _detailSiswaReturnIndex,
          returnLabel: _detailSiswaReturnLabel,
          onNavigate: (index, {student}) {
            setState(() {
              _selectedIndex = index;
              _activeStudentData = student;
            });
          },
        );
      case 11:
        return TambahGuruPage(
          isEmbedded: true,
          teacher: _activeTeacherData,
          onBack: () {
            setState(() {
              _selectedIndex = 28;
              _activeTeacherData = null;
            });
          },
        );
      case 16:
        return DetailGuruPage(
          teacher: _activeTeacherData,
          userRole: _userRole,
          isEmbedded: true,
          onNavigate: (index, {teacher}) {
            setState(() {
              _selectedIndex = index;
              _activeTeacherData = teacher;
            });
          },
        );
      default:
        // Internet mati: tampilkan indikator memuat di tempat konten, BUKAN
        // melempar pengguna ke halaman login. Data lama tetap dipertahankan
        // di memori; begitu koneksi pulih, SSE/polling mengisi ulang sendiri.
        if (_serverStatus == ServerStatus.offline) {
          return _buildOfflineLoading();
        }
        return _buildHomeContent(screenWidth, isDesktop, displayName);
    }
  }

  /// State "memuat" saat perangkat tidak punya internet.
  /// Dashboard tetap tampil (top bar, bottom nav, menu) supaya pengguna tidak
  /// merasa ter-logout; hanya area konten yang menampilkan spinner.
  Widget _buildOfflineLoading() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: AppColors.brand,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              AppStrings.tr('Connect to Internet'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              AppStrings.tr('Perangkat ini tidak terhubung ke internet'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuPage() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;
    
    final List<Map<String, dynamic>> menuItems = [
      {'icon': Icons.fact_check_rounded, 'label': AppStrings.t('absensi'), 'index': 5, 'color': AppColors.paleBlue},
      if (_userRole != 'User') {'icon': Icons.people_rounded, 'label': AppStrings.t('data_siswa'), 'index': 1, 'color': AppColors.paleGreen},
      // Data Guru tersedia untuk siswa (read-only: hanya lihat daftar guru).
      {'icon': Icons.person_rounded, 'label': AppStrings.t('data_guru'), 'index': 28, 'color': AppColors.paleYellow},
      // Data Kelas & Data Angkatan tetap tersedia untuk siswa (read-only:
      // hanya kelas & angkatan miliknya sendiri).
      {'icon': Icons.business_rounded, 'label': AppStrings.t('data_kelas'), 'index': 12, 'color': AppColors.paleRed},
      if (_userRole != 'User') {'icon': Icons.edit_note_rounded, 'label': AppStrings.t('penilaian'), 'index': 3, 'color': AppColors.paleBlue},
      {'icon': Icons.picture_as_pdf_rounded, 'label': AppStrings.t('e_rapor_pdf'), 'index': 13, 'color': AppColors.paleGreen},
      {'icon': Icons.school_rounded, 'label': AppStrings.t('data_angkatan'), 'index': 6, 'color': AppColors.paleYellow},
      if (_userRole != 'User') {'icon': Icons.trending_up_rounded, 'label': AppStrings.t('naik_kelas'), 'index': 32, 'color': AppColors.paleGreen},
      {'icon': Icons.collections_rounded, 'label': AppStrings.t('dokumentasi'), 'index': 4, 'color': AppColors.paleRed},
      {'icon': Icons.account_balance_rounded, 'label': AppStrings.t('profil_sekolah'), 'index': 7, 'color': AppColors.accent},
      {'icon': Icons.campaign_rounded, 'label': AppStrings.t('pengumuman'), 'index': 30, 'color': AppColors.paleBlue},
      {'icon': Icons.menu_book_rounded, 'label': AppStrings.t('pusat_panduan'), 'index': 31, 'color': AppColors.paleYellow},
      {'icon': Icons.settings_rounded, 'label': AppStrings.t('pengaturan'), 'index': 8, 'color': AppColors.accent},
    ];

    return Container(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Menu Aplikasi",
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: textDark,
                    letterSpacing: -0.5,
                  ),
                ),
                Text(
                  "Akses cepat ke semua modul sistem",
                  style: TextStyle(fontSize: 14, color: textSecondary),
                ),
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              physics: const BouncingScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: isMobile ? 3 : 4,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                childAspectRatio: 0.85,
              ),
              itemCount: menuItems.length,
              itemBuilder: (context, index) {
                final item = menuItems[index];
                return _buildMenuCard(
                  item['icon'],
                  item['label'],
                  item['index'],
                  item['color'],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuCard(IconData icon, String label, int index, Color accentBg) {
    return InkWell(
      onTap: () => setState(() => _selectedIndex = index),
      borderRadius: BorderRadius.circular(AppColors.bentoRadius),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(AppColors.bentoRadius),
          border: Border.all(color: AppColors.borderColor),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                // Ikon netral (bento) — warna disimpan untuk status saja.
                color: AppColors.iconTileBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppColors.iconTileFg, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: textDark,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeContent(double screenWidth, bool isDesktop, String name) {
    bool isMobile = screenWidth < 600;
    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroSection(name, isDesktop),
          const SizedBox(height: 24),
          _buildChartSection(isMobile),
          const SizedBox(height: 24),
          // Menu Cepat (E-Rapor & Absensi) hanya untuk staf — akun siswa
          // sudah punya akses lewat bottom nav / menu aplikasi.
          if (_userRole != 'User') ...[
            _buildMenuCepat(isMobile),
            const SizedBox(height: 24),
          ],
          _buildPengumumanSection(isMobile),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  // Section Pengumuman di beranda — 3 terbaru + tombol "Lihat Semua".
  Widget _buildPengumumanSection(bool isMobile) {
    final items = _announcements.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              AppStrings.tr('Pengumuman'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textDark, letterSpacing: -0.3),
            ),
            if (_announcementBaru > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('$_announcementBaru ${AppStrings.t('baru')}',
                    style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
              ),
            ],
            const Spacer(),
            TextButton(
              onPressed: () => _handleRestrictedAccess('Pengumuman', 30),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), visualDensity: VisualDensity.compact),
              child: Text(AppStrings.t('lihat_semua'),
                  style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w800, fontSize: 12.5)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loadingAnnouncements)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: AppColors.brand, strokeWidth: 2))),
          )
        else if (items.isEmpty)
          GlassCard(
            padding: const EdgeInsets.all(20),
            borderRadius: AppColors.bentoRadius,
            child: Row(
              children: [
                Icon(Icons.campaign_outlined, color: textMuted, size: 22),
                const SizedBox(width: 12),
                Expanded(child: Text(AppStrings.t('belum_ada_pengumuman_titik'), style: TextStyle(color: textSecondary, fontSize: 13))),
              ],
            ),
          )
        else
          ...items.map(_buildAnnouncementTile),
      ],
    );
  }

  Widget _buildAnnouncementTile(Map<String, dynamic> item) {
    final cat = item['category']?.toString() ?? 'Info';
    final Color catColor = cat == 'Penting'
        ? const Color(0xFFEF4444)
        : (cat == 'Akademik'
            ? AppColors.sky
            : (cat == 'Kegiatan' ? const Color(0xFFF472B6) : (cat == 'Info' ? const Color(0xFFFBBF24) : AppColors.brand)));
    final IconData catIcon = cat == 'Penting'
        ? Icons.priority_high_rounded
        : (cat == 'Akademik'
            ? Icons.school_rounded
            : (cat == 'Kegiatan' ? Icons.celebration_rounded : (cat == 'Info' ? Icons.info_outline_rounded : Icons.campaign_rounded)));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: () => _handleRestrictedAccess('Pengumuman', 30),
        borderRadius: BorderRadius.circular(AppColors.bentoRadius),
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          borderRadius: AppColors.bentoRadius,
          margin: const EdgeInsets.only(bottom: AppColors.bentoGap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(color: catColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)),
                child: Icon(catIcon, color: catColor, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item['title']?.toString() ?? '-',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: textDark, letterSpacing: -0.2)),
                    const SizedBox(height: 4),
                    Text(
                      item['body']?.toString() ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, height: 1.4, color: textSecondary),
                    ),
                  ],
                ),
              ),
              if (item['is_pinned'] == true)
                Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.push_pin_rounded, size: 15, color: AppColors.brand)),
            ],
          ),
        ),
      ),
    );
  }

  // "Menu Cepat" — sesuai mockup: dua kartu aksi utama (E-Rapor & Absensi).
  Widget _buildMenuCepat(bool isMobile) {
    final items = <Map<String, dynamic>>[
      {
        'icon': Icons.description_rounded,
        'label': 'E-Rapor',
        'sub': AppStrings.t('input_cetak_nilai'),
        'index': _userRole == 'User' ? 13 : 3,
        'color': AppColors.sky,
      },
      {
        'icon': Icons.qr_code_scanner_rounded,
        'label': 'Absensi',
        'sub': AppStrings.t('scan_qr_code'),
        'index': 29,
        'color': AppColors.brand,
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 14),
          child: Text(
            'Menu Cepat',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: textDark,
              letterSpacing: -0.3,
            ),
          ),
        ),
        Row(
          children: [
            for (int i = 0; i < items.length; i++) ...[
              Expanded(child: _buildQuickTile(items[i], isMobile)),
              if (i != items.length - 1) const SizedBox(width: 14),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildQuickTile(Map<String, dynamic> item, bool isMobile) {
    final Color accent = item['color'] as Color;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: () => _handleRestrictedAccess(item['label'] as String, item['index'] as int),
        borderRadius: BorderRadius.circular(AppColors.bentoRadius),
        child: GlassCard(
          padding: EdgeInsets.all(isMobile ? 16 : 20),
          borderRadius: AppColors.bentoRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: AppColors.isDark ? 0.16 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(item['icon'] as IconData, color: accent, size: 20),
              ),
              const SizedBox(height: 14),
              Text(
                item['label'] as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textDark,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item['sub'] as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChartSection(bool isMobile) {
    double maxVal = [
      _totalSiswa.toDouble(), 
      _totalGuru.toDouble(), 
      _totalKelas.toDouble(), 
      _totalDokumentasi.toDouble()
    ].reduce((a, b) => a > b ? a : b);
    
    if (maxVal < 10) maxVal = 10;

    return GlassCard(
      padding: EdgeInsets.all(isMobile ? 24 : 32),
      borderRadius: AppColors.bentoRadius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.t('ringkasan_data'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: textDark,
                      letterSpacing: -0.3,
                    )
                  ),
                  const SizedBox(height: 4),
                  Text(
                    AppStrings.t('perbandingan_statistik'),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.bar_chart_rounded, color: AppColors.brand, size: 16),
              ),
            ],
          ),
          const SizedBox(height: 32),
          SizedBox(
            height: 220,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: maxVal + (maxVal * 0.25), 
                barTouchData: BarTouchData(
                  enabled: true,
                  touchTooltipData: BarTouchTooltipData(
                    // Latar tooltip HARUS gelap solid di KEDUA mode: sebelumnya
                    // memakai AppColors.textDark (=putih terang di mode gelap)
                    // sehingga angka putih di atas putih -> tak terlihat.
                    getTooltipColor: (_) => const Color(0xFF0B1220),
                    tooltipRoundedRadius: 12,
                    tooltipPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    tooltipMargin: 10,
                    tooltipBorder: BorderSide(color: AppColors.brand.withValues(alpha: 0.55), width: 1.2),
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      const labels = ['Siswa', 'Guru', 'Kelas', 'Dok'];
                      final idx = group.x.toInt();
                      final label = (idx >= 0 && idx < labels.length) ? labels[idx] : '';
                      return BarTooltipItem(
                        '',
                        const TextStyle(),
                        children: [
                          TextSpan(
                            text: '$label\n',
                            style: TextStyle(
                              color: AppColors.sky,
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                              letterSpacing: 0.3,
                            ),
                          ),
                          TextSpan(
                            text: rod.toY.round().toString(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 20,
                              height: 1.1,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  show: true,
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 32,
                      getTitlesWidget: (value, meta) {
                        final style = TextStyle(
                          color: textSecondary,
                          fontWeight: FontWeight.w600,
                          fontSize: 11.5,
                          letterSpacing: 0.2,
                        );
                        String label = '';
                        switch (value.toInt()) {
                          case 0: label = 'Siswa'; break;
                          case 1: label = 'Guru'; break;
                          case 2: label = 'Kelas'; break;
                          case 3: label = 'Dok'; break;
                        }
                        return SideTitleWidget(meta: meta, space: 12, child: Text(label, style: style));
                      },
                    ),
                  ),
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                gridData: FlGridData(show: false),
                borderData: FlBorderData(show: false),
                // Satu aksen (brand) untuk semua bar — warna = penekanan, bukan hiasan.
                barGroups: [
                  _makeBarGroup(0, _totalSiswa.toDouble(), AppColors.brand, maxVal),
                  _makeBarGroup(1, _totalGuru.toDouble(), AppColors.brand, maxVal),
                  _makeBarGroup(2, _totalKelas.toDouble(), AppColors.brand, maxVal),
                  _makeBarGroup(3, _totalDokumentasi.toDouble(), AppColors.brand, maxVal),
                ],
              ),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOut,
            ),
          ),
        ],
      ),
    );
  }

  BarChartGroupData _makeBarGroup(int x, double y, Color color, double maxVal) {
    return BarChartGroupData(
      x: x,
      barRods: [
        BarChartRodData(
          toY: y,
          // Satu hue saja (brand) — gradasi dua-warna biru→ungu terlalu "neon".
          color: AppColors.brand,
          width: 24,
          borderRadius: BorderRadius.circular(6),
          backDrawRodData: BackgroundBarChartRodData(
            show: true,
            toY: maxVal + (maxVal * 0.2),
            color: AppColors.iconTileBg,
          ),
        ),
      ],
    );
  }


  Widget _buildHeroSection(String name, bool isDesktop) {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;

    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.glassBg,
        borderRadius: BorderRadius.circular(AppColors.bentoRadius),
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: AppColors.cardShadow,
      ),
      child: Stack(
        children: [
          // Glow kuat ala "vibe coding" di sudut kanan atas.
          Positioned(
            top: -70,
            right: -50,
            child: IgnorePointer(
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.sky.withValues(alpha: AppColors.isDark ? 0.45 : 0.20),
                      AppColors.sky.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 16 : 24, 
              vertical: isMobile ? 16 : 28
            ),
            child: Row(
              children: [
                Expanded(
                  flex: isDesktop ? 3 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.brandSoft,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.brandSofter),
                        ),
                        child: Text(
                          '${AppStrings.tr('Assalamu\'alaikum')}, $name',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.brandText,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      SizedBox(height: 10),
                      Text(
                        isMobile ? AppStrings.t('aplikasi_erapor_digital') : 'E-Rapor $_schoolName',
                        style: TextStyle(
                          fontSize: isDesktop ? 20 : 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.heroText,
                          height: 1.2,
                          letterSpacing: -0.3,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        AppStrings.t('kelola_akademik_efisien'),
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.heroText.withValues(alpha: 0.7),
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.1,
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Wrap (bukan Row): di layar sempit kartu Tanggal turun ke
                      // baris berikutnya, tidak memaksa lebar melebihi layar.
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          _heroInfoCard(
                            Icons.access_time_filled_rounded,
                            DateFormat('HH:mm', LocaleController.instance.isIndonesian ? 'id_ID' : 'en_US').format(_currentTime),
                            AppStrings.tr('Waktu'),
                            AppColors.paleBlue
                          ),
                          _heroInfoCard(
                            Icons.calendar_month_rounded,
                            isMobile ? DateFormat('d MMM yy', LocaleController.instance.isIndonesian ? 'id_ID' : 'en_US').format(_currentTime) : DateFormat('EEEE, d MMMM yyyy', LocaleController.instance.isIndonesian ? 'id_ID' : 'en_US').format(_currentTime),
                            AppStrings.tr('Tanggal'),
                            AppColors.paleGreen
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!isMobile && _userRole != 'User')
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        onPressed: () => _handleRestrictedAccess('Tambah Siswa', 10),
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                        label: Text(AppStrings.tr('Tambah Siswa')),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.brand,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      height: 80,
      decoration: BoxDecoration(
        color: AppColors.glassBgStrong,
        border: Border(top: BorderSide(color: AppColors.glassBorder)),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _bottomNavItem(Icons.home_rounded, AppStrings.t('beranda'), 0),
              // "Siswa" = Data Siswa (khusus staf). Dulu selalu tampil walau
              // peran User, sehingga siswa bisa membuka halaman yang menolak
              // mereka (403) dan hanya melihat layar kosong.
              if (_userRole != 'User')
                _bottomNavItem(Icons.people_rounded, AppStrings.t('siswa'), 1),
              const SizedBox(width: 60), // Space for the standout Menu button
              if (_userRole == 'User') _bottomNavItem(Icons.fact_check_rounded, AppStrings.t('absensi'), 5),
              // Untuk siswa, "Rapor" membuka daftar rapor miliknya (bukan form
              // penilaian staf). Index 3 (PenilaianPage) khusus Guru/Admin.
              if (_userRole != 'User') _bottomNavItem(Icons.edit_note_rounded, AppStrings.t('rapor'), 3),
              if (_userRole == 'User') _bottomNavItem(Icons.picture_as_pdf_rounded, AppStrings.t('rapor'), 13),
              _bottomNavItem(Icons.person_rounded, AppStrings.t('profil'), 9),
            ],
          ),
          Positioned(
            top: -20,
            child: _buildStandoutNavItem(Icons.grid_view_rounded, AppStrings.t('menu_cepat'), 2),
          ),
        ],
      ),
    );
  }

  Widget _buildStandoutNavItem(IconData icon, String label, int index) {
    bool active = _selectedIndex == index;
    return GestureDetector(
      onTap: () => _handleRestrictedAccess(label, index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              // Tombol tengah: gradient aksen, TANPA glow neon tebal.
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.brand.withValues(alpha: AppColors.isDark ? 0.16 : 0.22),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(
              icon,
              color: Colors.white,
              size: 24,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: active ? AppColors.brandText : textSecondary,
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomNavItem(IconData icon, String label, int index) {
    bool active = _selectedIndex == index;
    return InkWell(
      onTap: () => _handleRestrictedAccess(label, index),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: active ? AppColors.brandText : textSecondary, size: 22),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: active ? AppColors.brandText : textSecondary,
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroInfoCard(IconData icon, String value, String label, Color bgColor) {
    bool isMobile = MediaQuery.of(context).size.width < 600;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 12, vertical: isMobile ? 8 : 10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              // Ikon netral (bento) — konsisten dengan kartu statistik.
              color: AppColors.iconTileBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.iconTileFg, size: isMobile ? 14 : 16),
          ),
          SizedBox(width: isMobile ? 8 : 10),
          // Flexible + ellipsis: teks panjang (mis. "Jumat, 23 Oktober 2026")
          // tidak boleh memaksa kartu melebar sampai meluber keluar layar.
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: isMobile ? 11.5 : 13,
                    color: textDark,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isMobile ? 10 : 10.5,
                    color: textSecondary,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Teks berjalan (running text) dihapus — diganti baris kartu statistik.