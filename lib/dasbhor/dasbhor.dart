import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laporsekolaherapor/services/api_service.dart';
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
import '../angkatan/detail_angkatan_page.dart';
import '../dokumentasi/tambah_dokumentasi.dart';
import '../dokumentasi/edit_dokumentasi.dart';
import '../dokumentasi/detail_dokumentasi.dart';
import 'profil_page.dart';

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
  final String _schoolSub = 'Sistem Informasi & E-Rapor';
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

  @override
  void initState() {
    super.initState();
    initializeDateFormatting('id_ID', null);
    // Role selalu ditentukan dari hasil login/splash (role DB), bukan dari email.
    _userRole = widget.initialRole ?? 'User';
    _fetchStats();
    _fetchSchoolInfo(); 
    _fetchAnnouncements();
    _setupProfileListener();
    
    // Poll data every 30 seconds instead of realtime streams
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (mounted) {
        _fetchStats();
        _fetchSchoolInfo();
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

  @override
  void dispose() {
    _timer.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchSchoolInfo() async {
    try {
      final List<dynamic> dataList = await apiService.getTable('school_data');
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
      debugPrint('Error fetching school info: $e');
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
        debugPrint('Profile error: $e');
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
      debugPrint('Student stats RPC error: $e');
    }

    // 2. Fetch Teachers from Public RPC (kolom non-sensitif saja)
    try {
      final response = await apiService.callRpc('get_public_teachers');
      if (mounted && response != null) {
        setState(() => _totalGuru = (response as List).length);
      }
    } catch (e) {
      debugPrint('Teacher RPC error: $e');
    }

    // 3. Fetch Documentation (RLS: baca publik)
    try {
      final dok = await apiService.getTable('documentation');
      if (mounted) setState(() => _totalDokumentasi = dok.length);
    } catch (e) {
      debugPrint('Documentation fetch error: $e');
    }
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
                  _sidebarItem(Icons.home_outlined, 'Dashboard', 0, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('AKADEMIK', effectivelyCollapsed),
                  _sidebarItem(Icons.fact_check_outlined, 'Absensi', 5, isCollapsedOverride: effectivelyCollapsed),
                  if (_userRole != 'User') _sidebarItem(Icons.edit_note_outlined, 'Penilaian', 3, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.picture_as_pdf_outlined, 'E-Rapor PDF', 13, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('DATA', effectivelyCollapsed),
                  _sidebarItem(Icons.group_outlined, 'Data Siswa', 1, isOtherActive: (_selectedIndex == 15 && _detailSiswaReturnIndex == 1) || _selectedIndex == 10, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.person_outline, 'Data Guru', 28, isOtherActive: _selectedIndex == 16 || _selectedIndex == 11, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.business_outlined, 'Data Kelas', 12, isOtherActive: _selectedIndex == 17 || (_selectedIndex == 15 && _detailSiswaReturnIndex == 17), isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.school_outlined, 'Data Angkatan', 6, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('KONTEN', effectivelyCollapsed),
                  _sidebarItem(Icons.image_outlined, 'Dokumentasi', 4, isCollapsedOverride: effectivelyCollapsed),
                  _sidebarItem(Icons.account_balance_outlined, 'Profil Sekolah', 7, isCollapsedOverride: effectivelyCollapsed),

                  _sidebarGroupLabel('SISTEM', effectivelyCollapsed),
                  _sidebarItem(Icons.settings_outlined, 'Pengaturan', 8, isCollapsedOverride: effectivelyCollapsed),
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

  void _handleRestrictedAccess(String label, int index) {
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
          onNavigate: (index, {documentation}) {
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
        return const QrAbsensiPage(isEmbedded: true);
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
        return _buildHomeContent(screenWidth, isDesktop, displayName);
    }
  }

  Widget _buildMenuPage() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;
    
    final List<Map<String, dynamic>> menuItems = [
      {'icon': Icons.fact_check_rounded, 'label': 'Absensi', 'index': 5, 'color': AppColors.paleBlue},
      {'icon': Icons.people_rounded, 'label': 'Data Siswa', 'index': 1, 'color': AppColors.paleGreen},
      {'icon': Icons.person_rounded, 'label': 'Data Guru', 'index': 28, 'color': AppColors.paleYellow},
      {'icon': Icons.business_rounded, 'label': 'Data Kelas', 'index': 12, 'color': AppColors.paleRed},
      if (_userRole != 'User') {'icon': Icons.edit_note_rounded, 'label': 'Penilaian', 'index': 3, 'color': AppColors.paleBlue},
      {'icon': Icons.picture_as_pdf_rounded, 'label': 'E-Rapor PDF', 'index': 13, 'color': AppColors.paleGreen},
      {'icon': Icons.school_rounded, 'label': 'Data Angkatan', 'index': 6, 'color': AppColors.paleYellow},
      {'icon': Icons.collections_rounded, 'label': 'Dokumentasi', 'index': 4, 'color': AppColors.paleRed},
      {'icon': Icons.account_balance_rounded, 'label': 'Profil Sekolah', 'index': 7, 'color': AppColors.accent},
      {'icon': Icons.campaign_rounded, 'label': 'Pengumuman', 'index': 30, 'color': AppColors.paleBlue},
      {'icon': Icons.settings_rounded, 'label': 'Pengaturan', 'index': 8, 'color': AppColors.accent},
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
          _buildStatisticsSection(isDesktop),
          const SizedBox(height: 24),
          _buildChartSection(isMobile),
          const SizedBox(height: 24),
          _buildMenuCepat(isMobile),
          const SizedBox(height: 24),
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
              'Pengumuman',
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
                child: Text('$_announcementBaru BARU',
                    style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
              ),
            ],
            const Spacer(),
            TextButton(
              onPressed: () => _handleRestrictedAccess('Pengumuman', 30),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), visualDensity: VisualDensity.compact),
              child: Text('Lihat Semua',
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
                Expanded(child: Text('Belum ada pengumuman.', style: TextStyle(color: textSecondary, fontSize: 13))),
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
        'sub': 'Input & cetak nilai',
        'index': _userRole == 'User' ? 13 : 3,
        'color': AppColors.sky,
      },
      {
        'icon': Icons.qr_code_scanner_rounded,
        'label': 'Absensi',
        'sub': 'Scan QR Code',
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
                  gradient: LinearGradient(
                    colors: [accent, accent.withValues(alpha: 0.7)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(item['icon'] as IconData, color: Colors.white, size: 20),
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

  Widget _buildStatisticsSection(bool isDesktop) {
    bool isMobile = MediaQuery.of(context).size.width < 600;

    final anchor = _bentoAnchorCard(isMobile);
    final smallCards = <Widget>[
      _buildStatCard(Icons.badge_outlined, 'Total Guru', _totalGuru,
          onTap: () => _handleRestrictedAccess('Data Guru', 28)),
      _buildStatCard(Icons.meeting_room_outlined, 'Total Kelas', _totalKelas,
          onTap: () => _handleRestrictedAccess('Data Kelas', 12)),
      _buildStatCard(Icons.collections_outlined, 'Dokumentasi', _totalDokumentasi,
          onTap: () => _handleRestrictedAccess('Dokumentasi', 4)),
    ];

    // Mobile: satu kolom, anchor paling atas (sesuai aturan bento responsive).
    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          anchor,
          const SizedBox(height: AppColors.bentoGap),
          for (int i = 0; i < smallCards.length; i++) ...[
            smallCards[i],
            if (i != smallCards.length - 1) const SizedBox(height: AppColors.bentoGap),
          ],
        ],
      );
    }

    // Desktop/tablet: anchor (2x area) di kiri, tiga kartu kecil bertumpuk kanan.
    // IntrinsicHeight WAJIB di sini: Row berada di dalam SingleChildScrollView
    // (tinggi tak terbatas), jadi CrossAxisAlignment.stretch butuh tinggi
    // terbatas dulu — kalau tidak, layout gagal dan area konten jadi kosong.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 3, child: anchor),
          const SizedBox(width: AppColors.bentoGap),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: smallCards,
            ),
          ),
        ],
      ),
    );
  }

  // Kartu anchor bento: angka utama + sparkline mini berisi data nyata.
  Widget _bentoAnchorCard(bool isMobile) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: () => _handleRestrictedAccess('Data Siswa', 1),
        borderRadius: BorderRadius.circular(AppColors.bentoRadius),
        child: GlassCard(
          padding: EdgeInsets.all(isMobile ? 20 : 24),
          borderRadius: AppColors.bentoRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.brandSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.groups_2_outlined, color: AppColors.brand, size: 22),
                  ),
                  Icon(Icons.arrow_outward_rounded, color: textMuted, size: 18),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                '$_totalSiswa',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isMobile ? 40 : 48,
                  fontWeight: FontWeight.w700,
                  color: textDark,
                  letterSpacing: -1.5,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Total Siswa Aktif',
                style: TextStyle(
                  fontSize: 13,
                  color: textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              _bentoSparkline(),
            ],
          ),
        ),
      ),
    );
  }

  // Sparkline mini: bar sebanding untuk 4 metrik (data nyata, bukan hiasan).
  Widget _bentoSparkline() {
    final items = <MapEntry<String, int>>[
      MapEntry('Siswa', _totalSiswa),
      MapEntry('Guru', _totalGuru),
      MapEntry('Kelas', _totalKelas),
      MapEntry('Dok', _totalDokumentasi),
    ];
    final maxVal = items.map((e) => e.value).fold<int>(1, (a, b) => b > a ? b : a);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final e in items)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 6 + (34 * (e.value / maxVal)),
                    decoration: BoxDecoration(
                      // Hanya bar "Siswa" yang beraksen brand; sisanya netral.
                      color: e.key == 'Siswa' ? AppColors.brand : AppColors.iconTileBg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    e.key,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // Kartu KPI kecil: ikon NETRAL (warna hanya untuk status), angka + label.
  Widget _buildStatCard(IconData icon, String label, int value, {required VoidCallback onTap}) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppColors.bentoRadius),
        child: GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          borderRadius: AppColors.bentoRadius,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.iconTileBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.iconTileFg, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$value',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isSmallScreen ? 20 : 22,
                        fontWeight: FontWeight.w700,
                        color: textDark,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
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

  bool get isSmallScreen => MediaQuery.of(context).size.width < 600;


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
                    "Ringkasan Data",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: textDark,
                      letterSpacing: -0.3,
                    )
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Perbandingan statistik sekolah",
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
                    getTooltipColor: (_) => AppColors.textDark,
                    tooltipRoundedRadius: 8,
                    tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      return BarTooltipItem(
                        rod.toY.round().toString(),
                        const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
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
          gradient: const LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [AppColors.brand, AppColors.sky],
          ),
          width: 24,
          borderRadius: BorderRadius.circular(8),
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
          // Dekorasi "vibe coding": dot-grid halus di sisi kanan kartu.
          // Menggantikan ilustrasi gedung (assets/tk-it.png) yang tadinya
          // tampak seperti gumpalan pudar/kotor dan menutupi teks judul.
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _HeroDotsPainter(
                  color: AppColors.sky,
                  isDark: AppColors.isDark,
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
                          'Assalamu\'alaikum, $name',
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
                        isMobile ? 'E-Rapor Digital' : 'E-Rapor $_schoolName',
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
                        'Kelola data akademik dengan efisien',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.heroText.withValues(alpha: 0.7),
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.1,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.start,
                        children: [
                          _heroInfoCard(
                            Icons.access_time_filled_rounded,
                            DateFormat('HH:mm', 'id_ID').format(_currentTime),
                            'Waktu',
                            AppColors.paleBlue
                          ),
                          SizedBox(width: 12),
                          _heroInfoCard(
                            Icons.calendar_month_rounded,
                            isMobile ? DateFormat('d MMM yy', 'id_ID').format(_currentTime) : DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(_currentTime),
                            'Tanggal',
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
                        label: const Text('Tambah Siswa'),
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
              _bottomNavItem(Icons.home_rounded, 'Beranda', 0),
              _bottomNavItem(Icons.people_rounded, 'Siswa', 1),
              const SizedBox(width: 60), // Space for the standout Menu button
              if (_userRole == 'User') _bottomNavItem(Icons.fact_check_rounded, 'Absen', 5),
              if (_userRole != 'User') _bottomNavItem(Icons.edit_note_rounded, 'Rapot', 3),
              _bottomNavItem(Icons.person_rounded, 'Profil', 9),
            ],
          ),
          Positioned(
            top: -20,
            child: _buildStandoutNavItem(Icons.grid_view_rounded, 'Menu', 2),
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
              // Sesuai mockup: tombol tengah SELALU gradient + glow,
              // bukan hanya saat aktif — ini anchor visual utama bottom nav.
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.sky.withValues(alpha: 0.45),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: AppColors.brand.withValues(alpha: 0.35),
                  blurRadius: 30,
                  offset: const Offset(0, 12),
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
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: isMobile ? 11.5 : 13,
                  color: textDark,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: isMobile ? 10 : 10.5,
                  color: textSecondary,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Teks berjalan (running text) dihapus — diganti baris kartu statistik.

/// Painter dekoratif "vibe coding": grid titik halus di sisi kanan kartu hero.
/// Menggantikan ilustrasi gedung yang tampak seperti watermark pudar/kotor.
/// Titik dibuat makin samar ke arah kiri & bawah supaya menyatu dengan latar
/// glass dan tidak mengganggu keterbacaan judul.
class _HeroDotsPainter extends CustomPainter {
  _HeroDotsPainter({required this.color, required this.isDark});

  final Color color;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    const double gap = 15;
    const double radius = 1.35;
    final double maxAlpha = isDark ? 0.38 : 0.22;
    // Hanya sisi kanan kartu (teks judul ada di kiri) agar tetap bersih.
    final double startX = size.width * 0.55;
    final double spanX = (size.width - startX).clamp(1.0, double.infinity);

    final Paint paint = Paint();
    for (double y = gap; y < size.height; y += gap) {
      for (double x = startX; x < size.width; x += gap) {
        // Fade horizontal: makin ke kanan makin terang.
        final double fx = ((x - startX) / spanX).clamp(0.0, 1.0);
        // Fade vertikal: lebih terang di atas (dekat glow sudut kanan atas).
        final double fy = (1 - (y / size.height)).clamp(0.0, 1.0);
        final double a = maxAlpha * (0.18 + 0.82 * fx) * (0.30 + 0.70 * fy);
        paint.color = color.withValues(alpha: a);
        canvas.drawCircle(Offset(x, y), radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeroDotsPainter old) =>
      old.color != color || old.isDark != isDark;
}
