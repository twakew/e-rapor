import 'dart:async';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import 'detail_kelas_page.dart';
import 'tambah_kelas.dart';
import '../dataguru/detail_guru.dart';
import '../utils/notification_helper.dart';
import '../utils/load_guard.dart';

class DataKelasPage extends StatefulWidget {
  final String? studentNis;
  final String? studentClass;
  final String? userRole;
  final bool isEmbedded;
  final Function(int, {Map<String, dynamic>? classData})? onNavigate;

  const DataKelasPage({super.key, this.studentNis, this.studentClass, this.userRole, this.isEmbedded = false, this.onNavigate});

  @override
  State<DataKelasPage> createState() => _DataKelasPageState();
}

class _DataKelasPageState extends State<DataKelasPage> with LocaleAwareState {
  // Colors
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
  final LoadGuard _loadGuard = LoadGuard();
  StreamSubscription<RealtimeEvent>? _rtSub;
  bool _loading = true;

  bool get _isMobile => MediaQuery.of(context).size.width < 900;

  /// Dropdown filter disembunyikan secara bawaan supaya daftar kelas langsung
  /// terlihat rapi. Pengguna membuka sendiri lewat tombol panah di samping
  /// kotak cari (pola sama dengan Data Siswa & Data Guru).
  bool _showFilters = false;

  // Filter States
  final TextEditingController _searchController = TextEditingController();
  String _selectedBatch = 'Angkatan';
  String _selectedClass = 'Kelas';
  String _selectedRombel = 'Nama Kelas';
  String _selectedStatus = 'Semua Status';

  List<Map<String, dynamic>> _allData = [];
  List<Map<String, dynamic>> _filteredData = [];

  List<String> _batches = ['Angkatan'];
  List<String> _classesList = ['Kelas'];
  List<String> _rombelList = ['Nama Kelas'];
  final List<String> _statusList = ['Semua Status', 'Aktif', 'Tidak Aktif'];

  @override
  void initState() {
    super.initState();
    _initRealtime();
    _searchController.addListener(_applyFilters);
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _rtSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _initRealtime() {
    _fetchData();
    // Realtime (SSE): muat ulang data kelas begitu ada perubahan di server.
    _rtSub = RealtimeService.instance.events.listen((ev) {
      if (mounted && ev.touches(['classes', 'students', 'teachers'])) _fetchData();
    });
    // Fallback: polling jarang (60s) kalau SSE sempat terputus.
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) => _fetchData());
  }

  /// Wrapper ber-penjaga agar pemuatan tidak tumpang-tindih (lihat LoadGuard).
  Future<void> _fetchData() {
    return _loadGuard.run(_fetchDataInner);
  }

  Future<void> _fetchDataInner() async {
    try {
      if (!mounted) return;

      // 1. Ambil data siswa
      List<dynamic> studentsData = [];
      if (widget.userRole == 'User') {
        try {
          // Siswa: tampilkan SEMUA kelas (semua angkatan), bukan hanya
          // rombelnya sendiri. Sebelumnya hanya 1 rombel terisi sehingga
          // daftar kelas lain tampak kosong.
          final rpc = await apiService.callRpc('get_angkatan_all');
          studentsData = rpc is List ? rpc : [];
          if (studentsData.isEmpty) {
            final fb = await apiService.callRpc('get_my_classmates', params: {'p_nis': widget.studentNis ?? ''});
            studentsData = fb is List ? fb : [];
          }
        } catch (e) {
          debugPrint('User Student Fetch Error: $e');
        }
      } else {
        studentsData = await apiService.getTable('students');
      }
      
      // 2. Ambil data guru (Wali Kelas) secara langsung tanpa RPC
      List<dynamic> teachersData = [];
      try {
        teachersData = await apiService.getTable('teachers');
        debugPrint('Fetched ${teachersData.length} teachers for matching');
      } catch (e) {
        // Muat data: diam saja; timer/SSE akan mencoba lagi.
        debugPrint('[data kelas] gagal muat data guru: $e');
      }

      // 2b. Ambil tabel classes (sumber id kelas) untuk edit/hapus.
      // Khusus staf — siswa dilarang baca tabel classes (403) & tidak butuh.
      List<dynamic> classesData = [];
      if (widget.userRole != 'User') {
        try {
          classesData = await apiService.getTable('classes');
        } catch (e) {
          debugPrint('[data kelas] gagal muat data kelas: $e');
        }
      }

      // 2c. Ambil relasi wali kelas (bisa lebih dari satu per kelas).
      // Map: class_id -> [nama guru, ...]
      final Map<String, List<String>> waliByClass = {};
      if (widget.userRole != 'User') {
        for (final c in classesData) {
          final cid = c['id']?.toString();
          if (cid == null || cid.isEmpty) continue;
          try {
            final rel = await apiService.getClassTeachers(cid);
            if (rel.isNotEmpty) {
              waliByClass[cid] = rel
                  .map((t) => (t['name'] ?? '').toString())
                  .where((s) => s.isNotEmpty)
                  .toList();
            }
          } catch (_) {}
        }
      }

      if (!mounted) return;

      // Normalisasi super bersih buat perbandingan (Robust Matching)
      String superClean(dynamic val) {
        if (val == null || val.toString().isEmpty || val.toString() == '-') return '';
        String s = val.toString().toLowerCase().trim();
        // Hilangkan kata-kata umum bahkan tanpa spasi
        s = s.replaceAll('tk', '').replaceAll('kelompok', '').replaceAll('kelas', '');
        // Buang semua karakter aneh (spasi, strip, titik, dll)
        return s.replaceAll(RegExp(r'[^a-z0-9]'), '').trim();
      }

      // Grouping siswa berdasarkan kombinasi Kelas, Rombel, dan Angkatan
      Map<String, List<Map<String, dynamic>>> groupedClasses = {};
      for (var s in studentsData) {
        final rawClass = (s['class'] ?? s['class_name'] ?? '').toString().trim();
        if (rawClass.isEmpty) continue;
        
        // Coba cari rombel dari berbagai kemungkinan nama field
        final rawRombel = (s['rombel'] ?? s['rombel_name'] ?? s['rombel_siswa'] ?? '-').toString().trim();
        final rawBatch = (s['batch'] ?? s['angkatan'] ?? s['batch_name'] ?? '-').toString().trim();
        
        String key = "$rawClass|$rawRombel|$rawBatch";
        groupedClasses.putIfAbsent(key, () => []).add(s);
      }

      List<Map<String, dynamic>> processedData = [];
      int idx = 1;

      for (var key in groupedClasses.keys) {
        final students = groupedClasses[key]!;
        final parts = key.split('|');
        String className = parts[0];
        String rombelName = parts[1];
        String batchName = parts[2];

        String scClass = superClean(className);
        String scBatch = superClean(batchName);

        // Nama kelas tampilan (pengganti istilah "Rombel"). Diambil dari
        // classes.class_name; kalau kosong pakai gabungan jenjang + rombel.
        String displayClassName = '';
        for (final c in classesData) {
          if (superClean(c['name'] ?? c['class']) == scClass &&
              superClean(c['rombel']) == superClean(rombelName) &&
              superClean(c['batch']) == scBatch) {
            displayClassName = (c['class_name'] ?? '').toString().trim();
            break;
          }
        }
        if (displayClassName.isEmpty) {
          displayClassName = '$className $rombelName'.trim();
        }

        // Cari Wali Kelas.
        // Prioritas 1: match Kelas + Nama Kelas (rombel) + Angkatan (paling akurat).
        // Prioritas 2 (fallback): Kelas + Angkatan saja — kalau guru belum
        //   diisi rombel-nya, supaya wali tetap ketemu.
        String scRombel = superClean(rombelName);
        List<dynamic> matchingTeachers = teachersData.where((t) {
          if (t['wali_kelas'] == null) return false;
          return superClean(t['wali_kelas']) == scClass &&
                 superClean(t['angkatan_wali']) == scBatch &&
                 scRombel.isNotEmpty &&
                 superClean(t['rombel_wali']) == scRombel;
        }).toList();
        if (matchingTeachers.isEmpty) {
          matchingTeachers = teachersData.where((t) {
            if (t['wali_kelas'] == null) return false;
            return superClean(t['wali_kelas']) == scClass &&
                   superClean(t['angkatan_wali']) == scBatch;
          }).toList();
        }

        // Hilangkan duplikat ID jika ada
        final uniqueIds = <dynamic>{};
        matchingTeachers = matchingTeachers.where((t) => uniqueIds.add(t['id'])).toList();

        if (matchingTeachers.isNotEmpty) {
          // Fallback Rombel: Ambil info rombel dari guru pertama yang punya data
          if (rombelName == '-' || rombelName.trim().isEmpty) {
            final withRombel = matchingTeachers.firstWhere((t) => superClean(t['rombel_wali']).isNotEmpty, orElse: () => null);
            if (withRombel != null) rombelName = withRombel['rombel_wali'].toString();
          }
        }

        // Hitung status kelas
        bool allLulus = students.isNotEmpty && students.every((s) => s['status']?.toString().toLowerCase() == 'lulus');
        String displayStatus = allLulus ? 'Lulus' : 'Aktif';

        // Cari id kelas di tabel `classes` (untuk tombol Edit/Hapus).
        // Cocokkan nama+rombel+angkatan dengan toleransi (abaikan spasi/kapital).
        String? classId;
        for (final c in classesData) {
          final cn = superClean(c['name'] ?? c['class']);
          final cr = superClean(c['rombel']);
          final cb = superClean(c['batch']);
          if (cn == scClass && cr == superClean(rombelName) && cb == scBatch) {
            classId = c['id']?.toString();
            break;
          }
        }

        processedData.add({
          'id': classId,
          'no': idx++,
          'tingkat': _deriveTingkat(className),
          'kelas': className,
          'nama_kelas': displayClassName,
          'rombel': rombelName,
          'angkatan': batchName,
          'wali': (() {
            final fromRel = classId != null ? waliByClass[classId] : null;
            if (fromRel != null && fromRel.isNotEmpty) return fromRel.join(' & ');
            return matchingTeachers.isEmpty
                ? '-'
                : matchingTeachers.map((t) => t['name']).join(' & ');
          })(),
          'wali_list': (() {
            final fromRel = classId != null ? waliByClass[classId] : null;
            if (fromRel != null && fromRel.isNotEmpty) {
              return fromRel.map((n) => {'name': n}).toList();
            }
            return matchingTeachers;
          })(),
          'role': matchingTeachers.isEmpty ? 'Guru Kelas' : matchingTeachers.first['role'],
          'siswa': students.length,
          'laki': students.where((s) => s['gender'] == 'L').length,
          'perempuan': students.where((s) => s['gender'] == 'P').length,
          'status': displayStatus,
        });
      }

      // Urutkan biar rapi
      processedData.sort((a, b) => a['kelas'].compareTo(b['kelas']));

      // Tambahkan kelas dari tabel `classes` yang BELUM punya siswa, supaya
      // kelas yang baru dibuat (via Tambah Kelas) tetap tampil di daftar.
      final Set<String> existingKeys = processedData
          .map((e) => "${superClean(e['kelas'])}|${superClean(e['rombel'])}|${superClean(e['angkatan'])}")
          .toSet();
      for (final c in classesData) {
        final cn = (c['name'] ?? c['class'] ?? '').toString().trim();
        if (cn.isEmpty) continue;
        final cr = (c['rombel'] ?? '').toString().trim();
        final cb = (c['batch'] ?? '').toString().trim();
        final key = "${superClean(cn)}|${superClean(cr)}|${superClean(cb)}";
        if (existingKeys.contains(key)) continue; // sudah ada dari grouping siswa
        existingKeys.add(key);

        final scClass2 = superClean(cn);
        final scBatch2 = superClean(cb);
        List<dynamic> matchingTeachers2 = teachersData.where((t) {
          if (t['wali_kelas'] == null) return false;
          return superClean(t['wali_kelas']) == scClass2 && superClean(t['angkatan_wali']) == scBatch2;
        }).toList();
        final uniqueIds2 = <dynamic>{};
        matchingTeachers2 = matchingTeachers2.where((t) => uniqueIds2.add(t['id'])).toList();

        processedData.add({
          'id': c['id']?.toString(),
          'no': idx++,
          'tingkat': _deriveTingkat(cn),
          'kelas': cn,
          'nama_kelas': (c['class_name'] ?? '').toString().trim().isNotEmpty
              ? c['class_name'].toString().trim()
              : '$cn $cr'.trim(),
          'rombel': cr.isEmpty ? '-' : cr,
          'angkatan': cb.isEmpty ? '-' : cb,
          'wali': (() {
            final fromRel = waliByClass[c['id']?.toString()];
            if (fromRel != null && fromRel.isNotEmpty) return fromRel.join(' & ');
            return matchingTeachers2.isEmpty
                ? '-'
                : matchingTeachers2.map((t) => t['name']).join(' & ');
          })(),
          'wali_list': matchingTeachers2,
          'role': matchingTeachers2.isEmpty ? 'Guru Kelas' : matchingTeachers2.first['role'],
          'siswa': 0,
          'laki': 0,
          'perempuan': 0,
          'status': 'Aktif',
        });
      }

      processedData.sort((a, b) {
        final c = a['kelas'].toString().compareTo(b['kelas'].toString());
        if (c != 0) return c;
        return a['rombel'].toString().compareTo(b['rombel'].toString());
      });

      setState(() {
        _allData = processedData;
        _batches = ['Angkatan', ...processedData.map((e) => e['angkatan'].toString()).toSet().toList()..sort()];
        _classesList = ['Kelas', ...processedData.map((e) => e['kelas'].toString()).toSet().toList()..sort()];
        _rombelList = [
          'Nama Kelas',
          ...processedData
              .map((e) => (e['nama_kelas'] ?? e['rombel']).toString())
              .where((s) => s.isNotEmpty && s != '-')
              .toSet()
              .toList()
            ..sort(),
        ];
        _applyFilters();
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error fetching class data: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  String _deriveTingkat(String className) {
    if (className.toUpperCase().contains('TK A') || className.toUpperCase().contains('KELOMPOK A')) {
      return 'A (4-5 Th)';
    } else if (className.toUpperCase().contains('TK B') || className.toUpperCase().contains('KELOMPOK B')) {
      return 'B (5-6 Th)';
    }
    return 'TK (3-4 Th)';
  }

  void _applyFilters() {
    setState(() {
      _filteredData = _allData.where((item) {
        final matchesSearch = item['kelas'].toLowerCase().contains(_searchController.text.toLowerCase()) || 
                             (item['nama_kelas'] ?? item['rombel']).toString().toLowerCase().contains(_searchController.text.toLowerCase()) ||
                             item['angkatan'].toLowerCase().contains(_searchController.text.toLowerCase()) ||
                             item['wali'].toLowerCase().contains(_searchController.text.toLowerCase());
        final matchesBatch = _selectedBatch == 'Angkatan' || item['angkatan'] == _selectedBatch;
        final matchesClass = _selectedClass == 'Kelas' || item['kelas'] == _selectedClass;
        final matchesRombel = _selectedRombel == 'Nama Kelas' ||
            (item['nama_kelas'] ?? item['rombel']) == _selectedRombel;
        final matchesStatus = _selectedStatus == 'Semua Status' || item['status'] == _selectedStatus;

        return matchesSearch && matchesBatch && matchesClass && matchesRombel && matchesStatus;
      }).toList();
    });
  }

  void _resetFilters() {
    setState(() {
      _searchController.clear();
      _selectedBatch = 'Angkatan';
      _selectedClass = 'Kelas';
      _selectedRombel = 'Nama Kelas';
      _selectedStatus = 'Semua Status';
      _applyFilters();
    });
  }

  void _showClassDetails(Map<String, dynamic> item) {
    if (widget.isEmbedded && widget.onNavigate != null) {
      widget.onNavigate!(17, classData: item);
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => DetailKelasPage(
            classData: item,
            userRole: widget.userRole,
            studentNis: widget.studentNis,
          ),
        ),
      );
    }
  }

  /// Buka form tambah/edit kelas. Setelah tersimpan, daftar dimuat ulang.
  Future<void> _openTambahKelas([Map<String, dynamic>? classData]) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TambahKelasPage(classData: classData)),
    );
    if (result == true && mounted) _fetchData();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,
      body: _loading 
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
        onRefresh: _fetchData,
        color: primaryTeal,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(AppStrings.t('data_kelas'), style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: textDark)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.paleBlue,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_filteredData.length} dari ${_allData.length} data',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.paleBlueText),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Tombol Tambah Kelas — hanya untuk staf (bukan siswa).
              if (widget.userRole != 'User')
                Align(
                  alignment: Alignment.centerRight,
                  child: ElevatedButton.icon(
                    onPressed: () => _openTambahKelas(),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(AppStrings.tr('Tambah Kelas'), style: TextStyle(fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryTeal,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              _buildFilterBar(),
              const SizedBox(height: 24),
              _buildClassGrid(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.all(20),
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
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    // Latar transparan: container luar yang menyediakan warna.
                    // Tanpa ini tema global (filled: true) menambah lapisan abu di dalamnya.
                    filled: false,
                    hintText: AppStrings.tr('Cari kelas, nama kelas, angkatan atau wali...'),
                    hintStyle: TextStyle(fontSize: 13, color: textMuted),
                    prefixIcon: Icon(Icons.search_rounded, color: textMuted, size: 20),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.borderColor)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.borderColor)),
                    // Border fokus disamakan dengan border biasa supaya tidak
                    // berubah tebal/ungu saat diklik (beda dari dropdown sebelah).
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.borderColor)),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Tombol buka/tutup dropdown filter. Default tertutup supaya
              // daftar kelas langsung terlihat; filter dibuka saat diperlukan.
              _outlinedIconBtn(
                _showFilters
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                _isMobile ? '' : (_showFilters ? 'Tutup Filter' : 'Buka Filter'),
                onTap: () => setState(() => _showFilters = !_showFilters),
              ),
            ],
          ),
          if (_showFilters) ...[
          const SizedBox(height: 16),
          _isMobile 
          ? Column(
              children: [
                Row(
                  children: [
                    Expanded(child: _filterDropdown(_selectedBatch, _batches, (val) => setState(() { _selectedBatch = val!; _applyFilters(); }))),
                    const SizedBox(width: 12),
                    Expanded(child: _filterDropdown(_selectedClass, _classesList, (val) => setState(() { _selectedClass = val!; _applyFilters(); }))),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: _filterDropdown(_selectedRombel, _rombelList, (val) => setState(() { _selectedRombel = val!; _applyFilters(); }))),
                    const SizedBox(width: 12),
                    Expanded(child: _filterDropdown(_selectedStatus, _statusList, (val) => setState(() { _selectedStatus = val!; _applyFilters(); }))),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: _outlinedIconBtn(Icons.refresh_rounded, 'Reset', onTap: _resetFilters),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: _filterDropdown(_selectedBatch, _batches, (val) => setState(() { _selectedBatch = val!; _applyFilters(); }))),
                const SizedBox(width: 12),
                Expanded(child: _filterDropdown(_selectedClass, _classesList, (val) => setState(() { _selectedClass = val!; _applyFilters(); }))),
                const SizedBox(width: 12),
                Expanded(child: _filterDropdown(_selectedRombel, _rombelList, (val) => setState(() { _selectedRombel = val!; _applyFilters(); }))),
                const SizedBox(width: 12),
                Expanded(child: _filterDropdown(_selectedStatus, _statusList, (val) => setState(() { _selectedStatus = val!; _applyFilters(); }))),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _filterDropdown(String value, List<String> items, Function(String?) onChanged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      height: 42,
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
          value: value,
          isExpanded: true,
          icon: Icon(Icons.arrow_drop_down_rounded, color: textMuted),
          style: TextStyle(fontSize: 12, color: textDark, fontWeight: FontWeight.w500),
          items: items.map((String item) {
            return DropdownMenuItem<String>(value: item, child: Text(item, maxLines: 1, overflow: TextOverflow.ellipsis));
          }).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _outlinedIconBtn(IconData icon, String label, {VoidCallback? onTap}) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: textDark,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: AppColors.borderColor),
      ),
    );
  }

  Widget _buildClassGrid() {
    if (!_isMobile && _filteredData.isNotEmpty) {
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
            for (final item in _filteredData) _buildClassRow(item),
          ],
        ),
      );
    }
    if (_filteredData.isEmpty) {
      return Center(
        child: Column(
          children: [
            const SizedBox(height: 40),
            Icon(Icons.groups_rounded, size: 64, color: textMuted),
            const SizedBox(height: 16),
            Text(AppStrings.t('belum_ada_kelas'), style: TextStyle(color: textSecondary, fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            Text('Data akan muncul otomatis setelah Anda\nmenambahkan data siswa.', 
              textAlign: TextAlign.center,
              style: TextStyle(color: textMuted, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _isMobile ? 1 : 3,
        mainAxisExtent: _isMobile ? 236 : 236,
        crossAxisSpacing: 20,
        mainAxisSpacing: 20,
      ),
      itemCount: _filteredData.length,
      itemBuilder: (context, index) => _buildClassCard(_filteredData[index]),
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
          _tableCell('KELAS', 4, bold: true, color: textMuted),
          _tableCell('NAMA KELAS', 2, bold: true, color: textMuted),
          _tableCell('ANGKATAN', 2, bold: true, color: textMuted),
          _tableCell('WALI KELAS', 3, bold: true, color: textMuted),
          _tableCell('SISWA', 2, bold: true, color: textMuted),
          _tableCell('STATUS', 2, bold: true, color: textMuted),
          Expanded(
            flex: 1,
            child: Text(
              '',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textMuted, letterSpacing: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClassRow(Map<String, dynamic> item) {
    final bool hasWali = item['wali_list'] != null && (item['wali_list'] as List).isNotEmpty;
    return Material(
      color: AppColors.cardWhite,
      child: InkWell(
        onTap: () => _showClassDetails(item),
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
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: primaryTeal.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.meeting_room_rounded, color: primaryTeal, size: 16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['kelas'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textDark),
                          ),
                          Text(
                            item['tingkat'],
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
              _tableCell('${item['nama_kelas'] ?? item['rombel']}', 2),
              _tableCell('${item['angkatan']}', 2),
              Expanded(
                flex: 3,
                child: InkWell(
                  onTap: hasWali ? () => _openWali(item) : null,
                  borderRadius: BorderRadius.circular(8),
                  child: Text(
                    '${item['wali']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: hasWali ? primaryTeal : textMuted,
                    ),
                  ),
                ),
              ),
              _tableCell('${item['siswa']} siswa', 2),
              Expanded(flex: 2, child: _statusBadge(item['status'])),
              Expanded(
                flex: 1,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: (widget.userRole != 'User' && item['id'] != null)
                      ? _classMenuButton(item)
                      : Icon(Icons.chevron_right_rounded, color: textMuted, size: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Menu titik-tiga (Edit / Hapus) untuk satu kelas.
  Widget _classMenuButton(Map<String, dynamic> item) {
    return SizedBox(
      width: 32,
      height: 32,
      child: PopupMenuButton<String>(
        padding: EdgeInsets.zero,
        iconSize: 18,
        icon: Icon(Icons.more_vert_rounded, color: textMuted),
        tooltip: 'Aksi',
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        onSelected: (val) {
          if (val == 'edit') {
            _openTambahKelas(item);
          } else if (val == 'hapus') {
            _confirmDeleteClass(item);
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'edit',
            child: Row(children: [
              Icon(Icons.edit_outlined, size: 18, color: textDark),
              const SizedBox(width: 10),
              Text(AppStrings.tr('Edit Kelas')),
            ]),
          ),
          PopupMenuItem(
            value: 'hapus',
            child: Row(children: [
              Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.errorRed),
              const SizedBox(width: 10),
              Text(AppStrings.tr('Hapus Kelas'), style: TextStyle(color: AppColors.errorRed)),
            ]),
          ),
        ],
      ),
    );
  }

  /// Konfirmasi lalu hapus kelas (dan lepas wali kelasnya).
  Future<void> _confirmDeleteClass(Map<String, dynamic> item) async {
    // Lapis kedua: siswa ('User') tak boleh menghapus kelas (backend juga 403).
    if (widget.userRole == 'User') return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(AppStrings.tr('Hapus Kelas'), style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Yakin ingin menghapus kelas "${item['kelas']} ${item['rombel']} ${item['angkatan']}"?\n\nData siswa di dalamnya tidak ikut terhapus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(AppStrings.tr('Batal'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.errorRed),
            child: Text(AppStrings.tr('Hapus'), style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      // Lepas wali kelas yang menempel ke kelas ini dulu.
      final cls = item['kelas'];
      final rombel = item['rombel'];
      final batch = item['angkatan'];
      try {
        final teachers = await apiService.getTable('teachers');
        for (final t in teachers) {
          if (t['wali_kelas'] == cls && t['rombel_wali'] == rombel && t['angkatan_wali'] == batch) {
            await apiService.update('teachers', t['id'].toString(), {
              'wali_kelas': null, 'rombel_wali': null, 'angkatan_wali': null
            });
          }
        }
      } catch (_) {}

      await apiService.delete('classes', item['id'].toString());
      if (mounted) {
        NotificationHelper.show(context, 'Kelas berhasil dihapus');
        _fetchData();
      }
    } catch (e) {
      if (mounted) NotificationHelper.show(context, 'Gagal menghapus kelas: $e', isError: true);
    }
  }

  void _openWali(Map<String, dynamic> item) {
    final list = (item['wali_list'] ?? []) as List;
    if (list.isEmpty) return;
    if (list.length == 1) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DetailGuruPage(teacher: list.first, userRole: widget.userRole)));
    } else {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(AppStrings.tr('Pilih Wali Kelas'), style: TextStyle(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: list.map((t) => ListTile(
              leading: CircleAvatar(
                backgroundColor: primaryTeal.withValues(alpha: 0.1),
                child: Text(t['name'][0], style: TextStyle(color: primaryTeal, fontWeight: FontWeight.bold)),
              ),
              title: Text(t['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(t['role'] ?? 'Guru Kelas'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (_) => DetailGuruPage(teacher: t, userRole: widget.userRole)));
              },
            )).toList(),
          ),
        ),
      );
    }
  }

  Widget _buildClassCard(Map<String, dynamic> item) {
    bool isLulus = item['status'].toString().toLowerCase() == 'lulus';
    Color cardAccent = isLulus ? Colors.green : primaryTeal;

    return InkWell(
      onTap: () => _showClassDetails(item),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16), // Reduced from 20
        decoration: BoxDecoration(
          color: isLulus ? AppColors.paleGreen : AppColors.cardWhite,
          borderRadius: BorderRadius.circular(20),
          border: isLulus ? Border.all(color: Colors.green.withValues(alpha: 0.2), width: 1) : null,
          boxShadow: [
            BoxShadow(
              color: isLulus ? Colors.green.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03), 
              blurRadius: 12, 
              offset: const Offset(0, 4)
            )
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(8), // Reduced padding
                  decoration: BoxDecoration(
                    color: cardAccent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.meeting_room_rounded, color: cardAccent, size: 20), // Reduced icon size
                ),
                Row(
                  children: [
                    _statusBadge(item['status']),
                    if (widget.userRole != 'User' && item['id'] != null) ...[
                      const SizedBox(width: 4),
                      _classMenuButton(item),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12), // Reduced spacing
            Text(
              item['kelas'],
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textDark), // Reduced font size
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8), // Reduced spacing
            // Detail Info with Icons
            _cardInfoRow(Icons.groups_3_rounded, 'Nama Kelas',
                '${item['nama_kelas'] ?? item['rombel']}', const Color(0xFF0EA5E9)),
            const SizedBox(height: 6),
            _cardInfoRow(Icons.calendar_today_rounded, 'Angkatan', item['angkatan'], const Color(0xFFF59E0B)),
            const SizedBox(height: 6),
            InkWell(
              onTap: item['wali_list'] != null && (item['wali_list'] as List).isNotEmpty ? () => _openWali(item) : null,
              borderRadius: BorderRadius.circular(4),
              child: _cardInfoRow(Icons.person_rounded, 'Wali', item['wali'], primaryTeal),
            ),
            const Spacer(),
            Divider(color: AppColors.textMuted, height: 1),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.people_rounded, size: 14, color: cardAccent),
                const SizedBox(width: 6),
                Text('${item['siswa']} Siswa', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: cardAccent)),
                const Spacer(),
                Icon(Icons.arrow_forward_rounded, size: 14, color: textMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardInfoRow(IconData icon, String label, String value, Color color) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 12, color: color),
        ),
        const SizedBox(width: 8),
        Text('$label: ', style: TextStyle(fontSize: 11, color: textSecondary)),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textDark),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _statusBadge(String status) {
    bool isActive = status.toLowerCase() == 'aktif';
    bool isLulus = status.toLowerCase() == 'lulus';
    
    Color bgColor = AppColors.surfaceGray;
    Color textColor = textSecondary;

    if (isActive) {
      bgColor = AppColors.paleGreen;
      textColor = AppColors.paleGreenText;
    } else if (isLulus) {
      bgColor = AppColors.paleGreen;
      textColor = AppColors.paleGreenText;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor, 
        borderRadius: BorderRadius.circular(999)
      ),
      child: Text(
        status, 
        style: TextStyle(
          color: textColor,
          fontSize: 11, 
          fontWeight: FontWeight.bold
        )
      ),
    );
  }
}