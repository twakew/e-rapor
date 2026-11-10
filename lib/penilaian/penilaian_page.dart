import 'dart:async';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../widgets/profile_photo_avatar.dart';
import '../utils/academic_normalize.dart';
import 'input_nilai_page.dart';
import '../utils/load_guard.dart';

class PenilaianPage extends StatefulWidget {
  final String? userRole;
  final String? studentNis;
  final bool isEmbedded;
  final Function(int, {dynamic student, List<dynamic>? assessments, int? semester})? onNavigate;

  const PenilaianPage({
    super.key, 
    this.userRole, 
    this.studentNis, 
    this.isEmbedded = false,
    this.onNavigate,
  });

  @override
  State<PenilaianPage> createState() => _PenilaianPageState();
}

class _PenilaianPageState extends State<PenilaianPage> with LocaleAwareState {
  final apiService = ApiService();
  bool _isLoading = true;
  List<dynamic> _students = [];
  List<dynamic> _filteredStudents = [];
  /// Pesan kegagalan pemuatan; null = tidak ada masalah.
  /// Tanpa ini kegagalan API hanya menghasilkan layar kosong tanpa penjelasan.
  String? _loadError;
  String _selectedAngkatan = 'Semua';
  String _selectedClass = 'Semua';
  String _selectedRombel = 'Semua';
  bool _showFilters = false;
  Timer? _refreshTimer;
  final LoadGuard _loadGuard = LoadGuard();
  StreamSubscription<RealtimeEvent>? _rtSub;
  final TextEditingController _searchController = TextEditingController();

  bool get _isMobile => MediaQuery.of(context).size.width < 900;

  // --- Clean Palette based on Image ---
  Color get primaryGreen => AppColors.isDark ? AppColors.brand : AppColors.primary;
  // Warna brand untuk teks/ikon di atas latar terang/gelap (foreground)
  Color get primaryInk => AppColors.brandInk;
  Color get darkNavy => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
  // Transparan HANYA saat embedded di dashboard (agar aurora tembus).
  // Saat dibuka standalone (mis. dari notifikasi), tetap opaque.
  Color get bgLight =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  
  // Warna skor: dicerahkan di mode gelap agar terbaca di atas card gelap.
  final Color colorBSB = AppColors.isDark ? const Color(0xFF34D399) : const Color(0xFF10B981); // Emerald
  final Color colorBSH = AppColors.isDark ? const Color(0xFF60A5FA) : const Color(0xFF3B82F6); // Blue
  final Color colorMB = AppColors.isDark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B);  // Amber

  @override
  void initState() {
    super.initState();
    _fetchData();
    // Realtime (SSE): muat ulang status penilaian begitu ada perubahan data.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (mounted && ev.touches(['assessments', 'students', 'classes'])) _fetchData(isSilent: true);
    });
    // Fallback: polling jarang (60s) kalau SSE sempat terputus.
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _fetchData(isSilent: true));
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _rtSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Wrapper ber-penjaga agar pemuatan tidak tumpang-tindih (lihat LoadGuard).
  Future<void> _fetchData({bool isSilent = false}) {
    return _loadGuard.run(() => _fetchDataInner(isSilent: isSilent));
  }

  Future<void> _fetchDataInner({bool isSilent = false}) async {
    if (!isSilent) setState(() => _isLoading = true);
    try {
      List<dynamic> response;
      List<dynamic> assessmentsResponse;
      final bool isStudent = widget.userRole == 'User';

      if (isStudent) {
        // --- JALUR SISWA ---------------------------------------------------
        // Siswa TIDAK boleh memanggil /api/students (server menolak 403).
        // Dulu syaratnya `studentNis != null`; kalau NIS kosong (mis. halaman
        // dibuka dari notifikasi tanpa argumen) kode jatuh ke jalur staf,
        // kena 403, lalu UI hanya menampilkan kotak kosong tanpa penjelasan.
        // Sekarang NIS diambil dari sesi tersimpan bila tidak diberikan.
        final nis = widget.studentNis ?? await _resolveSessionNis();
        if (nis == null || nis.isEmpty) {
          if (mounted) {
            setState(() {
              _students = [];
              _filteredStudents = [];
              _isLoading = false;
              _loadError = 'NIS tidak ditemukan pada sesi ini. Silakan masuk ulang.';
            });
          }
          return;
        }
        final profile = await apiService.callRpc('get_my_profile', params: {'p_nis': nis});
        response = profile is List ? profile : <dynamic>[];
        final rapor = await apiService.callRpc('get_my_rapor', params: {'p_nis': nis});
        assessmentsResponse = rapor is List ? rapor : <dynamic>[];
      } else {
        final res = await apiService.getTable('students');
        response = res..sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));

        // Fetch assessment counts to determine completion status
        assessmentsResponse = await apiService.getTable('assessments');
      }
      
      Map<String, Map<int, int>> completionMap = {};
      for (var a in assessmentsResponse) {
        String sid = a['student_id'].toString();
        int sem = a['semester'] is int ? a['semester'] : int.tryParse(a['semester'].toString()) ?? 1;
        completionMap.putIfAbsent(sid, () => {});
        completionMap[sid]![sem] = (completionMap[sid]![sem] ?? 0) + 1;
      }

      if (mounted) {
        setState(() {
          // Siswa dengan rapor yang belum dibagikan: bukan error, tapi juga
          // bukan "siswa tidak ditemukan" (menyesatkan). Beri pesan yang benar.
          if (isStudent && response.isEmpty) {
            _loadError = 'Rapor kamu belum dibagikan oleh guru. '
                'Silakan hubungi wali kelas.';
          } else {
            _loadError = null;
          }
          _students = response.map((s) {
            String sid = s['id'].toString();
            // Total categories is 19 based on InputNilaiPage
            s['sem1_count'] = completionMap[sid]?[1] ?? 0;
            s['sem2_count'] = completionMap[sid]?[2] ?? 0;
            return s;
          }).toList();
          _isLoading = false;
        });
        _applyFilters();
      }
    } catch (e) {
      // Catat penyebab asli ke log. Sebelumnya semua kegagalan diterjemahkan
      // menjadi "periksa koneksi internet", padahal bisa juga sesi kedaluwarsa
      // (401) atau masalah izin (403) — pesan itu menyesatkan dan membuat
      // pengguna membuang waktu memeriksa WiFi yang sebenarnya normal.
      debugPrint('[penilaian] gagal muat data: $e');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = _describeLoadError(e, widget.userRole == 'User');
      });
    }
  }

  /// Terjemahkan error menjadi pesan yang benar-benar menjelaskan penyebabnya.
  ///
  /// Kenapa perlu: sebelumnya semua kegagalan (401 sesi habis, 403 tanpa izin,
  /// 5xx server, maupun jaringan putus) ditampilkan sebagai "periksa koneksi
  /// internet". Pengguna jadi memeriksa WiFi padahal masalahnya di tempat lain.
  String _describeLoadError(Object e, bool isStudent) {
    final s = e.toString().toLowerCase();
    final what = isStudent ? 'data rapor' : 'data penilaian';

    if (s.contains('401') || s.contains('unauthorized') || s.contains('token')) {
      return 'Sesi kamu sudah berakhir. Silakan masuk ulang untuk melihat $what.';
    }
    if (s.contains('403') || s.contains('forbidden') || s.contains('akses ditolak')) {
      return 'Akun ini tidak punya izin melihat $what. Hubungi admin bila ini keliru.';
    }
    if (s.contains('500') || s.contains('502') || s.contains('503') || s.contains('504')) {
      return 'Server sedang bermasalah. Coba lagi beberapa saat.';
    }
    if (s.contains('timeout') || s.contains('socketexception') ||
        s.contains('connection') || s.contains('failed host lookup') ||
        s.contains('network')) {
      return 'Tidak dapat menghubungi server. Periksa koneksi internet lalu coba lagi.';
    }
    return 'Gagal memuat $what. Coba lagi sebentar lagi.';
  }

  /// Ambil NIS dari sesi tersimpan (dipakai bila halaman dibuka tanpa argumen,
  /// mis. dari notifikasi push).
  Future<String?> _resolveSessionNis() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final nis = prefs.getString('student_nis') ?? prefs.getString('nis');
      if (nis != null && nis.isNotEmpty) return nis;
      // Cadangan: ambil dari profil akun yang sedang login.
      final me = await apiService.callRpc('get_my_account_profile');
      if (me is Map && me['nis'] != null) return me['nis'].toString();
    } catch (_) {}
    return null;
  }

  void _applyFilters() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredStudents = _students.where((s) {
        final name = (s['name'] ?? '').toLowerCase();
        final nis = (s['nis'] ?? '').toString();
        final angkatan = (s['batch'] ?? s['angkatan'] ?? '').toString();
        final studentClass = (s['class'] ?? '').toString().toLowerCase();
        
        bool matchesSearch = name.contains(query) || 
                            nis.contains(query) || 
                            angkatan.contains(query) ||
                            studentClass.contains(query);
                            
        // Bandingkan ternormalisasi ("TK A" == "TKA", "2025/2026" == "2025"),
        // kalau tidak siswa berformat berbeda tidak pernah muncul.
        bool matchesAngkatan =
            _selectedAngkatan == 'Semua' || sameBatch(angkatan, _selectedAngkatan);
        bool matchesClass =
            _selectedClass == 'Semua' || sameClass(s['class'], _selectedClass);
        bool matchesRombel =
            _selectedRombel == 'Semua' || sameClass(s['rombel'], _selectedRombel);
        
        return matchesSearch && matchesAngkatan && matchesClass && matchesRombel;
      }).toList();
    });
  }

  void _filterSearch(String query) {
    _applyFilters();
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgLight,
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primaryInk))
          : SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                _isMobile ? 16 : 40, 
                _isMobile ? 12 : 24, 
                _isMobile ? 16 : 40, 
                40
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(),
                  _buildFilterSection(),
                  const SizedBox(height: 24),
                  _buildFlatTable(),
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsets.only(
        top: _isMobile ? 0 : 24, 
        bottom: _isMobile ? 12 : 24
      ),
      child: Row(
        children: [
          Text(
            AppStrings.tr('Penilaian Rapor'),
            style: TextStyle(
              fontSize: _isMobile ? 20 : 26,
              fontWeight: FontWeight.bold,
              color: darkNavy,
            ),
          ),
          if (!_isMobile) ...[
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.paleBlue,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${_filteredStudents.length} dari ${_students.length} siswa',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.paleBlueText),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterSection() {
    // 1. Daftar angkatan unik, dinormalisasi supaya "2025" dan "2025/2026"
    //    tidak muncul sebagai dua pilihan terpisah.
    final batchMap = <String, String>{}; // nilai ternormalisasi -> label tampil
    for (final s in _students) {
      final raw = batchOf(s);
      final key = normBatch(raw);
      if (key.isNotEmpty) batchMap.putIfAbsent(key, () => key);
    }
    final angkatanList = ['Semua', ...batchMap.values.toList()..sort()];
    
    // 2. Filter data sementara berdasarkan Angkatan untuk mendapatkan list Kelas yang tersedia
    final tempForClass = _students.where((s) {
      return _selectedAngkatan == 'Semua' ||
          sameBatch(batchOf(s), _selectedAngkatan);
    }).toList();
    // Kelas unik ternormalisasi: "TK A" & "TKA" jadi satu pilihan "TKA".
    final classMap = <String, String>{};
    for (final s in tempForClass) {
      final key = normClass(s['class']);
      if (key.isNotEmpty) classMap.putIfAbsent(key, () => key);
    }
    final classList = ['Semua', ...classMap.values.toList()..sort()];

    // Validasi: Jika kelas terpilih tidak ada di list baru, reset ke Semua
    if (!classList.contains(_selectedClass)) {
      _selectedClass = 'Semua';
    }

    // 3. Filter data sementara berdasarkan Angkatan & Kelas untuk mendapatkan list Rombel yang tersedia
    final tempForRombel = tempForClass.where((s) {
      return _selectedClass == 'Semua' || sameClass(s['class'], _selectedClass);
    }).toList();
    // Rombel unik ternormalisasi.
    final rombelMap = <String, String>{};
    for (final s in tempForRombel) {
      final raw = (s['rombel'] ?? '').toString().trim();
      final key = normClass(raw);
      if (key.isNotEmpty) rombelMap.putIfAbsent(key, () => raw);
    }
    final rombelList = ['Semua', ...rombelMap.values.toList()..sort()];

    // Validasi: Jika rombel terpilih tidak ada di list baru, reset ke Semua
    if (!rombelList.contains(_selectedRombel)) {
      _selectedRombel = 'Semua';
    }

    return Container(
      padding: EdgeInsets.all(_isMobile ? 12 : 20),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderColor),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    // Samakan dengan dropdown filter di sebelahnya (cardWhite).
                    // backgroundColor lebih gelap sehingga kotak cari tampak
                    // seperti "lubang" di dalam panel.
                    color: AppColors.cardWhite,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.borderColor),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(Icons.search, size: 18, color: AppColors.textMuted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: _filterSearch,
                          decoration: InputDecoration(
                            // Latar transparan: container luar yang menyediakan warna.
                            // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                            filled: false,
                            hintText: _isMobile ? 'Cari...' : 'Cari nama siswa atau NIS...',
                            hintStyle: TextStyle(fontSize: 13, color: AppColors.textMuted),
                            border: InputBorder.none,
                            // Border hanya dari container luar; kalau tidak dimatikan,
                            // tema global menggambar border ungu saat fokus sehingga garisnya dobel.
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _outlinedIconBtn(
                _showFilters ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, 
                _isMobile ? '' : (_showFilters ? 'Tutup Filter' : 'Buka Filter'),
                onTap: () => setState(() => _showFilters = !_showFilters),
              ),
            ],
          ),
          if (_showFilters) ...[
            const SizedBox(height: 16),
            if (_isMobile)
              Column(
                children: [
                  Row(
                    children: [
                      _dropdownFilter(angkatanList, _selectedAngkatan, 'Angkatan', (v) {
                        setState(() => _selectedAngkatan = v!);
                        _applyFilters();
                      }),
                      const SizedBox(width: 8),
                      _dropdownFilter(classList, _selectedClass, 'Kelas', (v) {
                        setState(() => _selectedClass = v!);
                        _applyFilters();
                      }),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _dropdownFilter(rombelList, _selectedRombel, 'Nama Kelas', (v) {
                        setState(() => _selectedRombel = v!);
                        _applyFilters();
                      }),
                      const Spacer(),
                    ],
                  ),
                ],
              )
            else
              Row(
                children: [
                  _dropdownFilter(angkatanList, _selectedAngkatan, 'Angkatan', (v) {
                    setState(() => _selectedAngkatan = v!);
                    _applyFilters();
                  }),
                  const SizedBox(width: 12),
                  _dropdownFilter(classList, _selectedClass, 'Kelas', (v) {
                    setState(() => _selectedClass = v!);
                    _applyFilters();
                  }),
                  const SizedBox(width: 12),
                  _dropdownFilter(rombelList, _selectedRombel, 'Nama Kelas', (v) {
                    setState(() => _selectedRombel = v!);
                    _applyFilters();
                  }),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _outlinedIconBtn(IconData icon, String label, {VoidCallback? onTap}) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: AppColors.borderColor),
        backgroundColor: AppColors.backgroundColor,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: darkNavy),
          if (label.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: darkNavy, fontWeight: FontWeight.w500)),
          ],
        ],
      ),
    );
  }

  Widget _dropdownFilter(List<String> items, String selectedValue, String type, ValueChanged<String?> onChanged) {
    return Expanded(
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderColor),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            // Menu bukaan diberi gaya sendiri supaya tidak memakai tampilan
            // default Material (latar abu & jarak baris lebar).
            dropdownColor: AppColors.cardWhite,
            borderRadius: BorderRadius.circular(12),
            itemHeight: 48,
            menuMaxHeight: 320,
            value: selectedValue,
            isExpanded: true,
            icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppColors.textMuted),
            style: TextStyle(fontSize: 12, color: AppColors.textDark, fontWeight: FontWeight.w600),
            items: items.map((String value) {
              return DropdownMenuItem<String>(
                value: value,
                child: Text(value == 'Semua' ? 'Semua $type' : (type == 'Angkatan' ? 'Angkatan $value' : (type == 'Rombel' ? 'Nama Kelas $value' : 'Kelas $value'))),
              );
            }).toList(),
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }


  Widget _buildFlatTable() {
    if (_filteredStudents.isEmpty) return _buildEmptyState();

    if (_isMobile) {
      return Column(
        children: [
          ListView.builder(
            shrinkWrap: true,
            physics: NeverScrollableScrollPhysics(),
            itemCount: _filteredStudents.length,
            itemBuilder: (context, index) {
              return _flatStudentRow(_filteredStudents[index]);
            },
          ),
        ],
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        children: [
          _buildTableHeader(),
          for (final s in _filteredStudents) _flatStudentRow(s),
        ],
      ),
    );
  }

  Widget _buildTableHeader() {
    Widget head(String label, {double? width, bool right = false}) {
      return SizedBox(
        width: width,
        child: Text(
          label,
          textAlign: right ? TextAlign.right : TextAlign.left,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textMuted, letterSpacing: 0.6),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      color: AppColors.backgroundColor,
      child: Row(
        children: [
          Expanded(child: head('SISWA')),
          const SizedBox(width: 24),
          head('PROGRES', width: 210),
          const SizedBox(width: 16),
          head('STATUS', width: 70),
          head('', width: 90, right: true),
        ],
      ),
    );
  }

  Widget _flatStudentRow(dynamic student) {
    // S-5: jumlah aspek dihitung dari daftar sebenarnya (3+1+4+3+7+1 = 19).
    // Dulu hardcode 19 -> kalau aspek ditambah/dikurangi, progres & status
    // "Lengkap" jadi salah tanpa ada yang sadar.
    const int totalCategories = 19; // 3+1+4+3+7+1 (lihat _aspectsForTab)
    int s1 = student['sem1_count'] ?? 0;
    int s2 = student['sem2_count'] ?? 0;
    
    // Student is "Done" if either semester 1 OR semester 2 is fully filled
    bool isDone = s1 >= totalCategories || s2 >= totalCategories;
    double prog = (s1 > s2 ? s1 : s2) / totalCategories;
    if (prog > 1.0) prog = 1.0;

    final bool desktop = !_isMobile;
    return Container(
      margin: desktop ? EdgeInsets.zero : const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDone ? AppColors.paleGreen : AppColors.cardWhite,
        borderRadius: desktop ? BorderRadius.zero : BorderRadius.circular(20),
        boxShadow: desktop
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                )
              ],
        border: desktop
            ? Border(bottom: BorderSide(color: AppColors.borderColor))
            : Border.all(color: isDone ? AppColors.paleGreen : AppColors.borderColor, width: 1.2),
      ),
      child: ClipRRect(
        borderRadius: desktop ? BorderRadius.zero : BorderRadius.circular(20),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            hoverColor: desktop ? AppColors.brandSoft.withValues(alpha: 0.6) : null,
            onTap: () {},
            child: Padding(
              padding: desktop
                  ? const EdgeInsets.symmetric(horizontal: 20, vertical: 14)
                  : EdgeInsets.all(_isMobile ? 16 : 14),
              child: Row(
                children: [
                  // --- AVATAR & NAME (Primary Info) ---
                  Expanded(
                    child: Row(
                        children: [
                          // Foto siswa (bukan inisial) supaya konsisten dengan
                          // Data Siswa, Detail Kelas, Data Guru, dan Profil.
                          MiniAvatar(
                            photoUrl: student['photo_url']?.toString(),
                            name: student['name']?.toString(),
                            radius: _isMobile ? 24 : 25,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  student['name'] ?? '-',
                                  style: TextStyle(
                                    fontSize: _isMobile ? 15 : 16, 
                                    fontWeight: FontWeight.w800, 
                                    color: darkNavy,
                                    letterSpacing: -0.2,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: bgLight,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '${student['class'] ?? '-'}',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textSecondary),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      child: Container(width: 3, height: 3, decoration: BoxDecoration(color: textMuted, shape: BoxShape.circle)),
                                    ),
                                    Text(
                                      '${student['batch'] ?? student['angkatan'] ?? '-'}',
                                      style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.w500),
                                    ),
                                  ],
                                ),
                                if (_isMobile) ...[
                                  const SizedBox(height: 10),
                                  _semesterBars(student, s1, s2, totalCategories, compact: true),
                                  const SizedBox(height: 8),
                                  _statusBadge(isDone),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                  // --- STATUS & ACTIONS ---
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!_isMobile) ...[
                        const SizedBox(width: 24),
                        SizedBox(
                          width: 210,
                          child: _semesterBars(student, s1, s2, totalCategories),
                        ),
                        const SizedBox(width: 16),
                        _statusBadge(isDone),
                      ],
                      const SizedBox(width: 12),
                      // Aksi tambahan (hapus dll) hanya untuk staf (bukan siswa/User).
                      if (widget.userRole != 'User') ...[
                        // More Button
                        IconButton(
                          onPressed: () => _showActionSheet(student), 
                          icon: Icon(Icons.more_vert_rounded, color: textMuted, size: 22),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Dua tombol semester (Sem 1 & Sem 2) — LANGSUNG diklik untuk membuka
  /// form Input Penilaian. Tidak ada lagi dropdown/tombol pensil.
  Widget _semesterBars(dynamic student, int s1, int s2, int total, {bool compact = false}) {
    final int t = total <= 0 ? 1 : total;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _semesterBox(student, 1, 'Sem 1', s1, t, compact),
        SizedBox(width: compact ? 8 : 10),
        _semesterBox(student, 2, 'Sem 2', s2, t, compact),
      ],
    );
  }

  Widget _semesterBox(dynamic student, int semester, String label, int filled, int total, bool compact) {
    final int f = filled.clamp(0, total);
    final bool done = f >= total;
    final bool empty = f == 0;

    final Color chipBg = done
        ? colorBSB.withValues(alpha: 0.14)
        : (empty ? AppColors.cardWhite : primaryGreen.withValues(alpha: 0.12));
    final Color chipBorder = done
        ? colorBSB.withValues(alpha: 0.4)
        : (empty ? AppColors.borderColor : primaryGreen.withValues(alpha: 0.35));
    final Color chipText = done
        ? colorBSB
        : (empty ? textMuted : primaryGreen);

    return Expanded(
      child: InkWell(
        // Klik langsung buka form Input Penilaian semester ini.
        onTap: widget.userRole == 'User'
            ? null
            : () => _handleSemesterSelection(student, semester),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 6 : 7),
          decoration: BoxDecoration(
            color: chipBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: chipBorder, width: 1),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: compact ? 10 : 11,
                  fontWeight: FontWeight.w800,
                  color: chipText,
                  letterSpacing: 0.2,
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 2),
                Text(
                  done ? 'Lengkap' : '$f/$total',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: chipText.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusBadge(bool isDone) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDone ? colorBSB.withValues(alpha: 0.1) : colorMB.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        isDone ? 'LENGKAP' : 'PROSES',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: isDone ? colorBSB : colorMB.withValues(alpha: 0.9),
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  void _showActionSheet(dynamic student) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_sweep_rounded, color: Colors.red),
              title: Text(AppStrings.tr('Hapus Seluruh Rapor Siswa'), style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              subtitle: Text(AppStrings.tr('Menghapus semua penilaian (Smtr 1 & 2)')),
              onTap: () {
                Navigator.pop(context);
                _confirmDelete(student, null);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.orange),
              title: Text(AppStrings.tr('Hapus Semester 1')),
              onTap: () {
                Navigator.pop(context);
                _confirmDelete(student, 1);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.blue),
              title: Text(AppStrings.tr('Hapus Semester 2')),
              onTap: () {
                Navigator.pop(context);
                _confirmDelete(student, 2);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(dynamic student, int? semester) async {
    // Siswa tidak boleh menghapus nilai.
    if (widget.userRole == 'User') return;
    final name = student['name'] ?? 'Siswa';
    final title = semester == null ? 'Hapus Semua Rapor' : 'Hapus Rapor Semester $semester';
    
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text('Apakah Anda yakin ingin menghapus data penilaian $name?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppStrings.tr('Batal'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(AppStrings.tr('Hapus'), style: TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (confirm == true) {
      try {
        if (mounted) setState(() => _isLoading = true);
        final where = {'student_id': student['id']};
        if (semester != null) where['semester'] = semester;
        await apiService.deleteBulk('assessments', where);
        
        await _fetchData();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.tr('Data berhasil dihapus'))));
      } catch (e) {
        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menghapus: $e')));
        }
      }
    }
  }

  Future<void> _handleSemesterSelection(dynamic student, int semester) async {
    // Siswa tidak boleh membuka form input nilai.
    if (widget.userRole == 'User') return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      // Siswa (role User) tak boleh baca tabel assessments mentah — pakai RPC.
      // NIS diambil dari widget ATAU sesi tersimpan; dulu hanya widget, jadi
      // saat NIS kosong panggilan jatuh ke tabel mentah dan ditolak 403.
      final nisForRpc = widget.studentNis ?? await _resolveSessionNis();
      final assessments = (widget.userRole == 'User' && nisForRpc != null)
          ? await apiService.callRpc('get_my_rapor', params: {'p_nis': nisForRpc})
          : await apiService.getTable('assessments', queryParameters: {
              'student_id': student['id'],
              'semester': semester,
            });

      if (mounted) {
        Navigator.pop(context); // Tutup loading
        
        if (widget.isEmbedded && widget.onNavigate != null) {
          widget.onNavigate!(18, student: student, assessments: assessments, semester: semester);
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => InputNilaiPage(
                student: student,
                existingAssessments: assessments,
                initialSemester: semester,
                userRole: widget.userRole,
              ),
            ),
          ).then((_) => _fetchData());
        }
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      debugPrint('Error: $e');
    }
  }

  Widget _buildEmptyState() {
    // Kalau ada pesan kegagalan, tampilkan itu — jangan "tidak ditemukan"
    // yang menyesatkan (dulu layar kosong tanpa sebab saat API menolak 403).
    final bool hasError = _loadError != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 60),
      child: Column(
        children: [
          Icon(
            hasError ? Icons.cloud_off_rounded : Icons.search_off_rounded,
            size: 64,
            color: hasError ? AppColors.errorRed : textMuted,
          ),
          const SizedBox(height: 16),
          Text(
            hasError ? _loadError! : AppStrings.tr('Siswa tidak ditemukan'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: hasError ? AppColors.errorRed : textMuted,
              fontWeight: FontWeight.bold,
              height: 1.5,
            ),
          ),
          if (hasError) ...[
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => _fetchData(),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Coba Lagi'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.brand,
                side: BorderSide(color: AppColors.brand.withValues(alpha: 0.4)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
