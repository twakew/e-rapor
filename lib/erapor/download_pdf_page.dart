import 'dart:async';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/file_save_service.dart';
import '../services/api_service.dart';
import '../utils/academic_normalize.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../widgets/date_picker_theme.dart';
import 'package:pdf/widgets.dart' as pw;
import 'detail_rapor_page.dart';
import '../utils/rapor_pdf_generator.dart';
import '../widgets/profile_photo_avatar.dart';

class DownloadPdfPage extends StatefulWidget {
  final String? studentNis;
  final String? userRole;
  const DownloadPdfPage({super.key, this.studentNis, this.userRole});

  @override
  State<DownloadPdfPage> createState() => _DownloadPdfPageState();
}

class _DownloadPdfPageState extends State<DownloadPdfPage> with LocaleAwareState {
  final apiService = ApiService();
  Timer? _refreshTimer;
  bool _isLoading = true;
  int _selectedSemester = 1;
  Map<String, dynamic> _groupedHistory = {};
  final Set<String> _selectedIds = {};
  bool _isSelectionMode = false;

  // Filter for Batch Download
  String _dlBatch = 'Semua';
  String _dlClass = 'Semua';
  String _dlRombel = 'Semua';

  // Filter for Publishing
  String _pbBatch = 'Semua';
  String _pbClass = 'Semua';
  String _pbRombel = 'Semua';
  int _pbSemester = 1;
  // Tanggal pembagian rapor — TERPISAH dari tanggal yang tercetak di kertas
  // rapor (report_date). Dipakai sebagai published_at saat guru membagikan.
  DateTime _pbPublishDate = DateTime.now();

  static const List<String> _monthNames = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];
  String _getMonthName(int m) => (m >= 1 && m <= 12) ? _monthNames[m - 1] : '';

  // Modern Color Palette
  Color get primaryTeal => AppColors.isDark ? AppColors.brand : AppColors.primary;
  // Halaman ini selalu dirender di dalam AuroraBackground dashboard —
  // transparan di dark mode agar aurora tembus.
  Color get bgColor => AppColors.pageSurface;

  @override
  void initState() {
    super.initState();
    _fetchHistory();
    _initRealtime();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _initRealtime() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) => _fetchHistory(showLoading: false));
  }

  Future<void> _fetchHistory({bool showLoading = true}) async {
    try {
      if (!mounted) return;
      if (showLoading) setState(() => _isLoading = true);

      List<dynamic> response;
      if (widget.userRole == 'User' && widget.studentNis != null) {
        // Siswa: rapor published milik sendiri via RPC (direct select
        // assessments ditolak RLS utk non-staff). RPC flat -> adaptor.
        final rows = await apiService.callRpc('get_my_rapor',
            params: {'p_nis': widget.studentNis!.trim()});
        response = ((rows as List?) ?? [])
            .where((a) => _selectedSemester == 1
                ? ((a['semester'] ?? 1) == 1)
                : (a['semester'] == 2))
            .map((a) => {
                  ...a,
                  'students': {
                    'id': a['student_id'],
                    'name': a['student_name'],
                    'nis': a['student_nis'],
                    'class': a['student_class'],
                    'rombel': a['student_rombel'],
                    'batch': a['student_batch'],
                  },
                })
            .toList();
      } else {
        // Fetch assessments and students separately then join manually
        final assessments = await apiService.getTable('assessments');
        final students = await apiService.getTable('students');
        
        final studentMap = { for (var s in students) s['id']: s };
        
        response = assessments.where((a) {
          final sem = a['semester'];
          if (_selectedSemester == 1) return sem == 1 || sem == null;
          return sem == 2;
        }).map((a) {
          return {
            ...a,
            'students': studentMap[a['student_id']]
          };
        }).toList();
      }

      final Map<String, dynamic> grouped = {};
      for (var item in response) {
        var student = item['students'];
        if (student == null) continue;

        if (student is List && student.isNotEmpty) {
          student = student.first;
        }

        final studentId = student['id'].toString();
        if (!grouped.containsKey(studentId)) {
          grouped[studentId] = {
            'student': student,
            'semester': item['semester'] ?? 1,
            'assessments': [],
          };
        }
        grouped[studentId]['assessments'].add(item);
      }

      if (mounted) {
        setState(() {
          _groupedHistory = grouped;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error fetching history: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _isSelectionMode = false;
      } else {
        _selectedIds.add(id);
        _isSelectionMode = true;
      }
    });
  }

  Future<void> _downloadPdfs({List<String>? targetIds}) async {
    // Siswa (role 'User') tidak boleh mengunduh/mencetak rapor. Backend juga
    // menolak; ini lapisan UI agar tidak ada aksi sia-sia.
    if (widget.userRole == 'User') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.tr('Akun siswa tidak memiliki izin mengunduh rapor.'))),
        );
      }
      return;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: primaryTeal),
                const SizedBox(height: 20),
                const Text('Menyiapkan PDF...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text('Mohon tunggu sebentar', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ],
            ),
          ),
        ),
      ),
    );

    try {
    final school = await apiService.getFirstRow('school_data') ?? {};
    final idsToProcess = targetIds ?? _groupedHistory.keys.toList();
    
    // Load icons
    pw.MemoryImage? planetImg, rocketImg, bookImg, heroImg, mosqueImg, quranImg, familyImg, famlyImg;
    try {
      final pB = await rootBundle.load('assets/planet.png');
      planetImg = pw.MemoryImage(pB.buffer.asUint8List());
      final rB = await rootBundle.load('assets/roket.png');
      rocketImg = pw.MemoryImage(rB.buffer.asUint8List());
      final bB = await rootBundle.load('assets/buku.png');
      bookImg = pw.MemoryImage(bB.buffer.asUint8List());
      final hB = await rootBundle.load('assets/pahlawan.png');
      heroImg = pw.MemoryImage(hB.buffer.asUint8List());
      final mB = await rootBundle.load('assets/mesjid.png');
      mosqueImg = pw.MemoryImage(mB.buffer.asUint8List());
      final qB = await rootBundle.load('assets/alquran.png');
      quranImg = pw.MemoryImage(qB.buffer.asUint8List());
      final fB = await rootBundle.load('assets/keluarga.png');
      familyImg = pw.MemoryImage(fB.buffer.asUint8List());
      final fmB = await rootBundle.load('assets/famly.png');
      famlyImg = pw.MemoryImage(fmB.buffer.asUint8List());
    } catch (_) {}

    pw.MemoryImage? logoImage;
      try {
        // Kop rapor: logo kotak navy (assets/kop_logo.png), bukan logo UI.
        final logoBytes = await rootBundle.load('assets/kop_logo.png');
        logoImage = pw.MemoryImage(logoBytes.buffer.asUint8List());
      } catch (_) {}

      // Gambar sampul PDF = emblem sekolah (assets/cover_rapot.png).
      pw.MemoryImage? coverImage;
      try {
        final coverBytes = await rootBundle.load('assets/cover_rapot.png');
        coverImage = pw.MemoryImage(coverBytes.buffer.asUint8List());
      } catch (_) {}

      // --- SATU FILE PDF PER SISWA ---
      // Setiap siswa punya dokumen sendiri (tidak digabung), disimpan sebagai
      // file terpisah agar mudah dibagikan ke orang tua masing-masing.
      int savedCount = 0;
      final List<String> savedFiles = [];
      final List<String> failed = [];

      for (var studentId in idsToProcess) {
        final studentData = _groupedHistory[studentId];
        if (studentData == null) continue;

        final student = studentData['student'] as Map;
        final studentName = (student['name'] ?? 'Siswa').toString();
        final kelas = (student['class'] ?? '').toString();
        final safeName = studentName
            .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
            .trim()
            .replaceAll(RegExp(r'\s+'), '_');

        // Nama wali kelas — bisa lebih dari satu per kelas, semua dikumpulkan
        // supaya tercetak lengkap di blok tanda tangan rapor.
        final List<String> waliNames = [];
        String? className;
        try {
          try {
            final classes = await apiService.getTable('classes');
            for (final c in classes) {
              if (c['name']?.toString() == student['class']?.toString() &&
                  c['rombel']?.toString() == student['rombel']?.toString() &&
                  c['batch']?.toString() == student['batch']?.toString()) {
                className = (c['class_name'] ?? '').toString().trim();
                final cid = c['id']?.toString();
                if (cid != null && cid.isNotEmpty) {
                  final rel = await apiService.getClassTeachers(cid);
                  for (final t in rel) {
                    final n = (t['name'] ?? '').toString().trim();
                    if (n.isNotEmpty) waliNames.add(n);
                  }
                }
                break;
              }
            }
          } catch (_) {}
          if (waliNames.isEmpty) {
            final teachers = await apiService.getTable('teachers');
            for (final t in teachers) {
              if (t['wali_kelas']?.toString() == student['class']?.toString() &&
                  t['rombel_wali']?.toString() == student['rombel']?.toString() &&
                  t['angkatan_wali']?.toString() == student['batch']?.toString()) {
                final n = (t['name'] ?? '').toString().trim();
                if (n.isNotEmpty) waliNames.add(n);
              }
            }
          }
        } catch (_) {}

        // Dokumen BARU untuk tiap siswa.
        final pdf = pw.Document(
          theme: pw.ThemeData.withFont(
            base: pw.Font.times(),
            bold: pw.Font.timesBold(),
            italic: pw.Font.timesItalic(),
            boldItalic: pw.Font.timesBoldItalic(),
          ),
        );

        await RaporPdfGenerator.generateRapor(
          pdf: pdf,
          student: student,
          assessments: studentData['assessments'],
          school: school,
          logoImage: logoImage,
          coverImage: coverImage,
          planetImg: planetImg,
          rocketImg: rocketImg,
          bookImg: bookImg,
          heroImg: heroImg,
          mosqueImg: mosqueImg,
          quranImg: quranImg,
          familyImg: familyImg,
          childrenImg: famlyImg,
          teacherName: waliNames.isEmpty ? null : waliNames.first,
          teacherNames: waliNames,
          className: className,
        );

        final bytes = await pdf.save();
        final fileName = 'Rapor_$safeName${kelas.isNotEmpty ? '_$kelas' : ''}_Semester$_selectedSemester';

        try {
          // Simpan ke folder Download publik (Android) agar mudah ditemukan.
          final path = await FileSaveService.savePdf(
            fileName: fileName,
            bytes: Uint8List.fromList(bytes),
          );
          savedCount++;
          savedFiles.add(path);
          debugPrint('Rapor tersimpan: $path');
        } catch (e) {
          debugPrint('Gagal simpan $studentName: $e');
          failed.add(studentName);
        }
      }

      if (mounted) Navigator.pop(context);

      if (mounted) {
        if (failed.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Berhasil! $savedCount file PDF tersimpan terpisah (1 file per siswa) di folder Download.'),
            backgroundColor: Colors.green.shade700,
            duration: const Duration(seconds: 4),
          ));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('$savedCount file tersimpan, ${failed.length} gagal: ${failed.join(', ')}'),
            backgroundColor: Colors.orange.shade800,
            duration: const Duration(seconds: 4),
          ));
        }
      }

      if (_isSelectionMode && mounted) {
        setState(() {
          _isSelectionMode = false;
          _selectedIds.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final studentIds = _groupedHistory.keys.toList();
    return _isLoading
        ? Center(child: CircularProgressIndicator(color: primaryTeal))
        : Column(
            children: [
              _buildHeaderSection(),
              _buildSemesterFilter(),
              Expanded(
                child: studentIds.isEmpty
                    ? _buildEmptyState()
                    : RefreshIndicator(
                        onRefresh: _fetchHistory,
                        color: primaryTeal,
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          itemCount: studentIds.length,
                          itemBuilder: (context, index) {
                            final studentId = studentIds[index];
                            final studentData = _groupedHistory[studentId];
                            return _buildStudentCard(studentId, studentData);
                          },
                        ),
                      ),
              ),
            ],
          );
  }

  Widget _buildHeaderSection() {
    final studentIds = _groupedHistory.keys.toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _isSelectionMode
              ? Flexible(child: Text('${_selectedIds.length} Terpilih', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: primaryTeal, fontWeight: FontWeight.bold, fontSize: 20)))
              : Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(widget.userRole == 'User' ? 'Nilai Rapor Saya' : 'Download Nilai', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppColors.textDark, fontWeight: FontWeight.bold, fontSize: 20)),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.paleBlue,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('${studentIds.length} siswa', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.paleBlueText)),
                      ),
                    ],
                  ),
                ),
          if (_isSelectionMode)
            IconButton(
              onPressed: () => _downloadPdfs(targetIds: _selectedIds.toList()),
              icon: Icon(Icons.file_download_outlined, color: primaryTeal, size: 28),
              tooltip: 'Download Terpilih',
            )
          else if (studentIds.isNotEmpty)
            Row(
              children: [
                if (widget.userRole != 'User') ...[
                  IconButton(
                    onPressed: _showPublishSheet,
                    icon: Icon(Icons.send_rounded, color: primaryTeal, size: 24),
                    tooltip: AppStrings.tr('Kirim ke Akun User'),
                  ),
                  IconButton(
                    onPressed: _showDownloadFilterSheet,
                    icon: Icon(Icons.download_for_offline_outlined, color: primaryTeal, size: 28),
                    tooltip: AppStrings.tr('Download Semua'),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  void _showPublishSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final allStudents = _groupedHistory.values.map((v) => v['student'] as Map<String, dynamic>).toList();
          
          // Angkatan unik ternormalisasi ("2025/2026" == "2025").
          final pbBatchMap = <String, String>{};
          for (final s in allStudents) {
            final k = normBatch(s['batch']);
            if (k.isNotEmpty) pbBatchMap.putIfAbsent(k, () => k);
          }
          final batches = ['Semua', ...pbBatchMap.values.toList()..sort()];

          final tempForClass = allStudents
              .where((s) => _pbBatch == 'Semua' || sameBatch(s['batch'], _pbBatch))
              .toList();
          // Kelas unik ternormalisasi ("TK A" == "TKA").
          final pbClassMap = <String, String>{};
          for (final s in tempForClass) {
            final k = normClass(s['class']);
            if (k.isNotEmpty) pbClassMap.putIfAbsent(k, () => k);
          }
          final classes = ['Semua', ...pbClassMap.values.toList()..sort()];
          if (!classes.contains(_pbClass)) _pbClass = 'Semua';

          final tempForRombel = tempForClass
              .where((s) => _pbClass == 'Semua' || sameClass(s['class'], _pbClass))
              .toList();
          final pbRombelMap = <String, String>{};
          for (final s in tempForRombel) {
            final raw = (s['rombel'] ?? '').toString().trim();
            final k = normClass(raw);
            if (k.isNotEmpty) pbRombelMap.putIfAbsent(k, () => raw);
          }
          final rombels = ['Semua', ...pbRombelMap.values.toList()..sort()];
          if (!rombels.contains(_pbRombel)) _pbRombel = 'Semua';

          return Container(
            decoration: BoxDecoration(
              color: AppColors.cardWhite,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.borderColor, borderRadius: BorderRadius.circular(12)))),
                const SizedBox(height: 24),
                Text(AppStrings.tr('Kirim Rapor ke User'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: primaryTeal)),
                const SizedBox(height: 8),
                Text(AppStrings.tr('Rapor yang dikirim akan dapat dilihat oleh Siswa/Orang Tua.'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                const SizedBox(height: 24),

                _dlLabel('Angkatan'),
                _dlDropdown(batches, _pbBatch, (v) => setSheetState(() => _pbBatch = v!)),
                
                const SizedBox(height: 16),
                _dlLabel('Kelas'),
                _dlDropdown(classes, _pbClass, (v) => setSheetState(() => _pbClass = v!)),
                
                const SizedBox(height: 16),
                _dlLabel('Nama Kelas'),
                _dlDropdown(rombels, _pbRombel, (v) => setSheetState(() => _pbRombel = v!)),

                const SizedBox(height: 16),
                _dlLabel('Semester'),
                _dlDropdown(['1', '2'], _pbSemester.toString(), (v) => setSheetState(() => _pbSemester = int.tryParse(v ?? '') ?? _pbSemester)),

                const SizedBox(height: 16),
                _dlLabel('Tanggal Pembagian Rapor'),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _pbPublishDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                      // Tema kalender adaptif (terang/gelap) — lihat
                      // date_picker_theme.dart. Dulu dipaksa ColorScheme.light()
                      // sehingga di mode gelap tanggal tidak terbaca.
                      builder: datePickerThemeBuilder(accent: primaryTeal),
                    );
                    if (picked != null) {
                      setSheetState(() => _pbPublishDate = picked);
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    decoration: BoxDecoration(
                      color: AppColors.backgroundColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.borderColor),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.calendar_month_rounded, size: 18, color: primaryTeal),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${_pbPublishDate.day} ${_getMonthName(_pbPublishDate.month)} ${_pbPublishDate.year}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textDark,
                            ),
                          ),
                        ),
                        Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: AppColors.textMuted),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${AppStrings.tr('Tanggal ini hanya menandai kapan rapor dibagikan ke akun siswa. ')}Tanggal di kertas rapor tidak ikut berubah.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),

                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      await _publishReports();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryTeal,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      elevation: 0,
                    ),
                    child: Text(AppStrings.tr('PUBLIKASIKAN RAPOR'), style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _publishReports() async {
    setState(() => _isLoading = true);
    try {
      // 1. Kumpulkan student_id yang sesuai filter (angkatan/kelas/rombel).
      final filteredIds = _groupedHistory.entries
        .where((e) {
          final s = e.value['student'];
          final matchesBatch =
              _pbBatch == 'Semua' || sameBatch(s['batch'], _pbBatch);
          final matchesClass =
              _pbClass == 'Semua' || sameClass(s['class'], _pbClass);
          final matchesRombel =
              _pbRombel == 'Semua' || sameClass(s['rombel'], _pbRombel);
          return matchesBatch && matchesClass && matchesRombel;
        })
        .map((e) => e.key)
        .toList();

      if (filteredIds.isEmpty) {
        throw 'Tidak ada siswa yang sesuai filter.';
      }

      // 2. Panggil RPC publish_rapor: menandai is_published=true + mengisi
      //    published_at (tanggal pembagian yang dipilih guru, BUKAN report_date),
      //    lalu mengirim notifikasi ke perangkat siswa.
      final res = await apiService.callRpc('publish_rapor', params: {
        'p_student_ids': filteredIds,
        'p_semester': _pbSemester,
        'p_published_at': _pbPublishDate.toIso8601String(),
      });

      final published = (res is Map ? res['published'] : null) ?? filteredIds.length;
      final notified = (res is Map ? res['notified'] : null) ?? 0;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${AppStrings.tr('Rapor dibagikan ke akun siswa ✨ ')}($published nilai dipublikasikan${notified > 0 ? ', $notified notifikasi terkirim' : ''})',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
      _fetchHistory();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showDownloadFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final allStudents = _groupedHistory.values.map((v) => v['student'] as Map<String, dynamic>).toList();
          
          // 1. Angkatan unik ternormalisasi ("2025/2026" == "2025").
          final dlBatchMap = <String, String>{};
          for (final s in allStudents) {
            final k = normBatch(s['batch']);
            if (k.isNotEmpty) dlBatchMap.putIfAbsent(k, () => k);
          }
          final batches = ['Semua', ...dlBatchMap.values.toList()..sort()];

          // 2. Filter for Class choices
          final tempForClass = allStudents
              .where((s) => _dlBatch == 'Semua' || sameBatch(s['batch'], _dlBatch))
              .toList();
          // Kelas unik ternormalisasi ("TK A" == "TKA").
          final dlClassMap = <String, String>{};
          for (final s in tempForClass) {
            final k = normClass(s['class']);
            if (k.isNotEmpty) dlClassMap.putIfAbsent(k, () => k);
          }
          final classes = ['Semua', ...dlClassMap.values.toList()..sort()];
          if (!classes.contains(_dlClass)) _dlClass = 'Semua';

          // 3. Filter for Rombel choices
          final tempForRombel = tempForClass
              .where((s) => _dlClass == 'Semua' || sameClass(s['class'], _dlClass))
              .toList();
          final dlRombelMap = <String, String>{};
          for (final s in tempForRombel) {
            final raw = (s['rombel'] ?? '').toString().trim();
            final k = normClass(raw);
            if (k.isNotEmpty) dlRombelMap.putIfAbsent(k, () => raw);
          }
          final rombels = ['Semua', ...dlRombelMap.values.toList()..sort()];
          if (!rombels.contains(_dlRombel)) _dlRombel = 'Semua';

          // Final count based on filters — pakai perbandingan ternormalisasi,
          // kalau tidak jumlah rapor yang dicetak bisa lebih sedikit dari
          // yang seharusnya (siswa "TK A" tidak terhitung saat pilih "TKA").
          final filteredCount = tempForRombel
              .where((s) => _dlRombel == 'Semua' || sameClass(s['rombel'], _dlRombel))
              .length;

          return Container(
            decoration: BoxDecoration(
              color: AppColors.cardWhite,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.borderColor, borderRadius: BorderRadius.circular(12)))),
                const SizedBox(height: 24),
                Text(AppStrings.tr('Pilih Kelompok Download'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: primaryTeal)),
                const SizedBox(height: 8),
                Text(AppStrings.tr('Download semua PDF rapor berdasarkan filter di bawah ini.'), style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                const SizedBox(height: 24),

                _dlLabel('Angkatan'),
                _dlDropdown(batches, _dlBatch, (v) => setSheetState(() => _dlBatch = v!)),
                
                const SizedBox(height: 16),
                _dlLabel('Kelas'),
                _dlDropdown(classes, _dlClass, (v) => setSheetState(() => _dlClass = v!)),
                
                const SizedBox(height: 16),
                _dlLabel('Nama Kelas'),
                _dlDropdown(rombels, _dlRombel, (v) => setSheetState(() => _dlRombel = v!)),
                
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: filteredCount == 0 ? null : () {
                      Navigator.pop(context);
                      final targetIds = _groupedHistory.entries
                        .where((e) {
                          final s = e.value['student'];
                          final matchesBatch =
                              _dlBatch == 'Semua' || sameBatch(s['batch'], _dlBatch);
                          final matchesClass =
                              _dlClass == 'Semua' || sameClass(s['class'], _dlClass);
                          final matchesRombel =
                              _dlRombel == 'Semua' || sameClass(s['rombel'], _dlRombel);
                          return matchesBatch && matchesClass && matchesRombel;
                        })
                        .map((e) => e.key)
                        .toList();
                      _downloadPdfs(targetIds: targetIds);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryTeal,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      elevation: 0,
                    ),
                    child: Text('DOWNLOAD $filteredCount PDF (1 FILE / SISWA)', style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5, fontSize: 13)),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _dlLabel(String text) => Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(text, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textDark)));

  Widget _dlDropdown(List<String> items, String value, ValueChanged<String?> onChanged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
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
          items: items.map((s) => DropdownMenuItem(value: s, child: Text(s == 'Semua' ? 'Semua $s' : s, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)))).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildSemesterFilter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        children: [
          Expanded(child: _filterButton(1, 'Semester 1')),
          const SizedBox(width: 12),
          Expanded(child: _filterButton(2, 'Semester 2')),
        ],
      ),
    );
  }

  Widget _filterButton(int semester, String label) {
    bool isSelected = _selectedSemester == semester;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedSemester = semester;
          _selectedIds.clear();
          _isSelectionMode = false;
        });
        _fetchHistory();
      },
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: isSelected ? primaryTeal : AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : AppColors.textMuted,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStudentCard(String studentId, dynamic studentData) {
    final student = studentData['student'];
    final assessments = studentData['assessments'] as List;
    final bool isSelected = _selectedIds.contains(studentId);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppColors.cardShadow,
        border: isSelected ? Border.all(color: primaryTeal, width: 2) : Border.all(color: AppColors.borderColor),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: isSelected
              ? CircleAvatar(
                  backgroundColor: primaryTeal,
                  child: const Icon(Icons.check, color: Colors.white),
                )
              : MiniAvatar(
                  photoUrl: student['photo_url']?.toString(),
                  name: student['name']?.toString(),
                  radius: 20,
                  background: primaryTeal.withValues(alpha: 0.1),
                  foreground: primaryTeal,
                ),
          title: Text(
            student['name'] ?? 'Tanpa Nama', 
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)
          ),
          subtitle: Text(
            'Kelas: ${student['class'] ?? '-'} | ${assessments.length} Penilaian',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          trailing: _isSelectionMode 
              ? null 
              : Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.textMuted),
          onLongPress: () {
            if (widget.userRole != 'User') _toggleSelection(studentId);
          },
          onTap: () {
            if (_isSelectionMode) {
              _toggleSelection(studentId);
            } else {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => DetailRaporPage(
                    student: student,
                    assessments: assessments,
                    semester: _selectedSemester,
                    userRole: widget.userRole,
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: primaryTeal.withValues(alpha: 0.05),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.description_outlined, size: 64, color: primaryTeal.withValues(alpha: 0.2)),
          ),
          const SizedBox(height: 24),
          Text(
            widget.userRole == 'User' ? 'Belum ada nilai untuk Anda' : 'Belum ada nilai yang tersimpan', 
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textSecondary)
          ),
          const SizedBox(height: 8),
          Text(
            widget.userRole == 'User'
                ? 'Nilai akan muncul setelah guru mempublikasikan rapor.'
                : 'Silakan input nilai siswa terlebih dahulu.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 14),
          ),
          const SizedBox(height: 24),
          TextButton.icon(
            onPressed: _fetchHistory, 
            icon: Icon(Icons.refresh_rounded, color: primaryTeal),
            label: Text('Segarkan Halaman', style: TextStyle(color: primaryTeal, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}

