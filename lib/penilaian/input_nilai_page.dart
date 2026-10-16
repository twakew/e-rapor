import 'dart:io';
import '../config/locale_controller.dart';
import '../config/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart' as fp;
import '../services/api_service.dart';
import '../services/raport_service.dart';
import 'package:laporsekolaherapor/config/app_colors.dart';
import '../utils/notification_helper.dart';

class InputNilaiPage extends StatefulWidget {
  final dynamic student;
  final List<dynamic>? existingAssessments;
  final int? initialSemester;
  final String? userRole;
  final bool isEmbedded;
  final Function(int)? onNavigate;

  const InputNilaiPage({
    super.key,
    required this.student,
    this.existingAssessments,
    this.initialSemester,
    this.userRole,
    this.isEmbedded = false,
    this.onNavigate,
  });

  @override
  State<InputNilaiPage> createState() => _InputNilaiPageState();
}

class _InputNilaiPageState extends State<InputNilaiPage> with LocaleAwareState, SingleTickerProviderStateMixin {
  final apiService = ApiService();
  bool _isLoading = false;
  late TabController _mainTabController;
  DateTime _reportDate = DateTime.now();

  // --- Clean Palette based on Project Style (Teal) ---
  Color get primaryGreen => AppColors.isDark ? AppColors.brand : AppColors.primary;
  // Warna brand untuk teks/ikon di atas latar terang/gelap (foreground)
  Color get primaryInk => AppColors.brandInk;
  Color get darkNavy => AppColors.textDark;
  Color get textSecondary => AppColors.textSecondary;
  Color get textMuted => AppColors.textMuted;
  // Transparan saat embedded di dashboard (agar aurora tembus).
  Color get bgLight =>
      widget.isEmbedded ? AppColors.pageSurface : AppColors.backgroundColor;
  
  // Warna skor: dicerahkan di mode gelap agar terbaca di atas card gelap.
  final Color colorBSB = AppColors.isDark ? const Color(0xFF34D399) : const Color(0xFF10B981); // Emerald
  final Color colorBSH = AppColors.isDark ? const Color(0xFF60A5FA) : const Color(0xFF3B82F6); // Blue
  final Color colorMB = AppColors.isDark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B);  // Amber
  final Color colorBB = AppColors.isDark ? const Color(0xFFF87171) : const Color(0xFFEF4444);  // Red

  String _activeCategory = 'Nilai Agama dan Budi Pekerti';
  final Map<String, String> _grades = {};
  final Map<String, TextEditingController> _notesControllers = {};
  // Status loading per kategori saat AI menyusun deskripsi.
  final Map<String, bool> _aiLoading = {};
  final Map<String, TextEditingController> _materialControllers = {};
  final Map<String, int?> _assessmentIds = {};
  final Map<String, List<dynamic>> _selectedImages = {}; // Can be File or String (URL)

  bool get _isMobile => MediaQuery.of(context).size.width < 900;

  @override
  void initState() {
    super.initState();
    _mainTabController = TabController(length: 6, vsync: this);
    _mainTabController.addListener(() {
      if (!_mainTabController.indexIsChanging) {
        // Otomatis pindah ke aspek pertama di tab baru agar Sidebar & Editor sinkron
        setState(() {
          _activeCategory = _getAspectsForActiveTab().first['t'];
        });
      }
    });
    _initData();
  }

  void _initData() {
    final categories = [
      'Nilai Agama dan Budi Pekerti', 'Jati Diri', 'Dasar Literasi, Sains, Teknologi, Rekayasa, & Seni',
      'Projek Penguatan Profil Lulusan', 'Qiro\'ati', 'Ibadah', 'Pendidikan Aqidah', 'Bahasa Arab',
      'Al-Qur\'an', 'Do\'a-Do\'a', 'Hadits-Hadits', 'Berat Badan', 'Tinggi Badan', 'Lingkar Kepala', 
      'Hadir', 'Sakit', 'Izin', 'Tanpa Keterangan', 'Refleksi Orang Tua'
    ];

    for (var cat in categories) {
      _notesControllers[cat] = TextEditingController();
      _materialControllers[cat] = TextEditingController();
      _grades[cat] = '';
      _assessmentIds[cat] = null;
      _selectedImages[cat] = [];
      
      // Pre-fill standard targets
      if ((widget.initialSemester ?? 1) == 1) {
        if (cat == 'Qiro\'ati') {
          _materialControllers[cat]?.text = 'Target Semester I\n- Jilid Pra TK A';
        } else if (cat == 'Ibadah') {
          _materialControllers[cat]?.text = '- Doa Setelah Adzan\n- Doa Sesudah Wudhu\n- Niat Sholat Dhuha\n- Takbiratul Ikhram\n- Iftitah\n- Ruku\n- I\'tidal';
        } else if (cat == 'Pendidikan Aqidah') {
          _materialControllers[cat]?.text = '- Kalimat Thoyyibah\n- Rukun Iman\n- Tugas-tugas Malaikat\n- Asmaul Husna';
        } else if (cat == 'Bahasa Arab') {
          _materialControllers[cat]?.text = '- Anggota Tubuh Manusia\n- Jarak\n- Ukuran\n- Waktu\n- Pekerjaan\n- Warna';
        } else if (cat == 'Al-Qur\'an') {
          _materialControllers[cat]?.text = '- Qs. An-Naba\n- Qs. Al-Fatihah - Al-Kautsar';
        } else if (cat == 'Do\'a-Do\'a') {
          _materialControllers[cat]?.text = '- Doa Kedua Orang Tua\n- Doa Kebaikan Dunia Akhirat\n- Doa Sebelum Tidur\n- Doa Bangun Tidur\n- Doa Sebelum Makan\n- Doa Sesudah Makan\n- Doa Masuk Kamar Mandi\n- Doa Keluar Kamar Mandi\n- Doa Ketika Turun Hujan\n- Doa Setelah Turun Hujan\n- Doa Dipagi Hari\n- Doa Disore Hari\n- Doa Ketika Bercermin';
        } else if (cat == 'Hadits-Hadits') {
          _materialControllers[cat]?.text = '- Hadits Jangan Marah\n- Hadits Kasih Sayang\n- Hadits Adab Makan\n- Hadits Bersaudara\n- Hadits Tersenyum\n- Hadits Suka Memberi';
        }
      }
    }

    if (widget.existingAssessments != null && widget.existingAssessments!.isNotEmpty) {
      // Load report date from the first assessment found
      final firstWithDate = widget.existingAssessments!.firstWhere((a) => a['report_date'] != null, orElse: () => null);
      if (firstWithDate != null) {
        _reportDate = DateTime.parse(firstWithDate['report_date'].toString());
      }

      for (var a in widget.existingAssessments!) {
        final rawCat = a['category']?.toString() ?? '';
        
        // Pencarian kategori yang lebih fleksibel (fuzzy match)
        String catKey = rawCat;
        if (rawCat.toUpperCase().contains("DASAR LITERASI") || rawCat.toUpperCase().contains("STREAM")) {
          catKey = 'Dasar Literasi, Sains, Teknologi, Rekayasa, & Seni';
        } else if (rawCat.toUpperCase().contains("QIRO")) {
          catKey = 'Qiro\'ati';
        }

        if (_notesControllers.containsKey(catKey)) {
          final val = a['notes'] ?? '';
          final score = a['score']?.toString() ?? '';
          
          // Gabungkan catatan jika sudah ada isinya (jangan ditindih)
          if (_notesControllers[catKey]!.text.isEmpty) {
            _notesControllers[catKey]?.text = val;
          } else if (val.isNotEmpty && !_notesControllers[catKey]!.text.contains(val)) {
            _notesControllers[catKey]?.text += "\n\n$val";
          }

          if (_materialControllers[catKey]!.text.isEmpty) {
             _materialControllers[catKey]?.text = a['material'] ?? '';
          }
          
          if (_grades[catKey] == '') _grades[catKey] = score;
          // id dari backend Postgres bigint dikirim sebagai String di JSON.
          // Map-nya bertipe int?, jadi harus dikonversi — kalau tidak,
          // form langsung crash "type 'String' is not a subtype of type 'int?'".
          if (_assessmentIds[catKey] == null && a['id'] != null) {
            final rawId = a['id'];
            _assessmentIds[catKey] =
                rawId is int ? rawId : int.tryParse(rawId.toString());
          }
          
          // Untuk numeric cats
          final numericCats = ['Berat Badan', 'Tinggi Badan', 'Lingkar Kepala', 'Hadir', 'Sakit', 'Izin', 'Tanpa Keterangan'];
          if (numericCats.contains(catKey) && _notesControllers[catKey]!.text.isEmpty) {
             _notesControllers[catKey]?.text = score;
          }

          // GABUNGKAN FOTO (Jangan ditindih)
          if (a['image_url'] != null && a['image_url'].toString().isNotEmpty && a['image_url'].toString() != 'null') {
            // Normalisasi host: URL lama mungkin masih memakai IP saat upload,
            // padahal IP PC bisa berubah (DHCP) -> gambar jadi rusak.
            final List<String> urls = ApiService.mediaUrlList(a['image_url'])
                .split(',')
                .map((u) => u.trim())
                .where((u) => u.isNotEmpty && u != 'null' && u.length > 5)
                .toList();
            
            for (var url in urls) {
              if (!_selectedImages[catKey]!.contains(url) && _selectedImages[catKey]!.length < 3) {
                _selectedImages[catKey]!.add(url);
              }
            }
          }
        }
      }
    }
  }

  Future<void> _pickImage(String category) async {
    if ((_selectedImages[category]?.length ?? 0) >= 3) {
      NotificationHelper.show(context, 'Maksimal 3 foto per aspek', isError: true);
      return;
    }

    final picker = ImagePicker();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Center(
        child: Container(
          constraints: BoxConstraints(maxWidth: _isMobile ? double.infinity : 400),
          margin: EdgeInsets.all(_isMobile ? 0 : 24),
          decoration: BoxDecoration(
            color: AppColors.cardWhite,
            borderRadius: _isMobile 
              ? const BorderRadius.vertical(top: Radius.circular(20))
              : BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isMobile)
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 24),
                    decoration: BoxDecoration(
                      color: AppColors.borderColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                Text(AppStrings.tr('Pilih Sumber Foto'), 
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: darkNavy, letterSpacing: -0.5)
                ),
                const SizedBox(height: 24),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: primaryGreen.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
                    child: Icon(Icons.photo_library_rounded, color: primaryInk, size: 26),
                  ),
                  title: Text(AppStrings.tr('Ambil dari Galeri'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: darkNavy)),
                  subtitle: Text(AppStrings.tr('Pilih foto yang sudah ada di galeri'), style: TextStyle(color: textSecondary, fontSize: 12)),
                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.blue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
                    child: const Icon(Icons.camera_alt_rounded, color: Colors.blue, size: 26),
                  ),
                  title: Text('Gunakan Kamera', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: darkNavy)),
                  subtitle: Text(AppStrings.tr('Ambil foto baru secara langsung'), style: TextStyle(color: textSecondary, fontSize: 12)),
                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );

    if (source != null) {
      try {
        final currentCount = _selectedImages[category]?.length ?? 0;
        final remaining = 3 - currentCount;

        if (source == ImageSource.gallery) {
          if (!_isMobile) {
            // Khusus Desktop pakai file_picker (Multiple)
            final result = await fp.FilePicker.pickFiles(
              type: fp.FileType.image,
              allowMultiple: true,
            );
            if (result != null) {
              final filesToAdd = result.files
                  .where((f) => f.path != null)
                  .take(remaining)
                  .map((f) => File(f.path!))
                  .toList();
              if (mounted) {
                setState(() {
                  _selectedImages[category]!.addAll(filesToAdd);
                });
              }
              if (result.files.length > remaining) {
                if (mounted) NotificationHelper.show(context, 'Hanya $remaining foto yang ditambahkan (Maks 3)', isError: false);
              }
            }
          } else {
            // Mobile Gallery pakai pickMultiImage
            final pickedFiles = await picker.pickMultiImage(
              imageQuality: 50,
              maxWidth: 1000,
            );
            if (pickedFiles.isNotEmpty && mounted) {
              final filesToAdd = pickedFiles.take(remaining).map((f) => File(f.path)).toList();
              setState(() {
                _selectedImages[category]!.addAll(filesToAdd);
              });
              if (pickedFiles.length > remaining) {
                if (mounted) NotificationHelper.show(context, 'Hanya $remaining foto yang ditambahkan (Maks 3)', isError: false);
              }
            }
          }
        } else {
          // Kamera tetap single pick
          final pickedFile = await picker.pickImage(
            source: source,
            imageQuality: 50,
            maxWidth: 1000,
          );
          if (pickedFile != null && mounted) {
            setState(() {
              _selectedImages[category]!.add(File(pickedFile.path));
            });
          }
        }
      } catch (e) {
        if (mounted) {
          String msg = source == ImageSource.camera 
            ? 'Kamera tidak tersedia atau akses ditolak' 
            : 'Gagal membuka galeri: $e';
          NotificationHelper.show(context, msg, isError: true);
        }
      }
    }
  }

  Future<void> _saveGrades() async {
    // Siswa (role 'User') TIDAK boleh menyimpan/mengubah nilai. Backend juga
    // menolak (403), ini lapisan tambahan agar tidak ada aksi sia-sia.
    if (widget.userRole == 'User') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.tr('Akun siswa tidak memiliki izin mengubah nilai.'))),
        );
      }
      return;
    }
    setState(() => _isLoading = true);
    try {
      final studentId = widget.student['id'];
      
      for (var cat in _notesControllers.keys) {
        final score = _grades[cat] ?? '';
        final notes = _notesControllers[cat]?.text ?? '';
        final material = _materialControllers[cat]?.text ?? '';
        
        if (score.isNotEmpty || notes.isNotEmpty || material.isNotEmpty || (_selectedImages[cat]?.isNotEmpty ?? false)) {
          // 1. Bersihkan duplikat kategori yang mirip (fuzzy) sebelum simpan
          // Ini untuk menghapus record lama seperti "STREAM" jika kita simpan sebagai "Dasar Literasi..."
          // Note: Backend needs to handle this custom delete or we fetch and delete one by one
          if (cat == 'Dasar Literasi, Sains, Teknologi, Rekayasa, & Seni') {
            final oldAssessments = await apiService.getTable('assessments', queryParameters: {
              'student_id': studentId,
              'semester': widget.initialSemester ?? 1
            });
            for (var a in oldAssessments) {
              // a['id'] (String dari JSON) dibandingkan dgn id (int) — samakan
              // tipe dulu supaya record yang sama tidak ikut terhapus.
              final aid = a['id'] is int ? a['id'] : int.tryParse(a['id'].toString());
              if (aid != _assessmentIds[cat] &&
                 (a['category'].toString().toUpperCase().contains('STREAM') || a['category'].toString().toUpperCase().contains('DASAR LITERASI'))) {
                await apiService.delete('assessments', a['id'].toString());
              }
            }
          }

          // 2. Upload foto baru
          List<String> finalUrls = [];
          final imagesToProcess = (_selectedImages[cat] ?? []).take(3);
          
          for (var img in imagesToProcess) {
            if (img is String) {
              // Hanya simpan link http yang valid dan bukan link rusak
              if (img.startsWith('http') && !img.contains('null') && img.length > 20) {
                finalUrls.add(img);
              }
            } else if (img is File) {
              // Buat nama file yang aman (Hanya Alphanumeric)
              // Upload via backend
              final url = await apiService.uploadFile('penilaian', img);
              finalUrls.add(url);
            }
          }

          // PENTING: kalau record ini SUDAH ada (edit), JANGAN kirim field
          // is_published sama sekali -> nilai publikasinya dipertahankan apa
          // adanya. Kalau guru edit nilai yang sudah dibagikan lalu kita paksa
          // is_published=false, nilai yang sudah dilihat siswa tiba-tiba HILANG.
          // Untuk record BARU (belum ada id) baru kita set draft (false).
          final existingId = _assessmentIds[cat];

          await apiService.upsert('assessments', [{
            if (existingId != null) 'id': existingId,
            'student_id': studentId,
            'category': cat,
            'score': score,
            'notes': notes,
            'material': material,
            'image_url': finalUrls.join(','),
            'semester': widget.initialSemester ?? 1,
            'report_date': _reportDate.toIso8601String(),
            // Record baru = draft. Record lama: biarkan statusnya tidak berubah.
            if (existingId == null) 'is_published': false,
            'created_at': DateTime.now().toIso8601String(),
          }], conflictColumn: 'id');
        }
      }

      // CATATAN PENTING (permintaan user): JANGAN kirim notifikasi ke siswa di
      // sini. Menyimpan nilai = masih DRAFT (is_published=false). Nilai baru
      // boleh diketahui siswa setelah guru menekan "Kirim Rapor ke User" di
      // halaman E-Rapor PDF (RPC publish_rapor). Notifikasi saat menyimpan
      // dulu membuat nilai seolah "langsung terkirim" padahal belum dibagikan.

      if (mounted) {
        NotificationHelper.show(context, 'Berhasil menyimpan penilaian ✨');
        if (widget.isEmbedded && widget.onNavigate != null) {
          widget.onNavigate!(25); // Pindah ke Riwayat Penilaian
        } else if (!widget.isEmbedded) {
          Navigator.pop(context);
        }
      }
    } catch (e) {
      if (mounted) NotificationHelper.show(context, 'Gagal menyimpan: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgLight,
      appBar: _isMobile ? AppBar(
        title: const Text('Input Penilaian', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: AppColors.cardWhite,
        foregroundColor: darkNavy,
        elevation: 0,
        actions: [
          if (widget.userRole != 'User')
            IconButton(onPressed: _saveGrades, icon: Icon(Icons.check_circle_rounded, color: primaryInk))
        ],
      ) : null,
      body: _isLoading 
        ? Center(child: CircularProgressIndicator(color: primaryInk))
        : Column(
            children: [
              if (!_isMobile) _buildHeaderBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: _isMobile ? 16 : 40, 
                    vertical: 24
                  ),
                  child: Column(
                    children: [
                      if (!_isMobile) _buildInfoCards(),
                      if (_isMobile) ...[
                        _buildMobileStudentHeader(),
                        const SizedBox(height: 18),
                        _buildMobileAllAspects(),
                      ] else ...[
                        const SizedBox(height: 24),
                        _buildHorizontalTabs(),
                        const SizedBox(height: 24),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: _buildSidebarAspek()),
                            const SizedBox(width: 24),
                            Expanded(flex: 7, child: _buildEditorContent(_activeCategory)),
                          ],
                        ),
                      ],
                      // Ruang bawah ekstra di HP supaya konten terakhir tidak
                      // tertutup tombol 'Simpan' (FAB) + bottom nav dashboard.
                      SizedBox(height: _isMobile ? 200 : 40),
                    ],
                  ),
                ),
              ),
              if (!_isMobile) _buildBottomActionFrame(),
            ],
          ),
      floatingActionButton: (_isMobile && widget.userRole != 'User') ? FloatingActionButton.extended(
        onPressed: _saveGrades,
        backgroundColor: primaryGreen,
        label: Text(AppStrings.tr('Simpan'), style: TextStyle(fontWeight: FontWeight.bold)),
        icon: const Icon(Icons.save_rounded),
      ) : null,
    );
  }

  Widget _buildMobileStudentHeader() {
    final name = (widget.student['name'] ?? '-').toString();
    final kelas = (widget.student['class'] ?? '-').toString();
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'S';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Row(
        children: [
          // Avatar inisial siswa.
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: primaryGreen.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(initial, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: primaryInk)),
          ),
          const SizedBox(width: 12),
          // Nama + kelas + semester.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: darkNavy)),
                const SizedBox(height: 3),
                Row(
                  children: [
                    _miniTag(Icons.school_rounded, kelas),
                    const SizedBox(width: 6),
                    _miniTag(Icons.layers_rounded, 'Sem ${widget.initialSemester ?? 1}'),
                  ],
                ),
              ],
            ),
          ),
          // Tanggal rapor (bisa diubah).
          InkWell(
            onTap: () => _selectReportDate(context),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: primaryGreen.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primaryGreen.withValues(alpha: 0.25)),
              ),
              child: Column(
                children: [
                  Icon(Icons.calendar_month_rounded, size: 18, color: primaryInk),
                  const SizedBox(height: 2),
                  Text('${_reportDate.day}/${_reportDate.month}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryInk)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniTag(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.borderColor.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: textSecondary),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textSecondary)),
        ],
      ),
    );
  }

  Widget _buildHeaderBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(40, 48, 40, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(AppStrings.tr('Input Penilaian Rapor'), style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: darkNavy)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCards() {
    return Row(
      children: [
        _infoChip('Siswa', widget.student['name'] ?? '-', Icons.person_rounded),
        const SizedBox(width: 12),
        _infoChip('Semester', 'Semester ${widget.initialSemester ?? 1}', Icons.layers_rounded),
        const SizedBox(width: 12),
        _infoChip('Kelas', widget.student['class'] ?? '-', Icons.school_rounded),
        const SizedBox(width: 12),
        _infoChip(
          'Tanggal Rapor', 
          '${_reportDate.day} ${_getMonthName(_reportDate.month)} ${_reportDate.year}', 
          Icons.calendar_month_rounded,
          onTap: () => _selectReportDate(context),
          isAction: true,
        ),
      ],
    );
  }

  Widget _infoChip(String label, String value, IconData icon, {VoidCallback? onTap, bool isAction = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isAction ? primaryGreen.withValues(alpha: 0.05) : AppColors.cardWhite,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isAction ? primaryGreen.withValues(alpha: 0.3) : AppColors.borderColor),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: primaryInk),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.bold)),
                Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: darkNavy)),
              ],
            ),
            if (isAction) ...[
              const SizedBox(width: 8),
              Icon(Icons.edit_calendar_rounded, size: 14, color: primaryInk),
            ],
          ],
        ),
      ),
    );
  }

  String _getMonthName(int month) {
    const months = ["", "Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
    return months[month];
  }

  Future<void> _selectReportDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _reportDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: primaryGreen,
              onPrimary: Colors.white,
              onSurface: darkNavy,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && picked != _reportDate) {
      if (mounted) {
        setState(() {
          _reportDate = picked;
        });
      }
    }
  }

  Widget _buildHorizontalTabs() {
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.borderColor)),
      ),
      child: TabBar(
        controller: _mainTabController,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        labelColor: primaryInk,
        unselectedLabelColor: textSecondary,
        indicatorColor: primaryInk,
        indicatorWeight: 3,
        labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        tabs: const [
          Tab(text: 'Capaian Pembelajaran'),
          Tab(text: 'Projek Profil'),
          Tab(text: 'Program Unggulan'),
          Tab(text: 'Tahfidz'),
          Tab(text: 'Pertumbuhan & Kehadiran'),
          Tab(text: 'Refleksi'),
        ],
      ),
    );
  }

  /// Apakah satu aspek sudah punya isian (nilai / catatan / materi / foto)?
  bool _isAspectFilled(String cat) {
    final score = _grades[cat] ?? '';
    final notes = _notesControllers[cat]?.text.trim() ?? '';
    final material = _materialControllers[cat]?.text.trim() ?? '';
    final hasImg = (_selectedImages[cat]?.isNotEmpty ?? false);
    return score.isNotEmpty || notes.isNotEmpty || material.isNotEmpty || hasImg;
  }

  /// Daftar bagian (grup) penilaian — semua ditampilkan sebagai chip.
  static const List<Map<String, dynamic>> _groupTabs = [
    {'t': 'Capaian Pembelajaran', 'i': Icons.school_rounded},
    {'t': 'Projek Profil', 'i': Icons.stars_rounded},
    {'t': 'Program Unggulan', 'i': Icons.workspace_premium_rounded},
    {'t': 'Tahfidz', 'i': Icons.menu_book_rounded},
    {'t': 'Pertumbuhan & Kehadiran', 'i': Icons.monitor_heart_rounded},
    {'t': 'Refleksi', 'i': Icons.chat_bubble_rounded},
  ];

  /// Mobile: SEMUA aspek ditampilkan memanjang ke bawah — cukup scroll & isi.
  Widget _buildMobileAllAspects() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int gi = 0; gi < _groupTabs.length; gi++) ...[
          _buildGroupHeader(gi),
          const SizedBox(height: 12),
          for (final e in _aspectsForTab(gi)) ...[
            _buildAspectCard(e['t'] as String, e['i'] as IconData),
            const SizedBox(height: 14),
          ],
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  /// Judul grup + progres (mis. "Capaian Pembelajaran  1/3 terisi").
  Widget _buildGroupHeader(int gi) {
    final g = _groupTabs[gi];
    final aspects = _aspectsForTab(gi);
    final filled = aspects.where((e) => _isAspectFilled(e['t'] as String)).length;
    final total = aspects.length;
    final allDone = filled == total;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: AppColors.iconTileBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(g['i'] as IconData, size: 15, color: AppColors.iconTileFg),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(g['t'] as String,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900,
                  color: darkNavy, letterSpacing: 0.2)),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: allDone ? colorBSB.withValues(alpha: 0.12) : AppColors.paleYellow,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text('$filled/$total',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold,
                  color: allDone ? colorBSB : AppColors.paleYellowText)),
        ),
      ],
    );
  }

  /// Satu kartu aspek: judul + status terisi + seluruh form penilaiannya.
  Widget _buildAspectCard(String cat, IconData icon) {
    final done = _isAspectFilled(cat);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: done ? colorBSB.withValues(alpha: 0.45) : AppColors.borderColor,
            width: done ? 1.4 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(cat,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold,
                        color: darkNavy)),
              ),
              Icon(
                done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 18,
                color: done ? colorBSB : AppColors.borderColor,
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildEditorContent(cat),
        ],
      ),
    );
  }

  Widget _buildSidebarAspek() {
    List<Map<String, dynamic>> list = _getAspectsForActiveTab();
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(20), 
            child: Text(AppStrings.tr('PILIH ASPEK'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: textMuted, letterSpacing: 1.2))
          ),
          ...list.map((e) {
            bool active = _activeCategory == e['t'];
            return InkWell(
              onTap: () => setState(() => _activeCategory = e['t'] as String),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                decoration: BoxDecoration(
                  color: active ? primaryGreen.withValues(alpha: 0.05) : Colors.transparent,
                  border: active ? Border(left: BorderSide(color: primaryInk, width: 4)) : null,
                ),
                child: Row(
                  children: [
                    Icon(e['i'] as IconData, size: 20, color: active ? primaryInk : textMuted),
                    const SizedBox(width: 16),
                    Expanded(child: Text(e['t'] as String, style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.bold : FontWeight.w500, color: active ? primaryInk : darkNavy))),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _getAspectsForActiveTab() => _aspectsForTab(_mainTabController.index);

  /// Daftar aspek untuk satu grup/bagian (index 0..5).
  List<Map<String, dynamic>> _aspectsForTab(int tabIndex) {
    switch (tabIndex) {
      case 0: return [
        {'t': 'Nilai Agama dan Budi Pekerti', 'i': Icons.church_outlined}, 
        {'t': 'Jati Diri', 'i': Icons.person_outline}, 
        {'t': 'Dasar Literasi, Sains, Teknologi, Rekayasa, & Seni', 'i': Icons.menu_book_outlined}
      ];
      case 1: return [{'t': 'Projek Penguatan Profil Lulusan', 'i': Icons.stars_outlined}];
      case 2: return [
        {'t': 'Qiro\'ati', 'i': Icons.menu_book_outlined}, 
        {'t': 'Ibadah', 'i': Icons.auto_awesome_outlined}, 
        {'t': 'Pendidikan Aqidah', 'i': Icons.shield_outlined}, 
        {'t': 'Bahasa Arab', 'i': Icons.translate_outlined}
      ];
      case 3: return [
        {'t': 'Al-Qur\'an', 'i': Icons.book_outlined}, 
        {'t': 'Do\'a-Do\'a', 'i': Icons.volunteer_activism_outlined}, 
        {'t': 'Hadits-Hadits', 'i': Icons.format_quote_outlined}
      ];
      case 4: return [
        {'t': 'Berat Badan', 'i': Icons.monitor_weight_outlined}, 
        {'t': 'Tinggi Badan', 'i': Icons.height_outlined}, 
        {'t': 'Lingkar Kepala', 'i': Icons.face_outlined},
        {'t': 'Hadir', 'i': Icons.check_circle_outline_rounded},
        {'t': 'Sakit', 'i': Icons.sick_outlined},
        {'t': 'Izin', 'i': Icons.mail_outline_rounded},
        {'t': 'Tanpa Keterangan', 'i': Icons.help_outline_rounded},
      ];
      default: return [{'t': 'Refleksi Orang Tua', 'i': Icons.chat_outlined}];
    }
  }


  /// Ringkasan SEMUA nilai/aspek yang sudah terisi (untuk Refleksi Orang Tua).
  /// Format: "Aspek: LEVEL; Aspek: LEVEL; ..." — hanya yang ada nilainya.
  String _ringkasanNilai() {
    final parts = <String>[];
    _grades.forEach((cat, val) {
      final v = (val ?? '').toString().trim();
      if (v.isEmpty) return;
      if (cat == 'Refleksi Orang Tua') return;
      parts.add('$cat: $v');
    });
    return parts.join('; ');
  }

  /// Materi/Target yang dikirim ke AI. HANYA untuk aspek di bagian
  /// "Projek Profil" + "Program Unggulan"; aspek lain mengembalikan ''.
  String _materialForAi(String category) {
    const materialCats = {
      'Projek Penguatan Profil Lulusan',
      'Qiro\'ati', 'Ibadah', 'Pendidikan Aqidah', 'Bahasa Arab',
    };
    if (!materialCats.contains(category)) return '';
    return _materialControllers[category]?.text.trim() ?? '';
  }

  /// Generate deskripsi rapor OTOMATIS via AI (n8n/bridge -> LLM).
  /// Dipicu saat guru memilih level (BSB/BSH/MB). Hasil ~100 kata.
  Future<void> _generateAiDescription(String category) async {
    // Refleksi Orang Tua TIDAK punya tombol level (BSB/BSH/MB), jadi nilainya
    // kosong. Untuk kategori ini jangan berhenti — AI tetap harus merangkum
    // nilai yang sudah terisi + memberi saran orang tua.
    final isRefleksi = category == 'Refleksi Orang Tua';
    final code = isRefleksi ? 'BSH' : _grades[category];
    if (code == null || code.isEmpty) return;

    setState(() => _aiLoading[category] = true);
    try {
      final res = await RaportService.narasi(
        nama: (widget.student['name'] ?? 'Ananda').toString(),
        nis: (widget.student['nis'] ?? '').toString(),
        kelas: (widget.student['class'] ?? widget.student['rombel'] ?? '').toString(),
        kategori: category,
        level: code,
        semester: widget.initialSemester ?? 1,
        // Materi/Target hanya dipakai AI untuk "Projek Profil" dan
        // "Program Unggulan" (Qiro'ati, Ibadah, Pendidikan Aqidah, Bahasa
        // Arab) — sesuai permintaan user. Aspek lain dikirim kosong agar AI
        // tidak memakai materi yang tak relevan.
        materi: _materialForAi(category),
        // Khusus Refleksi Orang Tua: kirim ringkasan semua nilai terisi
        // agar AI merangkum + memberi saran untuk orang tua.
        ringkasan: category == 'Refleksi Orang Tua' ? _ringkasanNilai() : '',
      );
      final teks = (res['deskripsi'] ?? '').toString().trim();
      if (!mounted) return;
      if (teks.isEmpty) {
        NotificationHelper.show(context, 'AI tidak mengembalikan deskripsi. Coba lagi.',
            isError: true);
        return;
      }
      final controller = _notesControllers[category];
      if (controller != null) {
        controller.text = teks; // GANTI (deskripsi lama sudah tidak dipakai)
        controller.selection = TextSelection.fromPosition(
          TextPosition(offset: controller.text.length),
        );
      }
      setState(() {});
      if (mounted) NotificationHelper.show(context, 'Deskripsi AI berhasil dibuat ✨');
    } catch (e) {
      if (mounted) {
        NotificationHelper.show(context, 'Gagal generate AI: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _aiLoading[category] = false);
    }
  }

  Widget _buildEditorContent(String category) {
    final numericCats = ['Berat Badan', 'Tinggi Badan', 'Lingkar Kepala', 'Hadir', 'Sakit', 'Izin', 'Tanpa Keterangan'];
    bool isNumeric = numericCats.contains(category);
    // Materi/Target HANYA di dua bagian yang punya target materi (permintaan
    // user): "Projek Profil" + "Program Unggulan" (Qiro'ati, Ibadah,
    // Pendidikan Aqidah, Bahasa Arab). Aspek lain tidak menampilkan kolom ini.
    const materialCats = [
      'Projek Penguatan Profil Lulusan',
      'Qiro\'ati', 'Ibadah', 'Pendidikan Aqidah', 'Bahasa Arab',
    ];
    bool hasMaterial = materialCats.contains(category);

    return Container(
      padding: _isMobile ? EdgeInsets.zero : const EdgeInsets.all(32),
      decoration: _isMobile ? null : BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_isMobile) ...[
            Text(category, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: darkNavy)),
            const SizedBox(height: 24),
          ],
          
          if (!isNumeric && category != 'Refleksi Orang Tua') ...[
            Text('Level Penilaian', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textMuted, letterSpacing: 0.5)),
            const SizedBox(height: 12),
            _isMobile
              ? Row(
                  children: [
                    _levelOption(category, 'BSB', 'Sangat Baik', colorBSB),
                    const SizedBox(width: 8),
                    _levelOption(category, 'BSH', 'Sesuai Harapan', colorBSH),
                    const SizedBox(width: 8),
                    _levelOption(category, 'MB', 'Mulai Berkembang', colorMB),
                  ],
                )
              : Row(
              children: [
                _levelOption(category, 'BSB', 'Berkembang\nSangat Baik', colorBSB),
                const SizedBox(width: 12),
                _levelOption(category, 'BSH', 'Berkembang\nSesuai Harapan', colorBSH),
                const SizedBox(width: 12),
                _levelOption(category, 'MB', 'Mulai\nBerkembang', colorMB),
              ],
            ),
            if (['Nilai Agama dan Budi Pekerti', 'Jati Diri', 'Dasar Literasi, Sains, Teknologi, Rekayasa, & Seni', 'Projek Penguatan Profil Lulusan', 'Qiro\'ati', 'Ibadah', 'Pendidikan Aqidah', 'Bahasa Arab', 'Al-Qur\'an', 'Do\'a-Do\'a', 'Hadits-Hadits'].contains(category) && _grades[category] != '') ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  // KLIK LEVEL (BSB/BSH/MB) -> AI generate deskripsi otomatis
                  // (~100 kata). Deskripsi LAMA (template) sudah DIHAPUS.
                  onPressed: (_aiLoading[category] ?? false)
                      ? null
                      : () => _generateAiDescription(category),
                  icon: (_aiLoading[category] ?? false)
                      ? const SizedBox(
                          width: 16, height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(
                    (_aiLoading[category] ?? false)
                        ? 'AI sedang menyusun deskripsi...'
                        : 'Generate Deskripsi AI (${_grades[category]})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: primaryInk,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
          ],

          // Refleksi Orang Tua: tidak ada level BSB/BSH/MB. Tombol khusus
          // untuk merangkum semua nilai + memberi saran untuk orang tua.
          if (category == 'Refleksi Orang Tua') ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (_aiLoading[category] ?? false)
                    ? null
                    : () => _generateAiDescription(category),
                icon: (_aiLoading[category] ?? false)
                    ? const SizedBox(
                        width: 16, height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(
                  (_aiLoading[category] ?? false)
                      ? 'AI sedang menyusun refleksi...'
                      : 'Buat Refleksi & Saran AI',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: primaryInk,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 14, color: primaryInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    AppStrings.tr('AI merangkum semua nilai yang sudah terisi lalu memberi saran untuk orang tua (min. 50 kata).'),
                    style: TextStyle(fontSize: 11, color: textMuted, height: 1.35),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],

          if (hasMaterial) ...[
            Text('Materi / Target', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textMuted, letterSpacing: 0.5)),
            const SizedBox(height: 12),
            TextField(
              controller: _materialControllers[category],
              maxLines: 4,
              minLines: 2,
              decoration: InputDecoration(
                hintText: AppStrings.tr('Tulis materi yang diajarkan...'),
                filled: true,
                fillColor: bgLight,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.auto_awesome_rounded, size: 14, color: primaryInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    AppStrings.tr('AI akan membaca materi ini saat membuat deskripsi. Isi materi lalu klik level BSB/BSH/MB.'),
                    style: TextStyle(fontSize: 11, color: textMuted, height: 1.35),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],

          Text(isNumeric ? 'Nilai / Jumlah' : 'Catatan Perkembangan', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textMuted, letterSpacing: 0.5)),
          const SizedBox(height: 12),
          if (isNumeric) 
            TextField(
              controller: _notesControllers[category],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.borderColor)),
                filled: true,
                fillColor: bgLight,
                hintText: 'Contoh: 15',
                prefixIcon: Icon(Icons.edit_note, color: primaryInk),
              ),
              onChanged: (val) => _grades[category] = val,
            )
          else
            _buildEditorBox(category),
          
          if (!isNumeric && ['Nilai Agama dan Budi Pekerti', 'Jati Diri', 'Dasar Literasi, Sains, Teknologi, Rekayasa, & Seni', 'Projek Penguatan Profil Lulusan'].contains(category)) ...[
            const SizedBox(height: 24),
            Text(AppStrings.tr('Dokumentasi (Maks 3)'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textMuted, letterSpacing: 0.5)),
            const SizedBox(height: 12),
            _buildImagePickerSection(category),
          ],
          
        ],
      ),
    );
  }

  Widget _levelOption(String category, String code, String desc, Color color) {
    bool sel = _grades[category] == code;
    return Expanded(
      child: InkWell(
        onTap: () {
          // KLIK LEVEL (BSB/BSH/MB) -> langsung generate deskripsi AI ~100 kata.
          setState(() => _grades[category] = code);
          _generateAiDescription(category);
        },
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: sel ? color.withValues(alpha: 0.08) : AppColors.cardWhite,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: sel ? color : AppColors.borderColor, width: sel ? 2 : 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Kode level (BSB/BSH/MB) + centang bila terpilih.
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(code, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
                  if (sel) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.check_circle_rounded, size: 15, color: color),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, color: sel ? color : textSecondary, fontWeight: FontWeight.bold, height: 1.15),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImagePickerSection(String category) {
    final images = _selectedImages[category] ?? [];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        ...images.asMap().entries.map((entry) {
          final idx = entry.key;
          final img = entry.value;
          return Stack(
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.borderColor),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: img is String
                      ? (img.startsWith('http') 
                          ? Image.network(img, fit: BoxFit.cover, errorBuilder: (c, e, s) => const Icon(Icons.broken_image, color: Colors.red))
                          : Image.file(File(img.startsWith('file://') ? Uri.parse(img).toFilePath() : img), fit: BoxFit.cover, errorBuilder: (c, e, s) => const Icon(Icons.broken_image, color: Colors.red)))
                      : Image.file(img, fit: BoxFit.cover, errorBuilder: (c, e, s) => const Icon(Icons.broken_image, color: Colors.red)),
                ),
              ),
              Positioned(
                top: -6,
                right: -6,
                child: InkWell(
                  onTap: () => setState(() => _selectedImages[category]!.removeAt(idx)),
                  customBorder: const CircleBorder(),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: colorBB,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.cardWhite, width: 2),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 4, offset: const Offset(0, 1))],
                    ),
                    child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
                  ),
                ),
              ),
            ],
          );
        }),
        if (images.length < 3)
          InkWell(
            onTap: () => _pickImage(category),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: primaryGreen.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primaryInk.withValues(alpha: 0.35), width: 1.5),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_photo_alternate_rounded, color: primaryInk, size: 24),
                  const SizedBox(height: 4),
                  Text('${images.length}/3', style: TextStyle(fontSize: 10, color: primaryInk, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildEditorBox(String category) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.borderColor), 
        borderRadius: BorderRadius.circular(12)
      ),
      child: TextField(
        controller: _notesControllers[category],
        maxLines: 8,
        style: TextStyle(fontSize: 14, height: 1.6, color: darkNavy),
        decoration: InputDecoration(
          contentPadding: EdgeInsets.all(16),
          border: InputBorder.none, 
          hintText: AppStrings.tr('Tulis deskripsi di sini...')
        ),
        onChanged: (v) => setState(() {}),
      ),
    );
  }

  Widget _buildBottomActionFrame() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
      child: Row(
        children: [
          const Spacer(),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.cardWhite,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(AppStrings.tr('Batal'), style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 12),
          if (widget.userRole != 'User')
            ElevatedButton.icon(
              onPressed: _saveGrades,
              icon: const Icon(Icons.save_rounded, size: 18),
              label: Text(AppStrings.tr('Simpan Penilaian'), style: TextStyle(fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryGreen, 
                foregroundColor: Colors.white, 
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20), 
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), 
                elevation: 0
              ),
            ),
        ],
      ),
    );
  }
}
