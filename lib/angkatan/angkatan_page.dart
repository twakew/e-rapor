import 'dart:async';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../datasiwa/detail_siswa.dart';
import '../utils/notification_helper.dart';
import '../widgets/profile_photo_avatar.dart';

class AngkatanPage extends StatefulWidget {
  final String? studentNis;
  final String? userRole;
  final Function(int, {Map<String, dynamic>? student, Map<String, dynamic>? batchData})? onNavigate;

  const AngkatanPage({super.key, this.studentNis, this.userRole, this.onNavigate});

  @override
  State<AngkatanPage> createState() => _AngkatanPageState();
}

class _AngkatanPageState extends State<AngkatanPage> with LocaleAwareState {
  final apiService = ApiService();
  bool _isLoading = true;

  bool get _isMobile => MediaQuery.of(context).size.width < 900;

  List<Map<String, dynamic>> _angkatanList = [];
  List<Map<String, dynamic>> _filteredAngkatan = [];
  String _searchQuery = '';
  /// Dropdown filter disembunyikan secara bawaan supaya daftar angkatan
  /// langsung terlihat. Dibuka lewat tombol panah di samping kotak cari.
  bool _showFilters = false;
  String _sortBy = 'Terbaru';
  String _userRole = 'User';
  Timer? _refreshTimer;
  StreamSubscription<RealtimeEvent>? _rtSub;
  bool _isFetching = false;

  // Project Palette
  Color get primaryTeal => AppColors.isDark ? AppColors.brand : AppColors.primary;
  Color get primaryBlue => AppColors.isDark ? AppColors.brand : AppColors.secondary;
  Color get darkNavy => AppColors.textDark;
  // Transparan di dark mode agar aurora dashboard tembus (halaman ini
  // dirender di dalam AuroraBackground).
  Color get backgroundColor => AppColors.pageSurface;
  Color get bgLight => AppColors.backgroundColor;
  Color get textDark => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
  Color get borderColor => AppColors.borderColor;

  @override
  void initState() {
    super.initState();
    _initData();
    // Realtime (SSE): data angkatan ter-update begitu ada perubahan.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (mounted && ev.touches(['students'])) _fetchAngkatanData(isSilent: true);
    });
    // Fallback: polling jarang (60s) kalau SSE sempat terputus.
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _fetchAngkatanData(isSilent: true));
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _rtSub?.cancel();
    super.dispose();
  }

  Future<void> _initData() async {
    await _fetchUserRole();
    await _fetchAngkatanData();
  }

  Future<void> _fetchUserRole() async {
    if (mounted) setState(() => _userRole = widget.userRole ?? 'User');
  }

  Future<void> _fetchAngkatanData({bool isSilent = false}) async {
    // Cegah fetch bertumpuk (SSE + timer + pull-to-refresh bisa memicu
    // beberapa request sekaligus untuk data yang sama).
    if (_isFetching) return;
    _isFetching = true;
    try {
      if (mounted && !isSilent) setState(() => _isLoading = true);

      List<dynamic> allStudents;

      if (_userRole == 'User' && widget.studentNis != null) {
        // Siswa: tampilkan SEMUA angkatan (2024, 2025, dst), bukan hanya
        // angkatannya sendiri. Sebelumnya hanya 1 angkatan yang muncul
        // sehingga daftar terlihat "cuma 2025". RPC ini mengirim kolom
        // akademik saja (tanpa agama/alamat/NIK/telepon).
        final allRows = await apiService.callRpc('get_angkatan_all');
        allStudents = (allRows is List) ? allRows : <dynamic>[];
        if (allStudents.isEmpty) {
          // fallback: minimal angkatannya sendiri tetap tampil.
          final batchRows = await apiService.callRpc('get_my_batch', params: {'p_nis': widget.studentNis});
          allStudents = (batchRows is List) ? batchRows : <dynamic>[];
        }
      } else {
        allStudents = await apiService.getTable('students');
      }

      Map<String, Map<String, dynamic>> batchMap = {};

      for (var s in allStudents) {
        String batch = s['batch']?.toString().trim() ?? 'Lainnya';
        if (!batchMap.containsKey(batch)) {
          batchMap[batch] = {
            'batch': batch, 'total': 0, 'lulus': 0, 'aktif': 0,
            // Hitungan per kelas dibuat dinamis (key = nama kelas tanpa spasi),
            // supaya kelas baru seperti TK C ikut terhitung tanpa ubah kode.
            'classCounts': <String, int>{},
            'students': [],
          };
        }
        batchMap[batch]!['students'].add(s);
        batchMap[batch]!['total'] = (batchMap[batch]!['total'] as int) + 1;
        bool isLulus = s['status']?.toString().toLowerCase() == 'lulus';
        if (isLulus) {
          batchMap[batch]!['lulus'] = (batchMap[batch]!['lulus'] as int) + 1;
        } else {
          batchMap[batch]!['aktif'] = (batchMap[batch]!['aktif'] as int) + 1;
        }
        // Database menyimpan "TKA"/"TKB" (tanpa spasi); normalisasi dulu
        // supaya "TK A" dan "TKA" dianggap kelas yang sama.
        final className =
            (s['class']?.toString() ?? '').toUpperCase().replaceAll(RegExp(r'\s+'), '');
        if (className.isNotEmpty) {
          final counts = batchMap[batch]!['classCounts'] as Map<String, int>;
          counts[className] = (counts[className] ?? 0) + 1;
        }
      }

      List<Map<String, dynamic>> result = batchMap.values.toList();
      result.sort((a, b) => b['batch'].compareTo(a['batch']));

      if (mounted) {
        setState(() {
          _angkatanList = result;
          _filterAngkatan();
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error total di Angkatan: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        NotificationHelper.show(context, 'Gagal memuat data: $e', isError: true);
      }
    } finally {
      _isFetching = false;
    }
  }

  void _filterAngkatan() {
    setState(() {
      var list = _angkatanList.where((a) {
        if (_searchQuery.isEmpty) return true;
        return a['batch'].toString().toLowerCase().contains(_searchQuery.toLowerCase());
      }).toList();
      // Urutkan berdasarkan tahun angkatan.
      list.sort((a, b) {
        final av = int.tryParse(a['batch'].toString().replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
        final bv = int.tryParse(b['batch'].toString().replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
        return _sortBy == 'Terbaru' ? bv.compareTo(av) : av.compareTo(bv);
      });
      _filteredAngkatan = list;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,
      body: _isLoading 
        ? Center(child: CircularProgressIndicator(color: primaryTeal))
        : Column(
            children: [
              _buildHeaderBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: _isMobile ? 16 : 40, vertical: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFilterRow(),
                      const SizedBox(height: 32),
                      _buildGridSection(),
                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ),
            ],
          ),
    );
  }

  /// Ringkasan jumlah siswa per kelas untuk satu angkatan.
  /// Contoh hasil: "TKA: 11 • TKB: 3". Kalau tidak ada kelas, "-".
  String _classSummary(dynamic raw) {
    if (raw is! Map) return '-';
    final entries = raw.entries
        .where((e) => (e.value as int) > 0)
        .toList()
      ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
    if (entries.isEmpty) return '-';
    return entries.map((e) => '${e.key}: ${e.value}').join(' • ');
  }

  Widget _buildHeaderBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(_isMobile ? 16 : 40, _isMobile ? 12 : 48, _isMobile ? 16 : 40, _isMobile ? 16 : 24),
      color: Colors.transparent,
      alignment: Alignment.centerLeft,
      child: Text(AppStrings.tr('Data Angkatan'), style: TextStyle(fontSize: _isMobile ? 20 : 26, fontWeight: FontWeight.bold, color: textDark)),
    );
  }

  Widget _buildFilterRow() {
    if (_isMobile) {
      return Column(
        children: [
          Container(
            height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: AppColors.cardWhite, 
              borderRadius: BorderRadius.circular(12), 
              border: Border.all(color: borderColor)
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 20, color: primaryTeal),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    onChanged: (v) {
                      _searchQuery = v;
                      _filterAngkatan();
                    },
                    decoration: InputDecoration(
                      // Latar transparan: container luar yang menyediakan warna.
                      // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                      filled: false,
                      hintText: AppStrings.tr('Cari angkatan...'),
                      hintStyle: TextStyle(fontSize: 14, color: textMuted),
                      border: InputBorder.none,
                      // Border hanya dari container luar; kalau tidak dimatikan,
                      // tema global menggambar border ungu saat fokus sehingga garisnya dobel.
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                _filterToggleBtn(),
              ],
            ),
          ),
          if (_showFilters) ...[
            const SizedBox(height: 12),
            _sortDropdown(),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: _statusBadge('Total Angkatan: ${_angkatanList.length}', primaryTeal),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: AppColors.cardWhite, 
              borderRadius: BorderRadius.circular(12), 
              border: Border.all(color: borderColor)
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 20, color: primaryTeal),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    onChanged: (v) {
                      _searchQuery = v;
                      _filterAngkatan();
                    },
                    decoration: InputDecoration(
                      // Latar transparan: container luar yang menyediakan warna.
                      // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                      filled: false,
                      hintText: AppStrings.tr('Cari tahun angkatan (contoh: 2025)'),
                      hintStyle: TextStyle(fontSize: 14, color: textMuted),
                      border: InputBorder.none,
                      // Border hanya dari container luar; kalau tidak dimatikan,
                      // tema global menggambar border ungu saat fokus sehingga garisnya dobel.
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                _filterToggleBtn(),
              ],
            ),
          ),
        ),
        if (_showFilters) ...[
          const SizedBox(width: 16),
          _sortDropdown(),
        ],
        const SizedBox(width: 16),
        _statusBadge('Total Angkatan: ${_angkatanList.length}', primaryTeal),
      ],
    );
  }

  /// Tombol panah buka/tutup dropdown filter.
  Widget _filterToggleBtn() {
    return IconButton(
      onPressed: () => setState(() => _showFilters = !_showFilters),
      icon: Icon(
        _showFilters
            ? Icons.keyboard_arrow_up_rounded
            : Icons.keyboard_arrow_down_rounded,
        size: 20,
        color: primaryTeal,
      ),
      tooltip: _showFilters ? 'Tutup filter' : 'Buka filter',
      visualDensity: VisualDensity.compact,
    );
  }

  /// Dropdown urutan angkatan.
  Widget _sortDropdown() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      height: 42,
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          // Menu bukaan diberi gaya sendiri supaya tidak memakai tampilan
          // default Material (latar abu & jarak baris lebar).
          dropdownColor: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          itemHeight: 48,
          menuMaxHeight: 320,
          value: _sortBy,
          isExpanded: true,
          icon: Icon(Icons.arrow_drop_down_rounded, color: textMuted),
          style: TextStyle(fontSize: 12, color: textDark, fontWeight: FontWeight.w500),
          items: ['Terbaru', 'Terlama'].map((e) => DropdownMenuItem(
            value: e,
            child: Text('Urutkan: $e', maxLines: 1, overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: (v) => setState(() { _sortBy = v!; _filterAngkatan(); }),
        ),
      ),
    );
  }

  Widget _statusBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.1)),
      ),
      child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
    );
  }

  Widget _buildGridSection() {
    if (!_isMobile && _filteredAngkatan.isNotEmpty) {
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: AppColors.cardShadow,
        ),
        child: Column(
          children: [
            _buildTableHeader(),
            for (final data in _filteredAngkatan) _buildAngkatanRow(data),
          ],
        ),
      );
    }
    if (_filteredAngkatan.isEmpty) {
      return Center(
        child: Column(
          children: [
            const SizedBox(height: 100),
            Icon(Icons.school_outlined, size: 80, color: textMuted.withValues(alpha: 0.3)),
            const SizedBox(height: 16),
            Text(AppStrings.tr('Data angkatan tidak ditemukan'), style: TextStyle(color: textSecondary, fontSize: 16, fontWeight: FontWeight.w500)),
          ],
        ),
      );
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final crossAxisCount = screenWidth > 1200 ? 4 : (screenWidth > 800 ? 3 : 2);

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _isMobile ? 2 : crossAxisCount,
        mainAxisSpacing: _isMobile ? 12 : 24,
        crossAxisSpacing: _isMobile ? 12 : 24,
        mainAxisExtent: _isMobile ? 220 : null,
        childAspectRatio: screenWidth > 600 ? 0.75 : 0.8,
      ),
      itemCount: _filteredAngkatan.length,
      itemBuilder: (context, index) => _buildAngkatanCard(_filteredAngkatan[index]),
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
      color: backgroundColor,
      child: Row(
        children: [
          _tableCell('ANGKATAN', 4, bold: true, color: textMuted),
          _tableCell('TOTAL SISWA', 2, bold: true, color: textMuted),
          _tableCell('SISWA AKTIF', 2, bold: true, color: textMuted),
          _tableCell('ALUMNI', 2, bold: true, color: textMuted),
          Expanded(
            flex: 2,
            child: Text(
              '',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textMuted, letterSpacing: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAngkatanRow(Map<String, dynamic> data) {
    final String batch = data['batch'];
    return Material(
      color: AppColors.cardWhite,
      child: InkWell(
        onTap: () => _showAngkatanDetails(data),
        hoverColor: AppColors.brandSoft.withValues(alpha: 0.6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: borderColor)),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: primaryTeal.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.school_rounded, color: primaryTeal, size: 16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Angkatan $batch',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textDark),
                          ),
                          Text(
                            _classSummary(data['classCounts']),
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
              _tableCell('${data['total']}', 2),
              _tableCell('${data['aktif']}', 2, bold: true, color: primaryTeal),
              _tableCell('${data['lulus']}', 2, bold: true, color: AppColors.successGreen),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Icon(Icons.chevron_right_rounded, color: textMuted, size: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAngkatanCard(Map<String, dynamic> data) {
    String batch = data['batch'];
    int total = data['total'];
    int lulus = data['lulus'];
    int aktif = data['aktif'];

    return InkWell(
      onTap: () => _showAngkatanDetails(data),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: EdgeInsets.all(_isMobile ? 12 : 20), 
        decoration: BoxDecoration(
          color: AppColors.cardWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(8), 
                  decoration: BoxDecoration(color: primaryTeal.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.school_rounded, color: primaryTeal, size: 18), 
                ),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.isDark ? const Color(0xFF34D399).withValues(alpha: 0.12) : const Color(0xFF10B981).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
                    child: Text(batch, style: TextStyle(color: AppColors.successGreen, fontWeight: FontWeight.bold, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12), 
            Text('Angkatan $batch', style: TextStyle(fontSize: _isMobile ? 14 : 16, fontWeight: FontWeight.bold, color: textDark), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4), 
            Text(_classSummary(data['classCounts']),
                style: TextStyle(fontSize: 11, color: textMuted, fontWeight: FontWeight.w600),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            const Spacer(),
            const Divider(height: 16), 
            _statMiniRow('Total Siswa', total.toString(), textDark),
            const SizedBox(height: 4),
            _statMiniRow('Siswa Aktif', aktif.toString(), primaryTeal),
            const SizedBox(height: 4),
            _statMiniRow('Alumni', lulus.toString(), AppColors.isDark ? const Color(0xFF34D399) : const Color(0xFF059669)),
          ],
        ),
      ),
    );
  }

  Widget _statMiniRow(String label, String value, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: textSecondary, fontWeight: FontWeight.w500)),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: valueColor)),
      ],
    );
  }

  void _showAngkatanDetails(Map<String, dynamic> data) {
    if (widget.onNavigate != null) {
      widget.onNavigate!(27, batchData: data);
    } else {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _AngkatanDetailSheet(
          data: data,
          userRole: _userRole,
          studentNis: widget.studentNis,
          onRefresh: _fetchAngkatanData,
          primaryBlue: primaryBlue,
          darkNavy: darkNavy,
          textSecondary: textSecondary,
          borderColor: borderColor,
          bgLight: bgLight,
          onNavigate: widget.onNavigate,
        ),
      );
    }
  }
}

class _AngkatanDetailSheet extends StatefulWidget {
  final Map<String, dynamic> data;
  final String userRole;
  final String? studentNis;
  final VoidCallback onRefresh;
  final Color primaryBlue;
  final Color darkNavy;
  final Color textSecondary;
  final Color borderColor;
  final Color bgLight;
  final Function(int, {Map<String, dynamic>? student, Map<String, dynamic>? batchData})? onNavigate;

  const _AngkatanDetailSheet({
    required this.data,
    required this.userRole,
    this.studentNis,
    required this.onRefresh,
    required this.primaryBlue,
    required this.darkNavy,
    required this.textSecondary,
    required this.borderColor,
    required this.bgLight,
    this.onNavigate,
  });

  @override
  State<_AngkatanDetailSheet> createState() => _AngkatanDetailSheetState();
}

class _AngkatanDetailSheetState extends State<_AngkatanDetailSheet> with LocaleAwareState {
  String _selectedFilter = 'Semua';

  @override
  Widget build(BuildContext context) {
    List<dynamic> allStudents = widget.data['students'];
    String batch = widget.data['batch'];

    List<dynamic> filteredStudents = allStudents.where((s) {
      if (_selectedFilter == 'Semua') return true;
      return s['class']?.toString().toUpperCase() == _selectedFilter;
    }).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(width: 48, height: 6, decoration: BoxDecoration(color: widget.borderColor, borderRadius: BorderRadius.circular(4))),
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: widget.primaryBlue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                      child: Icon(Icons.groups_rounded, color: widget.primaryBlue),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Daftar Siswa Angkatan $batch', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: widget.darkNavy)),
                          Text('${allStudents.length} Siswa Terdaftar', style: TextStyle(color: widget.textSecondary, fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    _filterTab('Semua'),
                    const SizedBox(width: 8),
                    _filterTab('TK A'),
                    const SizedBox(width: 8),
                    _filterTab('TK B'),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Container(
              color: widget.bgLight,
              child: filteredStudents.isEmpty
                ? _buildEmpty()
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                    itemCount: filteredStudents.length,
                    itemBuilder: (context, index) => _buildStudentItem(filteredStudents[index]),
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterTab(String label) {
    bool sel = _selectedFilter == label;
    return InkWell(
      onTap: () => setState(() => _selectedFilter = label),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        decoration: BoxDecoration(
          color: sel ? AppColors.brand : AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: sel ? AppColors.brand : widget.borderColor),
          boxShadow: sel ? [BoxShadow(color: AppColors.brand.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 4))] : null,
        ),
        child: Text(
          label, 
          style: TextStyle(
            color: sel ? Colors.white : widget.textSecondary, 
            fontWeight: sel ? FontWeight.bold : FontWeight.w500, 
            fontSize: 13
          )
        ),
      ),
    );
  }

  Widget _buildStudentItem(dynamic student) {
    String name = student['name'] ?? '-';
    String nis = student['nis']?.toString() ?? '-';
    String cls = student['class'] ?? '-';
    String status = student['status'] ?? 'Aktif';

    final bool isAdmin = widget.userRole == 'Admin' || widget.userRole == 'Guru' || widget.userRole == 'Super Admin';
    final bool isOwnProfile = widget.studentNis == nis;
    final bool canSeeNis = isAdmin || isOwnProfile;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (!isAdmin && !isOwnProfile) {
              NotificationHelper.show(context, 'Hanya bisa melihat profil Anda sendiri', isError: true);
              return;
            }
            if (widget.onNavigate != null) {
              Navigator.pop(context);
              widget.onNavigate!(15, student: student);
            } else {
              Navigator.push(context, MaterialPageRoute(builder: (context) => DetailSiswaPage(student: student, userRole: widget.userRole, studentNis: widget.studentNis)));
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Foto siswa (kalau ada) — sebelumnya hanya huruf inisial.
                MiniAvatar(
                  photoUrl: student['photo_url']?.toString(),
                  name: name,
                  radius: 24,
                  background: widget.primaryBlue.withValues(alpha: 0.1),
                  foreground: widget.primaryBlue,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name, 
                        style: TextStyle(fontWeight: FontWeight.bold, color: widget.darkNavy, fontSize: 14, letterSpacing: 0.3)
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(cls, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: widget.textSecondary)),
                          const SizedBox(width: 8),
                          Text('•', style: TextStyle(fontSize: 11, color: widget.textSecondary)),
                          const SizedBox(width: 8),
                          Text(canSeeNis ? nis : '••••••••', style: TextStyle(fontSize: 12, color: widget.textSecondary)),
                        ],
                      ),
                    ],
                  ),
                ),
                _statusChip(status),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: widget.textSecondary.withValues(alpha: 0.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusChip(String status) {
    bool isLulus = status.toLowerCase() == 'lulus';
    bool isAktif = status.toLowerCase() == 'aktif';
    
    Color textColor = isLulus ? AppColors.paleBlueText : (isAktif ? AppColors.paleGreenText : AppColors.paleYellowText);
    Color bgColor = isLulus ? AppColors.paleBlue : (isAktif ? AppColors.paleGreen : AppColors.paleYellow);
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor, 
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: textColor.withValues(alpha: 0.1))
      ),
      child: Text(
        status.toUpperCase(), 
        style: TextStyle(color: textColor, fontWeight: FontWeight.bold, fontSize: 11)
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.person_off_outlined, size: 48, color: widget.textSecondary.withValues(alpha: 0.3)),
          const SizedBox(height: 12),
          Text(AppStrings.tr('Tidak ada siswa ditemukan'), style: TextStyle(color: widget.textSecondary, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}