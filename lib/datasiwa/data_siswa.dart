import 'package:flutter/material.dart';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import '../services/api_service.dart';
import '../utils/academic_normalize.dart';
import '../utils/load_guard.dart';
import '../services/realtime_service.dart';
import 'dart:async';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'tambah_siswa.dart';
import 'detail_siswa.dart';
import '../utils/excel_helper.dart';
import '../utils/notification_helper.dart';
import '../widgets/profile_photo_avatar.dart';

class DataSiswaPage extends StatefulWidget {
  final String? studentNis;
  final String? studentClass;
  final bool isEmbedded;
  final String? userName;
  final String? userRole;
  final Function(int, {Map<String, dynamic>? student})? onNavigate;
  const DataSiswaPage({super.key, this.studentNis, this.studentClass, this.isEmbedded = false, this.userName, this.userRole, this.onNavigate});

  @override
  State<DataSiswaPage> createState() => _DataSiswaPageState();
}

class _DataSiswaPageState extends State<DataSiswaPage> with LocaleAwareState {
  // --- Color Palette ---
  Color get primaryTeal => AppColors.isDark ? AppColors.brand : AppColors.primary;
  // Transparan HANYA saat embedded di dashboard (agar aurora tembus).
  // Saat dibuka standalone (mis. dari notifikasi), tetap opaque.
  Color get backgroundColor =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;

  final apiService = ApiService();
  Timer? _refreshTimer;
  // Penjaga agar pemuatan data tidak tumpang-tindih (lihat LoadGuard).
  final LoadGuard _loadGuard = LoadGuard();
  StreamSubscription<RealtimeEvent>? _rtSub;
  List<dynamic> _all = [];
  List<dynamic> _filtered = [];
  bool _loading = true;

  // Filter States
  bool _showFilters = false;
  final TextEditingController _searchController = TextEditingController();
  String _selectedBatch = 'Angkatan';
  String _selectedClass = 'Kelas';
  String _selectedRombel = 'Nama Kelas';
  String _selectedStatus = 'Semua Status';

  final List<String> _statuses = ['Semua Status', 'Aktif', 'Lulus', 'Keluar', 'Nonaktif'];

  @override
  void initState() {
    super.initState();
    if (widget.userRole == 'User') {
      _fetchSingleStudentData();
    } else {
      _initRealtime();
    }
    _searchController.addListener(_applyFilters);
  }

  @override
  void dispose() {
    // Hentikan pemuatan susulan sebelum state dilepas, supaya tidak ada
    // setState pada widget yang sudah mati.
    _loadGuard.reset();
    _refreshTimer?.cancel();
    _rtSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchSingleStudentData() async {
    if (widget.studentNis == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final response = await apiService.callRpc('get_my_profile', params: {'p_nis': widget.studentNis});
      if (mounted && response != null) {
        setState(() {
          _all = response as List<dynamic>;
          _applyFilters();
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching student profile: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _initRealtime() {
    _fetchData();
    // Realtime (SSE): muat ulang daftar siswa begitu ada perubahan di server.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (mounted && ev.touches(['students'])) _fetchData(isSilent: true);
    });
    // Fallback: polling jarang (60s) kalau SSE sempat terputus.
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _fetchData(isSilent: true));
  }

  Future<void> _fetchData({bool isSilent = false}) async {
    // Penjaga: initState, SSE, timer, dan tarik-refresh bisa memanggil fungsi
    // ini hampir bersamaan. Tanpa penjaga, beberapa request berjalan paralel
    // dan respons yang datang tidak berurutan bisa menimpa hasil terbaru
    // dengan data lama -> daftar tampak berkedip / seolah bertambah.
    await _loadGuard.run(() async {
      if (!isSilent) setState(() => _loading = true);
      try {
        final data = await apiService.getTable('students');
        if (!mounted) return;
        setState(() {
          _all = data;
          _all.sort((a, b) => (a['name'] ?? '').toString().compareTo((b['name'] ?? '').toString()));
          _applyFilters();
          _loading = false;
        });
      } catch (e) {
        debugPrint('Error fetch data: $e');
        if (mounted && !isSilent) setState(() => _loading = false);
      }
    });
  }

  void _applyFilters() {
    setState(() {
      _filtered = _all.where((s) {
        final query = _searchController.text.toLowerCase();
        final name = (s['name'] ?? '').toString().toLowerCase();
        final nis = (s['nis'] ?? '').toString().toLowerCase();
        final nik = (s['nik'] ?? '').toString().toLowerCase();
        final parent = (s['father_name'] ?? s['mother_name'] ?? '').toString().toLowerCase();
        
        final matchesSearch = name.contains(query) || nis.contains(query) || nik.contains(query) || parent.contains(query);
        // Bandingkan ternormalisasi ("TK A" == "TKA", "2025/2026" == "2025"),
        // kalau tidak siswa berformat berbeda tidak muncul di daftar.
        final matchesBatch =
            _selectedBatch == 'Angkatan' || sameBatch(s['batch'], _selectedBatch);
        final matchesClass =
            _selectedClass == 'Kelas' || sameClass(s['class'], _selectedClass);
        final matchesRombel =
            _selectedRombel == 'Nama Kelas' || sameClass(s['rombel'], _selectedRombel);
        final matchesStatus = _selectedStatus == 'Semua Status' || s['status'] == _selectedStatus;

        return matchesSearch && matchesBatch && matchesClass && matchesRombel && matchesStatus;
      }).toList();
    });
  }

  Future<void> _deleteStudent(Map<String, dynamic> student) async {
    // Lapis kedua: hanya staf (Admin/Guru/Super Admin) yang boleh menghapus.
    // Siswa 'User' diblokir meski tombolnya tak pernah tampil untuk mereka.
    if (widget.userRole == 'User') return;

    // Konfirmasi — format sama seperti Data Guru.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.tr('Hapus Data')),
        content: Text('Apakah Anda yakin ingin menghapus data siswa ${student['name']}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppStrings.tr('Batal'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(AppStrings.tr('Hapus')),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      // hard: true -> benar-benar dihapus dari database (bukan sekadar
      // ditandai Nonaktif), sesuai permintaan pengguna.
      await apiService.delete('students', student['id'], hard: true);
      if (mounted) {
        NotificationHelper.show(context, 'Siswa ${student['name']} berhasil dihapus');
        await _fetchData(isSilent: true);
      }
    } catch (e) {
      if (mounted) {
        NotificationHelper.show(context, 'Gagal menghapus data: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;

    return Container(
      color: backgroundColor,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, isMobile ? 12 : 24, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeaderSection(),
                  const SizedBox(height: 24),
                  if (widget.userRole != 'User') _buildFilterSection(),
                  if (widget.userRole != 'User') const SizedBox(height: 24),
                  _buildDataTableCard(),
                ],
              ),
            ),
    );
  }

  Widget _buildHeaderSection() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.t('data_siswa'),
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: textDark, letterSpacing: -0.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.userRole != 'User')
                Expanded(
                  child: _headerButtonMobile(Icons.add_rounded, 'Tambah', onTap: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!(10);
                    } else {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const TambahSiswaPage()));
                    }
                  }, isPrimary: true),
                ),
              if (widget.userRole != 'User') const SizedBox(width: 8),
              if (widget.userRole != 'User')
                Expanded(
                  child: _headerButtonMobile(Icons.upload_rounded, 'Import', onTap: () async {
                    try {
                      int count = await ExcelHelper.importStudentsFromExcel();
                      if (count > 0) {
                        if (mounted) NotificationHelper.show(context, 'Berhasil mengimpor $count data siswa');
                      }
                    } catch (e) {
                      if (mounted) NotificationHelper.show(context, 'Gagal impor data: $e', isError: true);
                    }
                  }),
                ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(child: Text(AppStrings.t('data_siswa'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: textDark))),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.paleBlue,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${_filtered.length} dari ${_all.length} data',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.paleBlueText),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Wrap (bukan Row) supaya tombol turun baris kalau layar sempit —
        // sebelumnya Row bikin tombol terpotong di tepi layar sempit.
        if (widget.userRole != 'User')
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              runSpacing: 8,
              children: [
                _headerButton(Icons.upload_outlined, 'Import Excel', onTap: () async {
                  try {
                    int count = await ExcelHelper.importStudentsFromExcel();
                    if (count > 0) {
                      if (mounted) NotificationHelper.show(context, 'Berhasil mengimpor $count data siswa');
                    }
                  } catch (e) {
                    if (mounted) NotificationHelper.show(context, 'Gagal impor data: $e', isError: true);
                  }
                }),
                ElevatedButton.icon(
                  onPressed: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!(10); // Index for TambahSiswaPage
                    } else {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const TambahSiswaPage()));
                    }
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(AppStrings.tr('Tambah Siswa'), style: TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryTeal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _headerButton(IconData icon, String label, {VoidCallback? onTap}) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18, color: textDark),
      label: Text(label, style: TextStyle(color: textDark, fontWeight: FontWeight.w500)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: AppColors.borderColor),
      ),
    );
  }

  Widget _headerButtonMobile(IconData icon, String label, {VoidCallback? onTap, bool isPrimary = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: isPrimary ? primaryTeal : AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          border: isPrimary ? null : Border.all(color: AppColors.borderColor),
          boxShadow: [
            BoxShadow(
              color: isPrimary 
                  ? primaryTeal.withValues(alpha: 0.2) 
                  : Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 4),
            )
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isPrimary ? Colors.white : primaryTeal),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: isPrimary ? Colors.white : textDark,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterSection() {
    double screenWidth = MediaQuery.of(context).size.width;
    bool isMobile = screenWidth < 600;

    // 1. Angkatan unik ternormalisasi ("2025/2026" == "2025") supaya tidak
    //    muncul dua pilihan berbeda untuk tahun yang sama.
    final batchMap = <String, String>{};
    for (final s in _all) {
      final k = normBatch(s['batch']);
      if (k.isNotEmpty) batchMap.putIfAbsent(k, () => k);
    }
    final batchesList = ['Angkatan', ...batchMap.values.toList()..sort()];

    // 2. Filter for Class choices based on Angkatan (ternormalisasi).
    final tempForClass = _all
        .where((s) => _selectedBatch == 'Angkatan' || sameBatch(s['batch'], _selectedBatch))
        .toList();
    final classMap = <String, String>{};
    for (final s in tempForClass) {
      final k = normClass(s['class']);
      if (k.isNotEmpty) classMap.putIfAbsent(k, () => k);
    }
    final classesList = ['Kelas', ...classMap.values.toList()..sort()];

    // Validasi: Jika kelas terpilih tidak ada di list baru, reset
    if (!classesList.contains(_selectedClass)) {
      _selectedClass = 'Kelas';
    }

    // 3. Filter for Rombel choices based on Angkatan & Kelas (ternormalisasi).
    final tempForRombel = tempForClass
        .where((s) => _selectedClass == 'Kelas' || sameClass(s['class'], _selectedClass))
        .toList();
    final rombelMap = <String, String>{};
    for (final s in tempForRombel) {
      final raw = (s['rombel'] ?? '').toString().trim();
      final k = normClass(raw);
      if (k.isNotEmpty) rombelMap.putIfAbsent(k, () => raw);
    }
    final rombelList = ['Nama Kelas', ...rombelMap.values.toList()..sort()];

    // Validasi: Jika rombel terpilih tidak ada di list baru, reset
    if (!rombelList.contains(_selectedRombel)) {
      _selectedRombel = 'Nama Kelas';
    }

    return Container(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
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
                    // Samakan dengan dropdown filter di sebelahnya, yang memakai
                    // cardWhite (#14161D di dark). backgroundColor lebih gelap
                    // (#0A0C11) sehingga kotak cari tampak seperti "lubang" di
                    // dalam panel dan tidak senada dengan Angkatan/Kelas.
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
                          decoration: InputDecoration(
                            // Latar transparan: container luar yang menyediakan warna.
                            // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                            filled: false,
                            hintText: isMobile ? 'Cari...' : 'Cari nama siswa, NIS, NIK, atau nama orang tua...',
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
                isMobile ? '' : (_showFilters ? 'Tutup Filter' : 'Buka Filter'),
                onTap: () => setState(() => _showFilters = !_showFilters),
              ),
            ],
          ),
          if (_showFilters) ...[
            const SizedBox(height: 16),
            if (isMobile)
              Column(
                children: [
                  Row(
                    children: [
                      _dropdownFilter(batchesList, _selectedBatch, (v) {
                        setState(() => _selectedBatch = v!);
                        _applyFilters();
                      }),
                      const SizedBox(width: 8),
                      _dropdownFilter(classesList, _selectedClass, (v) {
                        setState(() => _selectedClass = v!);
                        _applyFilters();
                      }),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _dropdownFilter(rombelList, _selectedRombel, (v) {
                        setState(() => _selectedRombel = v!);
                        _applyFilters();
                      }),
                      const SizedBox(width: 8),
                      _dropdownFilter(_statuses, _selectedStatus, (v) {
                        setState(() => _selectedStatus = v!);
                        _applyFilters();
                      }),
                    ],
                  ),
                ],
              )
            else
              Row(
                children: [
                  _dropdownFilter(batchesList, _selectedBatch, (v) {
                    setState(() => _selectedBatch = v!);
                    _applyFilters();
                  }),
                  const SizedBox(width: 12),
                  _dropdownFilter(classesList, _selectedClass, (v) {
                    setState(() => _selectedClass = v!);
                    _applyFilters();
                  }),
                  const SizedBox(width: 12),
                  _dropdownFilter(rombelList, _selectedRombel, (v) {
                    setState(() => _selectedRombel = v!);
                    _applyFilters();
                  }),
                  const SizedBox(width: 12),
                  _dropdownFilter(_statuses, _selectedStatus, (v) {
                    setState(() => _selectedStatus = v!);
                    _applyFilters();
                  }),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _outlinedIconBtn(IconData icon, String label, {bool hasChevron = false, VoidCallback? onTap}) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: AppColors.borderColor),
        backgroundColor: AppColors.backgroundColor,
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: textDark),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: textDark, fontWeight: FontWeight.w500)),
          if (hasChevron) ...[
            const SizedBox(width: 8),
            Icon(Icons.keyboard_arrow_down, size: 16, color: AppColors.textMuted),
          ],
        ],
      ),
    );
  }

  Widget _dropdownFilter(List<String> items, String selectedValue, ValueChanged<String?> onChanged) {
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
                child: Text(value),
              );
            }).toList(),
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  Widget _buildDataTableCard() {
    final isMobile = MediaQuery.of(context).size.width < 600;
    if (isMobile) {
      return Column(
        children: [..._filtered.map((s) => _buildStudentMobileCard(s))],
      );
    }
    if (_filtered.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 48),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor),
          boxShadow: AppColors.cardShadow,
        ),
        child: Text(AppStrings.t('belum_ada_siswa'), style: TextStyle(color: textMuted, fontSize: 13, fontWeight: FontWeight.w600)),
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
          for (int i = 0; i < _filtered.length; i++) _buildStudentRow(_filtered[i], i),
        ],
      ),
    );
  }

  Widget _tableCell(String text, int flex, {bool bold = false, Color? color}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? textSecondary,
        ),
      ),
    );
  }

  Widget _buildTableHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      color: AppColors.backgroundColor,
      child: Row(
        children: [
          _tableCell('NAMA & NIS', 4, bold: true, color: textMuted),
          _tableCell('KELAS', 2, bold: true, color: textMuted),
          _tableCell('ANGKATAN', 2, bold: true, color: textMuted),
          _tableCell('NAMA KELAS', 2, bold: true, color: textMuted),
          _tableCell('STATUS', 2, bold: true, color: textMuted),
          Expanded(
            flex: 2,
            child: Text(
              AppStrings.t('aksi'),
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textMuted, letterSpacing: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudentRow(Map<String, dynamic> s, int index) {
    return Material(
      color: AppColors.cardWhite,
      child: InkWell(
        onTap: () {
          if (widget.onNavigate != null) {
            widget.onNavigate!(15, student: s);
          } else {
            Navigator.push(context, MaterialPageRoute(builder: (_) => DetailSiswaPage(student: s, userRole: widget.userRole ?? 'User')));
          }
        },
        hoverColor: AppColors.brandSoft.withValues(alpha: 0.6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.borderColor)),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    MiniAvatar(
                      photoUrl: s['photo_url']?.toString(),
                      name: s['name']?.toString(),
                      radius: 16,
                      background: primaryTeal.withValues(alpha: 0.1),
                      foreground: primaryTeal,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s['name'] ?? '-',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textDark),
                          ),
                          Text(
                            (s['nik'] ?? '').toString().trim().isNotEmpty
                                ? 'NIS: ${s['nis'] ?? '-'}  •  NIK: ${s['nik']}'
                                : 'NIS: ${s['nis'] ?? '-'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _tableCell('${s['class'] ?? '-'}', 2),
              _tableCell('${s['batch'] ?? '-'}', 2),
              _tableCell('${s['rombel'] ?? '-'}', 2),
              Expanded(flex: 2, child: _statusChip('${s['status'] ?? '-'}')),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.userRole != 'User')
                        _actionBtn(Icons.edit_outlined, Colors.blue, onTap: () {
                          if (widget.onNavigate != null) {
                            widget.onNavigate!(10, student: s);
                          } else {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => TambahSiswaPage(student: s)));
                          }
                        }),
                      if (widget.userRole != 'User') SizedBox(width: 8),
                      if (widget.userRole != 'User')
                        _actionBtn(Icons.delete_outline, Colors.red, onTap: () => _deleteStudent(s)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusChip(String status) {
    Color bg = AppColors.backgroundColor;
    Color fg = textMuted;
    if (status == 'Aktif') {
      bg = AppColors.paleGreen;
      fg = AppColors.paleGreenText;
    } else if (status == 'Lulus') {
      bg = AppColors.paleYellow;
      fg = AppColors.paleYellowText;
    } else if (status == 'Keluar') {
      bg = AppColors.paleRed;
      fg = AppColors.paleRedText;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(status, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
    );
  }

  Widget _buildStudentMobileCard(Map<String, dynamic> s) {
    bool isLulus = s['status'] == 'Lulus';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isLulus ? AppColors.paleGreen : AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 12, offset: const Offset(0, 4))
        ],
        border: Border.all(color: isLulus ? AppColors.paleGreen : AppColors.borderColor),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (widget.onNavigate != null) {
              widget.onNavigate!(15, student: s);
            } else {
              Navigator.push(context, MaterialPageRoute(builder: (_) => DetailSiswaPage(student: s, userRole: widget.userRole ?? 'User')));
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                MiniAvatar(
                  photoUrl: s['photo_url']?.toString(),
                  name: s['name']?.toString(),
                  radius: 24,
                  background: primaryTeal.withValues(alpha: 0.1),
                  foreground: primaryTeal,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s['name'] ?? '-',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textDark),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s['class'] ?? '-'} • ${s['batch'] ?? '-'}',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                if (widget.userRole != 'User')
                  _actionBtn(Icons.edit_outlined, Colors.blue, onTap: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!(10, student: s);
                    } else {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => TambahSiswaPage(student: s)));
                    }
                  }),
                if (widget.userRole != 'User') const SizedBox(width: 8),
                if (widget.userRole != 'User')
                  _actionBtn(Icons.delete_outline, Colors.red, onTap: () => _deleteStudent(s)),
                if (widget.userRole != 'User') const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: textMuted, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionBtn(IconData icon, Color color, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: color, size: 18),
      ),
    );
  }
}